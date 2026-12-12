import Darwin
import Foundation

public struct ProjectArtifact: Identifiable, Sendable {
    public let url: URL
    public let evidence: String
    public let size: Int64
    public let modificationDate: Date
    public var id: URL { url }
}

public struct DetectedProject: Identifiable, Sendable {
    public let url: URL
    public let manifests: [String]
    public let modificationDate: Date
    public let artifacts: [ProjectArtifact]
    public var id: URL { url }
}

public struct OldProjectsScan: Sendable {
    public let projects: [DetectedProject]
    public let unavailableRoots: [URL]
    public let isPartial: Bool
    public let review: ReviewPreview
}

public enum OldProjectsScanner {
    public static func scan(roots: [URL]) throws -> OldProjectsScan {
        try Scan().run(roots: roots)
    }
}

private struct FileIdentity: Hashable {
    let device: dev_t
    let inode: ino_t

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }
}

private extension stat {
    var kind: mode_t { st_mode & mode_t(S_IFMT) }
    var modificationDate: Date {
        Date(timeIntervalSince1970: Double(st_mtimespec.tv_sec)
            + Double(st_mtimespec.tv_nsec) / 1_000_000_000)
    }
}

private final class Scan {
    private static let knownManifests = ["package.json", "pom.xml", "build.gradle", "build.gradle.kts", "pyproject.toml", "Package.swift"]
    private static let protectedNames: Set<String> = [
        ".git", ".hg", ".svn", ".env", ".ssh", ".aws", ".gnupg",
        "package-lock.json", ".package-lock.json", "npm-shrinkwrap.json", "yarn.lock",
        "pnpm-lock.yaml", "bun.lock", "bun.lockb", "poetry.lock", "uv.lock", "pipfile.lock",
        "pdm.lock", "gradle.lockfile", "backup", "backups",
        "id_rsa", "id_ecdsa", "id_ed25519", "id_dsa"
    ]
    private static let protectedExtensions: Set<String> = [
        "db", "sqlite", "sqlite3", "sql", "bak", "key", "pem", "p12", "pfx", "p8"
    ]
    private let maximumDepth = 64
    private var entriesRemaining = 250_000
    private var isPartial = false
    private var acceptedRoots: Set<FileIdentity> = []
    private var projects: [DetectedProject] = []
    private var selectedRoots: [URL] = []
    private var reviewItems: [ReviewItem] = []
    private var reviewBudget = 30_000

    func run(roots: [URL]) throws -> OldProjectsScan {
        let roots = Set(roots).sorted {
            let (left, right) = ($0.pathComponents.count, $1.pathComponents.count)
            return left == right ? $0.absoluteString < $1.absoluteString : left < right
        }
        selectedRoots = roots
        var unavailable: [URL] = []
        for root in roots {
            try Task.checkCancellation()
            if try !visitRoot(root) { unavailable.append(root) }
        }
        let partial = isPartial || !unavailable.isEmpty
        try Task.checkCancellation()
        return OldProjectsScan(
            projects: projects.sorted { $0.url.path < $1.url.path },
            unavailableRoots: unavailable,
            isPartial: partial,
            review: ReviewPreview(items: reviewItems.sorted { $0.url.path < $1.url.path }, isPartial: partial)
        )
    }

    private func visitRoot(_ url: URL) throws -> Bool {
        let path = url.path
        let names = path.split(separator: "/").map(String.init)
        let normalizedPath = "/" + names.joined(separator: "/")
        let home = NSHomeDirectory().lowercased()
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              path.hasPrefix("/"), !path.utf8.contains(0), !names.isEmpty,
              normalizedPath.lowercased() != home, !home.hasPrefix(normalizedPath.lowercased() + "/"),
              !names.contains(where: { $0 == "." || $0 == ".." || isProtected($0) })
        else { return false }

        // Open every component from / so that intermediate symlinks are rejected too.
        var fd = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return false }
        for (index, name) in names.enumerated() {
            let next = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { return false }
            close(fd)
            fd = next
            let parentDevice = info.st_dev
            guard fstat(fd, &info) == 0 else { return false }
            if acceptedRoots.contains(FileIdentity(info)) { return true }
            if index == names.count - 1 && info.st_dev != parentDevice { return false }
        }

