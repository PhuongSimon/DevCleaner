import Darwin
import Foundation

public enum ReviewBlock: String, Error, Sendable {
    case unselectedRoot, unsafePath, unsupported, protectedContent, unrecognizedFormat, link, volume
    case changed, missing, permission, incomplete, overlap, cancelled, locked, trashFailed
}

public struct ReviewItem: Identifiable, Sendable {
    public let id = UUID()
    public let project: URL
    public let url: URL
    public let size: Int64
    public let evidence: String
    public let block: ReviewBlock?
    public var isCache: Bool { snapshot?.rule == .moduleCache }
    let snapshot: ReviewSnapshot?
}

public struct ReviewPreview: Identifiable, Sendable {
    public let id = UUID()
    public let items: [ReviewItem]
    public let isPartial: Bool
    let policyVersion = SafetyPolicy.version
    let attempt = ReviewAttempt()
}

enum OutputRule: Equatable, Sendable {
    case maven, gradle, gradleKotlin, moduleCache

    var manifest: String {
        switch self {
        case .maven: return "pom.xml"
        case .gradle: return "build.gradle"
        case .gradleKotlin: return "build.gradle.kts"
        case .moduleCache: return "Package.swift"
        }
    }

    // Only these exact paths are probed at a selected Swift package root.
    static let moduleCaches: [[String]] = ["arm64-apple-macosx", "x86_64-apple-macosx"].flatMap { triple in
        ["debug", "release"].map { [".build", triple, $0, "ModuleCache"] }
    }

    static func match(_ path: [String], manifests: Set<String>) throws -> OutputRule {
        if path == ["target"], manifests.contains("pom.xml") { return .maven }
        if path == ["build"] {
            if manifests.contains("build.gradle") { return .gradle }
            if manifests.contains("build.gradle.kts") { return .gradleKotlin }
        }
        if moduleCaches.contains(path), manifests.contains("Package.swift") { return .moduleCache }
        throw ReviewBlock.unsupported
    }

    func permits(_ path: [String], directory: Bool) -> Bool {
        guard let name = path.last, name.utf8.count <= 255 else { return false }
        switch self {
        case .moduleCache:
            if directory {
                return path.count == 1 && name.count >= 6
                    && name.utf8.allSatisfy { (65...90).contains($0) || (48...57).contains($0) }
            }
            if path == ["modules.timestamp"] { return true }
            let suffix = path.count == 2 ? ".pcm" : ".swiftmodule"
            guard name.hasSuffix(suffix) else { return false }
            let pieces = name.dropLast(suffix.count).split(separator: "-", omittingEmptySubsequences: false)
            return pieces.count == 2 && Self.identifier(pieces[0]) && Self.identifier(pieces[1])
        case .maven, .gradle, .gradleKotlin:
            let layout = self == .maven ? [["classes", "test-classes"]] :
                [["classes"], ["java", "kotlin"], ["main", "test"]]
            if path.count <= layout.count { return directory && layout[path.count - 1].contains(name) }
            if directory { return Self.identifier(name[...]) }
            return name.hasSuffix(".class") && Self.identifier(name.dropLast(6))
        }
    }

    private static func identifier(_ name: Substring) -> Bool {
        !name.isEmpty && name.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 36
        }
    }
}

enum SafetyPolicy {
    static let version = 2
    private static let forbidden: Set<String> = [
        "library", "system", "applications", "volumes", "private", "usr", "bin", "sbin", "etc", "var", "opt",
        "node_modules", "site-packages", "dist-packages", "venv", "cellar", "caskroom", "homebrew",
        "docker", "com.docker.docker", "containers", "virtualenvs", "javavirtualmachines", "sdk",
        "src", "source", "sources", "secrets", "credentials", "backups", "backup", "data", "databases"
    ]

    static func forbiddenComponent(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix(".") || forbidden.contains(lower)
            || ["app", "bundle", "framework", "jdk", "xcodeproj", "xcworkspace"].contains((lower as NSString).pathExtension)
    }

    static func components(_ url: URL) throws -> [String] {
        let path = url.path
        guard url.isFileURL, url.baseURL == nil, url.host?.isEmpty != false,
              url.query == nil, url.fragment == nil, path.hasPrefix("/"),
              !url.absoluteString.lowercased().contains("%2f"),
              !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { throw ReviewBlock.unsafePath }
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.contains("."), !parts.contains(".."), path == "/" + parts.joined(separator: "/")
        else { throw ReviewBlock.unsafePath }
        return parts
    }

    static func relativePath(project: URL, target: URL) throws -> [String] {
        let root = try components(project)
        let item = try components(target)
        let home = NSHomeDirectory().split(separator: "/").map(String.init)
        let belowHome = root.dropFirst(home.count)
        guard root.starts(with: home), home.count >= 2, !belowHome.isEmpty,
              !belowHome.contains(where: forbiddenComponent),
              item.count > root.count, item.starts(with: root)
        else { throw ReviewBlock.unsafePath }
        if belowHome.count == 1, let first = belowHome.first,
           ["desktop", "documents", "downloads", "public", "music", "movies", "pictures"].contains(first.lowercased()) {
            throw ReviewBlock.unsafePath
        }
        return Array(item.dropFirst(root.count))
    }

    static func preview(project: URL, target: URL, evidence: String, size: Int64,
                        selectedRoots: [URL], manifests: Set<String>, projectInfo: stat,
                        targetInfo: stat, budget: inout Int) throws -> ReviewItem {
        func item(_ reason: ReviewBlock?, _ snapshot: ReviewSnapshot? = nil) -> ReviewItem {
            ReviewItem(project: project, url: target, size: size, evidence: evidence, block: reason, snapshot: snapshot)
        }
        do {
            let path = try relativePath(project: project, target: target)
            guard selectedRoots.contains(where: { $0.path == project.path }) else { throw ReviewBlock.unselectedRoot }
            let targetComponents = target.pathComponents.map { $0.lowercased() }
            guard !selectedRoots.contains(where: { $0.pathComponents.map { $0.lowercased() }.starts(with: targetComponents) })
            else { throw ReviewBlock.overlap }
            let rule = try OutputRule.match(path, manifests: manifests)
            let snapshot = try ReviewSnapshot.capture(project: project, target: target, rule: rule,
                                                      expectedDevice: projectInfo.st_dev, budget: &budget)
            guard snapshot.project == FileStamp(projectInfo), snapshot.target == FileStamp(targetInfo),
                  snapshot.bytes == size else { throw ReviewBlock.changed }
            return item(nil, snapshot)
        } catch let reason as ReviewBlock {
            return item(reason)
        }
    }

    static func revalidate(_ item: ReviewItem) throws {
        guard let expected = item.snapshot, item.block == nil else { throw item.block ?? .incomplete }
        var budget = ReviewSnapshot.entryLimit
        let actual = try ReviewSnapshot.capture(project: item.project, target: item.url, rule: expected.rule,
                                                expectedDevice: expected.project.device, budget: &budget)
        guard actual == expected, actual.bytes == item.size else { throw ReviewBlock.changed }
    }
}
