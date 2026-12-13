import Darwin
import Foundation

struct FileStamp: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let mode: mode_t
    let owner: uid_t
    let links: nlink_t
    let size: off_t
    let flags: UInt32
    struct Timestamp: Equatable, Sendable {
        let seconds: Int
        let nanoseconds: Int

        init(_ time: timespec) {
            seconds = time.tv_sec
            nanoseconds = time.tv_nsec
        }
    }

    let created: Timestamp
    let modified: Timestamp
    let changed: Timestamp

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        mode = info.st_mode
        owner = info.st_uid
        links = info.st_nlink
        size = info.st_size
        flags = info.st_flags
        created = Timestamp(info.st_birthtimespec)
        modified = Timestamp(info.st_mtimespec)
        changed = Timestamp(info.st_ctimespec)
    }
}

struct ReviewSnapshot: Equatable, Sendable {
    static let entryLimit = 10_000
    let rule: OutputRule
    let project: FileStamp
    let manifest: FileStamp
    let target: FileStamp
    let ancestors: [FileStamp]
    let entries: [String: FileStamp]
    let bytes: Int64

    static func capture(project: URL, target: URL, rule: OutputRule,
                        expectedDevice: dev_t, budget: inout Int) throws -> ReviewSnapshot {
        try Task.checkCancellation()
        let relative = try SafetyPolicy.relativePath(project: project, target: target)
        guard try OutputRule.match(relative, manifests: [rule.manifest]) == rule else { throw ReviewBlock.unsupported }
        let components = try SafetyPolicy.components(project)
        let homeDepth = NSHomeDirectory().split(separator: "/").count
        var ancestors: [FileStamp] = []
        var current = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard current >= 0 else { throw failure() }
        defer { close(current) }
        for (index, name) in components.enumerated() {
            let owned = index >= homeDepth - 1
            let next = try checkedOpen(current, name, directory: true, device: owned ? expectedDevice : nil, owned: owned)
            close(current)
            current = next.fd
            if owned { ancestors.append(next.stamp) }
        }
        let projectStamp = try stamp(current)
        try canonical(current, matches: project)
        let marker = try checkedOpen(current, rule.manifest, directory: false, device: expectedDevice)
        defer { close(marker.fd) }
        let projectFD = dup(current)
        guard projectFD >= 0 else { throw failure() }
        defer { close(projectFD) }
        for name in relative.dropLast() {
            let next = try checkedOpen(current, name, directory: true, device: expectedDevice)
            close(current)
            current = next.fd
            ancestors.append(next.stamp)
        }
        guard let leaf = relative.last else { throw ReviewBlock.unsafePath }
        let output = try checkedOpen(current, leaf, directory: true, device: expectedDevice)
        defer { close(output.fd) }
        var entries: [String: FileStamp] = [:]
        var bytes: Int64 = 0
        try walk(output.fd, path: [], rule: rule, device: projectStamp.device,
                 budget: &budget, entries: &entries, bytes: &bytes)
        if rule == .moduleCache, bytes <= (entries["modules.timestamp"]?.size ?? 0) {
            throw ReviewBlock.incomplete
        }

        // Recheck the containing directory, marker and target while all three descriptors are pinned.
        try canonical(projectFD, matches: project)
        try canonical(output.fd, matches: target)
        try permissionToMove(current)
        guard try stamp(projectFD) == projectStamp, try stamp(marker.fd) == marker.stamp,
              try stamp(output.fd) == output.stamp, try lookup(current, leaf) == output.stamp
        else { throw ReviewBlock.changed }
        return ReviewSnapshot(rule: rule, project: projectStamp, manifest: marker.stamp, target: output.stamp,
                              ancestors: ancestors, entries: entries, bytes: bytes)
    }