        acceptedRoots.insert(FileIdentity(info))
        try discover(fd, info: info, url: url, depth: 0)
        return true
    }

    private func discover(_ fd: Int32, info: stat, url: URL, depth: Int) throws {
        let manifests = Set(Self.knownManifests.filter { fileExists(fd, $0, device: info.st_dev) })
        var artifacts: [ProjectArtifact] = []
        func record(_ target: URL, _ entry: stat, _ evidence: String, _ size: Int64) throws {
            let preview = try SafetyPolicy.preview(project: url, target: target, evidence: evidence,
                size: size, selectedRoots: selectedRoots, manifests: manifests,
                projectInfo: info, targetInfo: entry, budget: &reviewBudget)
            reviewItems.append(preview)
            artifacts.append(ProjectArtifact(url: target, evidence: evidence, size: size, modificationDate: entry.modificationDate))
        }

        _ = try readEntries(fd) { name in
            guard !isProtected(name), !Self.knownManifests.contains(name),
                  let entry = entryInfo(fd, name, on: info.st_dev), entry.kind == S_IFDIR
            else { return }
            guard depth < maximumDepth else {
                isPartial = true
                return
            }
            let childURL = url.appendingPathComponent(name, isDirectory: true)
            let child = openDirectory(fd, name, matching: entry)
            guard child >= 0 else { return }
            defer { close(child) }

            if name == ".build", manifests.contains("Package.swift") {
                for path in OutputRule.moduleCaches {
                    if let cache = try moduleCache(child, device: entry.st_dev, path: path.dropFirst(), depth: depth + 1) {
                        let target = url.appendingPathComponent(path.joined(separator: "/"), isDirectory: true)
                        try record(target, cache.info, "Package.swift · SwiftPM ModuleCache", cache.size)
                    }
                }
                return
            }

            guard let evidence = try artifactEvidence(child, name: name, device: entry.st_dev, manifests: manifests)
            else {
                try discover(child, info: entry, url: childURL, depth: depth + 1)
                return
            }

            // An artifact tree is inspected for size, never for nested projects.
            if let size = try artifactSize(child, device: entry.st_dev, depth: depth + 1) {
                try record(childURL, entry, evidence, size)
            }
        }

        if !manifests.isEmpty {
            projects.append(DetectedProject(
                url: url, manifests: manifests.sorted(), modificationDate: info.modificationDate,
                artifacts: artifacts.sorted { $0.url.path < $1.url.path }
            ))
        }
    }

    private func moduleCache(_ fd: Int32, device: dev_t, path: ArraySlice<String>,
                             depth: Int) throws -> (info: stat, size: Int64)? {
        guard let name = path.first, directoryExists(fd, name, device: device),
              let entry = entryInfo(fd, name, on: device), entry.kind == S_IFDIR else { return nil }
        guard depth < maximumDepth else {
            isPartial = true
            return nil
        }
        let child = openDirectory(fd, name, matching: entry)
        guard child >= 0 else { return nil }
        defer { close(child) }
        if path.count == 1 {
            guard let size = try artifactSize(child, device: device, depth: depth + 1) else { return nil }
            return (entry, size)
        }
        return try moduleCache(child, device: device, path: path.dropFirst(), depth: depth + 1)
    }

    private func artifactEvidence(_ fd: Int32, name: String, device: dev_t, manifests: Set<String>) throws -> String? {
        let node = manifests.contains("package.json")
        let python = manifests.contains("pyproject.toml")
        switch name {
        case "node_modules" where node:
            return "package.json · node_modules"
        case ".next" where node:
            return ["BUILD_ID", "build-manifest.json", "routes-manifest.json"]
                .first { fileExists(fd, $0, device: device) }
                .map { "package.json · " + $0 }
        case "target" where manifests.contains("pom.xml"):
            return "pom.xml · target"
        case "build":
            let gradle = ["build.gradle", "build.gradle.kts"].first { manifests.contains($0) }
            if let gradle, let output = ["classes", "libs", "intermediates"]
                .first(where: { directoryExists(fd, $0, device: device) }) {
                return "\(gradle) · \(output)/"
            }
            return node ? webOutput(fd, device: device) : nil
        case "dist":
            if node, let web = webOutput(fd, device: device) { return web }
            if python, try containsWheel(fd, device: device) { return "pyproject.toml · .whl" }
        case ".venv" where python:
            if fileExists(fd, "pyvenv.cfg", device: device) { return "pyproject.toml · pyvenv.cfg" }
        default:
            break
        }
        return nil
    }

    private func webOutput(_ fd: Int32, device: dev_t) -> String? {
        if fileExists(fd, "asset-manifest.json", device: device) {
            return "package.json · asset-manifest.json"
        }
        guard fileExists(fd, "index.html", device: device),
              let assets = ["assets", "static"].first(where: { directoryExists(fd, $0, device: device) })
        else { return nil }
        return "package.json · index.html · \(assets)/"
    }

    private func containsWheel(_ fd: Int32, device: dev_t) throws -> Bool {
        var found = false
        _ = try readEntries(fd) { name in
            if !found, name.hasSuffix(".whl"), fileExists(fd, name, device: device) { found = true }
        }
        return found
    }

    private func artifactSize(_ fd: Int32, device: dev_t, depth: Int) throws -> Int64? {
        var size: Int64 = 0
        var verified = true
        let complete = try readEntries(fd) { name in
            guard verified else { return }
            // npm's own generated install index remains outside the size estimate.
            if name == ".package-lock.json" { return }
            guard !isProtected(name), let entry = entryInfo(fd, name, on: device) else {
                verified = false
                return
            }
            switch entry.kind {
            case S_IFREG:
                let (sum, overflow) = size.addingReportingOverflow(entry.st_size)
                size = sum
                verified = !overflow
            case S_IFDIR:
                guard depth < maximumDepth else {
                    isPartial = true
                    verified = false
                    return
                }
                let child = openDirectory(fd, name, matching: entry)
                guard child >= 0 else {
                    verified = false
                    return
                }
                defer { close(child) }
                guard let childSize = try artifactSize(child, device: device, depth: depth + 1) else {
                    verified = false
                    return
                }
                let (sum, overflow) = size.addingReportingOverflow(childSize)
                size = sum
                verified = !overflow
            case S_IFLNK:
                break
            default:
                verified = false
            }
        }
        return complete && verified ? size : nil
    }

    private func readEntries(_ fd: Int32, visit: (String) throws -> Void) throws -> Bool {
        let copy = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard copy >= 0, let stream = fdopendir(copy) else {
            if copy >= 0 { close(copy) }
            isPartial = true
            return false
        }
        defer { closedir(stream) }
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let entry = readdir(stream) else {
                if errno == 0 { return true }
                break
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                String(bytes: $0.prefix(length), encoding: .utf8)
            }
            if name == "." || name == ".." { continue }
            guard entriesRemaining > 0 else { break }
            entriesRemaining -= 1
            guard let name else { break }
            try visit(name)
        }
        isPartial = true
        return false
    }

    private func entryInfo(_ fd: Int32, _ name: String, on device: dev_t) -> stat? {
        var entry = stat()
        guard fstatat(fd, name, &entry, AT_SYMLINK_NOFOLLOW) == 0, entry.st_dev == device else {
            isPartial = true
            return nil
        }
        return entry
    }

    private func fileExists(_ fd: Int32, _ name: String, device: dev_t) -> Bool {
        matches(fd, name, kind: S_IFREG, device: device)
    }

    private func directoryExists(_ fd: Int32, _ name: String, device: dev_t) -> Bool {
        matches(fd, name, kind: S_IFDIR, device: device)
    }

    private func matches(_ fd: Int32, _ name: String, kind: mode_t, device: dev_t) -> Bool {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            return info.st_dev == device && info.kind == kind
        }
        if errno != ENOENT { isPartial = true }
        return false
    }

    private func openDirectory(_ fd: Int32, _ name: String, matching expected: stat) -> Int32 {
        let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        if child >= 0, fstat(child, &info) == 0, FileIdentity(info) == FileIdentity(expected) {
            return child
        }
        if child >= 0 { close(child) }
        isPartial = true
        return -1
    }

    private func isProtected(_ name: String) -> Bool {
        let name = name.lowercased()
        return Self.protectedNames.contains(name) || name.hasPrefix(".env.")
            || Self.protectedExtensions.contains((name as NSString).pathExtension)
    }
}
