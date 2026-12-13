import Darwin
import Foundation

final class InventoryFiles {
    var issues: Set<InventoryReport.Issue> = []
    final class Budget {
        var entries = 12_000
        var sizeEntries = 20_000
    }
    private let budget: Budget
    private let root: URL?
    private let rootFD: Int32
    private let rootDevice: dev_t?
    private let localOnly: Bool

    init(scope: URL? = nil, budget: Budget = Budget(), localOnly: Bool = false) {
        self.budget = budget
        self.localOnly = localOnly
        root = scope
        rootFD = scope.map { open($0.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC) } ?? -1
        var info = stat()
        if rootFD >= 0, fstat(rootFD, &info) == 0 {
            var volume = statfs()
            if localOnly && (fstatfs(rootFD, &volume) != 0 || volume.f_flags & UInt32(MNT_LOCAL) == 0) {
                rootDevice = nil
                issues.insert(.incomplete)
            } else {
                rootDevice = info.st_dev
            }
        } else {
            rootDevice = nil
            if scope != nil { recordError(errno) }
        }
    }

    deinit {
        if rootFD >= 0 { close(rootFD) }
    }

    // Resolve relative to the pinned prefix. Check each directory before descending.
    private func withScopedParent<T>(_ url: URL, report: Bool, _ body: (Int32, String, dev_t) -> T?) -> T? {
        guard let root, let rootDevice else { return nil }
        let names = url.pathComponents.dropFirst(root.pathComponents.count)
        guard url.pathComponents.starts(with: root.pathComponents),
              !names.contains(where: { $0 == "." || $0 == ".." || $0.utf8.contains(0) })
        else {
            issues.insert(.incomplete)
            return nil
        }
        var parent = rootFD
        defer { if parent != rootFD { close(parent) } }
        for name in names.dropLast() {
            guard let child = scopedOpen(parent, name, flags: O_DIRECTORY, device: rootDevice, report: report)
            else { return nil }
            if parent != rootFD { close(parent) }
            parent = child
        }
        return body(parent, names.last ?? ".", rootDevice)
    }

    private func scopedOpen(_ parent: Int32, _ name: String, flags: Int32, device: dev_t, report: Bool) -> Int32? {
        if localOnly {
            var entry = stat()
            guard fstatat(parent, name, &entry, AT_SYMLINK_NOFOLLOW) == 0 else {
                if report { recordError(errno) }
                return nil
            }
            guard entry.st_dev == device, entry.kind != S_IFLNK, entry.st_flags & UInt32(SF_DATALESS) == 0 else {
                if report { issues.insert(.incomplete) }
                return nil
            }
        }
        let fd = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC | flags)
        guard fd >= 0 else {
            if report {
                // macOS can report ENOTDIR for a symlink opened with O_DIRECTORY.
                var entry = stat()
                let code = errno
                if code == ENOTDIR, fstatat(parent, name, &entry, AT_SYMLINK_NOFOLLOW) == 0, entry.kind == S_IFLNK {
                    issues.insert(.incomplete)
                } else {
                    recordError(code)
                }
            }
            return nil
        }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_dev == device,
              !localOnly || info.st_flags & UInt32(SF_DATALESS) == 0 else {
            if report { issues.insert(.incomplete) }
            close(fd)
            return nil
        }
        return fd
    }

    func children(_ url: URL) throws -> [URL] {
        if root == nil, info(url, follow: true)?.kind != S_IFDIR { return [] }
        var result: [URL] = []
        try enumerate(url, follow: true) { name in
            guard budget.entries > 0, result.count < 2_048 else {
                issues.insert(.incomplete)
                return false
            }
            budget.entries -= 1
            result.append(url.appendingPathComponent(name, isDirectory: false))
            return true
        }
        return result.sorted { $0.path < $1.path }
    }

    func info(_ url: URL, follow: Bool = false, report: Bool = true) -> stat? {
        if root != nil {
            return withScopedParent(url, report: report) { parent, name, device in
                var entry = stat()
                guard fstatat(parent, name, &entry, AT_SYMLINK_NOFOLLOW) == 0 else {
                    if report { recordError(errno) }
                    return nil
                }
                guard entry.st_dev == device, !follow || entry.kind != S_IFLNK else {
                    if report { issues.insert(.incomplete) }
                    return nil
                }
                return entry
            }
        }
        var value = stat()
        let flags = follow ? 0 : AT_SYMLINK_NOFOLLOW
        if fstatat(AT_FDCWD, url.path, &value, flags) == 0 { return value }
        if report { recordError(errno) }
        return nil
    }

    func isFile(_ url: URL, follow: Bool = false) -> Bool {
        info(url, follow: follow)?.kind == S_IFREG
    }

    func read(_ url: URL, rejectLinkedParents: Bool = false) -> Data? {
        let limit = 256 * 1_024
        let linkFlags = rejectLinkedParents ? O_NOFOLLOW_ANY : O_NOFOLLOW
        let fd: Int32
        if root != nil {
            guard let opened = withScopedParent(url, report: true, { parent, name, device in
                scopedOpen(parent, name, flags: 0, device: device, report: true)
            }) else { return nil }
            fd = opened
        } else {
            fd = open(url.path, O_RDONLY | O_NONBLOCK | linkFlags | O_CLOEXEC)
        }
        guard fd >= 0 else {
            recordError(errno)
            return nil
        }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var value = stat()
        guard fstat(fd, &value) == 0, value.kind == S_IFREG, value.st_size <= limit,
              root == nil || value.st_nlink == 1 else {
            issues.insert(.incomplete)
            return nil
        }
        do {
            let data = try file.read(upToCount: limit + 1) ?? Data()
            if data.count <= limit { return data }
        } catch {}
        issues.insert(.incomplete)
        return nil
    }

    func size(_ root: URL, allocated: Bool = false) throws -> Int64? {
        guard budget.sizeEntries > 0, let rootInfo = info(root, follow: allocated, report: allocated),
              rootInfo.kind == S_IFDIR else {
            return nil
        }
        var itemBudget = 3_000
        var bytes: Int64 = 0
        var files: Set<ino_t> = []
        func measure(_ url: URL, depth: Int) throws -> Bool {
            guard depth <= 24 else { return false }
            return try enumerate(url, follow: false, report: allocated) { name in
                guard itemBudget > 0, budget.sizeEntries > 0 else { return false }
                itemBudget -= 1
                budget.sizeEntries -= 1
                let child = url.appendingPathComponent(name, isDirectory: false)
                guard let value = info(child, report: allocated), value.st_dev == rootInfo.st_dev else { return false }
                if localOnly && value.st_flags & UInt32(SF_DATALESS) != 0 { return false }
                switch value.kind {
                case S_IFDIR:
                    return try measure(child, depth: depth + 1)
                case S_IFREG:
                    guard files.insert(value.st_ino).inserted else { return true }
                    let (blocks, blockOverflow) = value.st_blocks.multipliedReportingOverflow(by: 512)
                    guard !allocated || (!blockOverflow && blocks >= 0) else { return false }
                    let contribution = allocated ? blocks : value.st_size
                    let (sum, overflow) = bytes.addingReportingOverflow(contribution)
                    guard !overflow, contribution >= 0 else { return false }
                    bytes = sum
                    return true
                case S_IFLNK:
                    return !allocated
                default:
                    return false
                }
            }
        }
        return try measure(root, depth: 0) ? bytes : nil
    }

    @discardableResult
    private func enumerate(_ url: URL, follow: Bool, report: Bool = true,
                           _ visit: (String) throws -> Bool) throws -> Bool {
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | (follow ? 0 : O_NOFOLLOW)
        let fd: Int32
        if root != nil {
            guard let opened = withScopedParent(url, report: report, { parent, name, device in
                scopedOpen(parent, name, flags: O_DIRECTORY, device: device, report: report)
            }) else { return false }
            fd = opened
        } else {
            fd = open(url.path, flags)
        }
        guard fd >= 0 else {
            if report { recordError(errno) }
            return false
        }
        guard let directory = fdopendir(fd) else {
            if report { recordError(errno) }
            close(fd)
            return false
        }
        defer { closedir(directory) }
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let entry = readdir(directory) else {
                if errno == 0 { return true }
                if report { recordError(errno) }
                return false
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                String(bytes: $0.prefix(length), encoding: .utf8)
            }
            guard let name else {
                if report { issues.insert(.incomplete) }
                return false
            }
            if name != ".", name != "..", try !visit(name) { return false }
        }
    }

    private func recordError(_ code: Int32) {
        switch code {
        case ENOENT, ENOTDIR: break
        case EACCES, EPERM: issues.insert(.permission)
        default: issues.insert(.incomplete)
        }
    }
}

