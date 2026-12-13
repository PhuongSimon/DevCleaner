import Darwin
import Foundation
import FixtureSupport
import XCTest
@testable import PackageInventory

final class DeveloperCacheTests: XCTestCase {
    private actor Results {
        var rows: [DeveloperCacheResult] = []
        func append(_ row: DeveloperCacheResult) { rows.append(row) }
    }

    func testAllowlistMeasuresNestedFilesAndCountsHardlinkOnce() async throws {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        let file = try write(".npm/_cacache/nested/chunk", in: fixture.root)
        try FileManager.default.linkItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent("copy"))
        _ = try write(".npm/config", in: fixture.root)
        _ = try write(".m2/repository/dependency.jar", in: fixture.root)
        var info = stat()
        XCTAssertEqual(lstat(file.path, &info), 0)
        let results = Results()
        try await DeveloperCacheScanner.scan(home: fixture.root) { await results.append($0) }

        let rows = await results.rows
        XCTAssertEqual(rows.count, DeveloperCacheScanner.sourceCount)
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
        XCTAssertEqual(rows.first { $0.name == "npm" }?.status, .measured(info.st_blocks * 512))
        XCTAssertEqual(rows.first { $0.name == "pip" }?.status, .missing)
        XCTAssertEqual(rows.first { $0.name == "Maven · Repository" }?.reviewOnly, true)
        XCTAssertFalse(rows.contains { $0.location.lastPathComponent == "config" })
    }

    func testLinkedRootAndNestedLinkAreIncomplete() async throws {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        let external = try write("other/file", in: fixture.root)
        let npm = try write(".npm/_cacache/chunk", in: fixture.root)
        let brew = fixture.root.appendingPathComponent("Library/Caches/Homebrew")
        try FileManager.default.createDirectory(at: brew.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: brew, withDestinationURL: external.deletingLastPathComponent())
        try FileManager.default.createSymbolicLink(at: npm.deletingLastPathComponent().appendingPathComponent("alias"),
                                                   withDestinationURL: external)
        let results = Results()
        try await DeveloperCacheScanner.scan(home: fixture.root) { await results.append($0) }

        let rows = await results.rows
        XCTAssertEqual(rows.first { $0.name == "Homebrew" }?.status, .incomplete)
        XCTAssertEqual(rows.first { $0.name == "npm" }?.status, .incomplete)
        XCTAssertEqual(try Data(contentsOf: external), Data("fixture".utf8))
    }

    func testPermissionFailureDoesNotHideOtherRows() async throws {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        let file = try write(".npm/_cacache/chunk", in: fixture.root)
        let directory = file.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        if access(directory.path, R_OK | X_OK) == 0 { throw XCTSkip("Runner bypasses permissions") }
        let results = Results()
        try await DeveloperCacheScanner.scan(home: fixture.root) { await results.append($0) }

        let rows = await results.rows
        XCTAssertEqual(rows.first { $0.name == "npm" }?.status, .permission)
        XCTAssertEqual(rows.first { $0.name == "pip" }?.status, .missing)
    }

    func testCancellationStopsAfterDeliveredBatch() async throws {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        let results = Results()
        do {
            try await Task {
                try await DeveloperCacheScanner.scan(home: fixture.root) {
                    await results.append($0)
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let rows = await results.rows
        XCTAssertEqual(rows.count, 1)
    }

    private func write(_ path: String, in root: URL) throws -> URL {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: file, options: .withoutOverwriting)
        return file
    }
}
