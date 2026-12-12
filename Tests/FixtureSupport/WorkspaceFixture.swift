import Darwin
import Foundation

// Test-only. Anchor fixtures to the checkout, independent of the launch directory and .build.
public final class WorkspaceFixture {
    public enum SafetyError: Error { case unexpectedDirectory, unexpectedSource }
    public let root: URL
    private let directory: Int32

    public init() throws {
        let source = URL(fileURLWithPath: #filePath, isDirectory: false)
        let workspace = source.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard #filePath.hasPrefix("/"), workspace.path != "/",
              workspace.resolvingSymlinksInPath().path == workspace.path,
              FileManager.default.fileExists(atPath: workspace.appendingPathComponent("Package.swift", isDirectory: false).path)
        else { throw SafetyError.unexpectedDirectory }
        root = workspace.appendingPathComponent("DevCleanerFixture-" + UUID().uuidString, isDirectory: true)
        guard mkdir(root.path, 0o700) == 0 else { throw CocoaError(.fileWriteUnknown) }
        let fd = open(root.path, O_DIRECTORY | O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        directory = fd
    }

    deinit { close(directory) }

    public func tearDown() throws {
        var expected = stat()
        var current = stat()
        guard fstat(directory, &expected) == 0, lstat(root.path, &current) == 0,
              current.st_mode & mode_t(S_IFMT) == S_IFDIR, current.st_uid == geteuid(),
              expected.st_dev == current.st_dev, expected.st_ino == current.st_ino,
              root.resolvingSymlinksInPath().path == root.path
        else { throw SafetyError.unexpectedDirectory }
        try FileManager.default.removeItem(at: root)
    }
}