    private static func walk(_ fd: Int32, path: [String], rule: OutputRule, device: dev_t, budget: inout Int,
                             entries: inout [String: FileStamp], bytes: inout Int64) throws {
        guard path.count <= 24 else { throw ReviewBlock.incomplete }
        let copy = dup(fd)
        guard copy >= 0 else { throw failure() }
        guard let stream = fdopendir(copy) else {
            let reason = failure()
            close(copy)
            throw reason
        }
        defer { closedir(stream) }
        let initialBytes = bytes
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw failure() }
                break
            }
            let count = Int(entry.pointee.d_namlen)
            guard let name = withUnsafeBytes(of: &entry.pointee.d_name, {
                String(bytes: $0.prefix(count), encoding: .utf8)
            }) else { throw ReviewBlock.incomplete }
            if name == "." || name == ".." { continue }
            guard budget > 0, entries.count < entryLimit else { throw ReviewBlock.incomplete }
            budget -= 1
            let childPath = path + [name]
            let info = try lookup(fd, name)
            let directory = info.mode & mode_t(S_IFMT) == S_IFDIR
            guard !SafetyPolicy.forbiddenComponent(name), rule.permits(childPath, directory: directory)
            else { throw ReviewBlock.protectedContent }
            let child = try checkedOpen(fd, name, directory: directory, device: device)
            defer { close(child.fd) }
            guard child.stamp == info else { throw ReviewBlock.changed }
            entries[childPath.joined(separator: "/")] = info
            if directory {
                try walk(child.fd, path: childPath, rule: rule, device: device,
                         budget: &budget, entries: &entries, bytes: &bytes)
            } else {
                try checkHeader(child.fd, name: name, size: info.size, rule: rule)
                let (sum, overflow) = bytes.addingReportingOverflow(info.size)
                guard !overflow, info.size >= 0 else { throw ReviewBlock.incomplete }
                bytes = sum
            }
            guard try stamp(child.fd) == info, try lookup(fd, name) == info else { throw ReviewBlock.changed }
        }
        guard bytes > initialBytes else { throw ReviewBlock.incomplete }
    }

    // The header filters out misnamed files. It does not establish origin or reproducibility.
    private static func checkHeader(_ fd: Int32, name: String, size: off_t, rule: OutputRule) throws {
        if rule == .moduleCache, name == "modules.timestamp" {
            guard size == 0 else { throw ReviewBlock.unrecognizedFormat }
            return
        }

        let readCount = rule == .moduleCache ? 4 : 10
        var header = [UInt8](repeating: 0, count: readCount)
        let bytesRead = header.withUnsafeMutableBytes { pread(fd, $0.baseAddress, $0.count, 0) }
        guard bytesRead >= 0 else { throw failure() }
        guard bytesRead == readCount else { throw ReviewBlock.unrecognizedFormat }

        if rule == .moduleCache {
            let magic: [UInt8] = name.hasSuffix(".pcm") ? [0x43, 0x50, 0x43, 0x48] : [0xE2, 0x9C, 0xA8, 0x0E]
            guard header == magic, size > off_t(readCount) else { throw ReviewBlock.unrecognizedFormat }
        } else {
            let majorVersion = UInt16(header[6]) << 8 | UInt16(header[7])
            let constantPoolCount = UInt16(header[8]) << 8 | UInt16(header[9])
            guard header.prefix(4).elementsEqual([0xCA, 0xFE, 0xBA, 0xBE]),
                  size >= 24, majorVersion >= 45, constantPoolCount > 1
            else { throw ReviewBlock.unrecognizedFormat }
        }
    }

    private static func lookup(_ parent: Int32, _ name: String) throws -> FileStamp {
        var info = stat()
        guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw failure() }
        let kind = info.st_mode & mode_t(S_IFMT)
        if kind == S_IFLNK || (kind == S_IFREG && info.st_nlink != 1) { throw ReviewBlock.link }
        guard kind == S_IFDIR || kind == S_IFREG else { throw ReviewBlock.protectedContent }
        return FileStamp(info)
    }

    private static func checkedOpen(_ parent: Int32, _ name: String, directory: Bool,
                                    device: dev_t?, owned: Bool = true) throws -> (fd: Int32, stamp: FileStamp) {
        let before = try lookup(parent, name)
        guard before.mode & mode_t(S_IFMT) == (directory ? S_IFDIR : S_IFREG) else { throw ReviewBlock.changed }
        if let device, before.device != device { throw ReviewBlock.volume }
        if owned {
            let required: mode_t = directory ? 0o500 : 0o400
            guard geteuid() != 0, before.owner == geteuid(), before.mode & required == required,
                  before.mode & 0o002 == 0,
                  before.flags & UInt32(UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND) == 0
            else { throw ReviewBlock.permission }
        }
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | (directory ? O_DIRECTORY : 0)
        let fd = openat(parent, name, flags)
        guard fd >= 0 else { throw failure() }
        do {
            guard try stamp(fd) == before else { throw ReviewBlock.changed }
            return (fd, before)
        } catch {
            close(fd)
            throw error
        }
    }

    private static func permissionToMove(_ fd: Int32) throws {
        guard try stamp(fd).mode & 0o200 != 0, faccessat(fd, ".", R_OK | W_OK | X_OK, 0) == 0
        else { throw ReviewBlock.permission }
    }

    private static func stamp(_ fd: Int32) throws -> FileStamp {
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw failure() }
        return FileStamp(info)
    }

    private static func canonical(_ fd: Int32, matches url: URL) throws {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0, let actual = String(validatingUTF8: buffer),
              actual == url.path else { throw ReviewBlock.changed }
    }

    private static func failure() -> ReviewBlock {
        switch errno {
        case ENOENT, ENOTDIR: return .missing
        case EACCES, EPERM, EROFS: return .permission
        case ELOOP: return .link
        default: return .incomplete
        }
    }
}