extension stat {
    var kind: mode_t { st_mode & mode_t(S_IFMT) }
}

enum DockerEndpoint: String {
    case version = "/version"
    case volumes = "/volumes"
}

enum LocalDockerQuery {
    struct SocketIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
    }

    static func identity(socket: URL, files: InventoryFiles,
                         isSocket: (stat) -> Bool = { $0.kind == S_IFSOCK }) -> SocketIdentity? {
        guard let entry = files.info(socket, follow: true) else { return nil }
        guard isSocket(entry), entry.st_nlink == 1 else {
            files.issues.insert(.incomplete)
            return nil
        }
        guard entry.st_uid == geteuid() else {
            files.issues.insert(.permission)
            return nil
        }
        return SocketIdentity(device: entry.st_dev, inode: entry.st_ino)
    }

    static func get(_ endpoint: DockerEndpoint, socket: URL) throws -> Data {
        let limit = 512 * 1_024
        return try BoundedProcess.run(
            executable: URL(fileURLWithPath: "/usr/bin/curl"),
            arguments: ["--disable", "--silent", "--fail", "--globoff", "--noproxy", "*",
                        "--proto", "=http", "--unix-socket", socket.path,
                        "--connect-timeout", "1", "--max-time", "3", "--max-filesize", String(limit),
                        "--request", "GET", "--url", "http://localhost" + endpoint.rawValue],
            timeout: .seconds(4), outputLimit: limit
        )
    }
}

enum BoundedProcess {
    enum Failure: Error, Equatable { case inaccessible, outputLimit, timeout, commandFailed }

    static func run(executable: URL, arguments: [String], timeout: DispatchTimeInterval,
                    outputLimit: Int) throws -> Data {
        try Task.checkCancellation()
        let pipe = Pipe()
        let reader = pipe.fileHandleForReading
        let fd = reader.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw Failure.inaccessible }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        try? pipe.fileHandleForWriting.close()
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }

        var buffer = [UInt8](repeating: 0, count: 8_192)
        var data = Data()
        let deadline = DispatchTime.now() + timeout
        while DispatchTime.now() < deadline {
            try Task.checkCancellation()
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard data.count + count <= outputLimit else { throw Failure.outputLimit }
                data.append(contentsOf: buffer.prefix(count))
            } else {
                if count == 0, !process.isRunning {
                    guard process.terminationStatus == 0 else { throw Failure.commandFailed }
                    return data
                }
                if count < 0, errno != EAGAIN, errno != EINTR { throw Failure.inaccessible }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        throw Failure.timeout
    }
}
