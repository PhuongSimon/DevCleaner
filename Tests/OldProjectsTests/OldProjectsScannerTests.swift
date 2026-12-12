import Foundation
import FixtureSupport
import XCTest
@testable import OldProjects

final class OldProjectsScannerTests: XCTestCase {
    private let files = FileManager.default

    func testProjectTypesAndOutputEvidence() throws {
        let root = try fixture()
        try write("web/package.json", in: root)
        try write("web/node_modules/dependency/index.js", in: root)
        try write("web/.next/BUILD_ID", in: root)
        try write("web/build/manual.txt", in: root)
        try write("web/dist/index.html", in: root)
        try write("web/dist/assets/main.js", in: root)
        try write("web/target/notes.txt", in: root)
        try write("web/src/index.js", in: root)
        try write("web/src/example/package.json", in: root)
        try write("web/src/example/node_modules/example/index.js", in: root)
        try write("jvm/pom.xml", in: root)
        try write("jvm/build.gradle", in: root)
        try write("jvm/target/classes/Foo.class", in: root)
        try write("jvm/build/classes/Foo.class", in: root)
        try write("kotlin/build.gradle.kts", in: root)
        try write("kotlin/build/libs/fixture.jar", in: root)
        try write("python/pyproject.toml", in: root)
        try write("python/.venv/pyvenv.cfg", in: root)
        try write("python/dist/example-1-py3-none-any.whl", in: root)
        try write("python/node_modules/manual.txt", in: root)
        try write("named-only/.next/BUILD_ID", in: root)
        try write("named-only/node_modules/notes.txt", in: root)
        try write("named-only/target/notes.txt", in: root)
        try write("named-only/build/classes/notes.txt", in: root)
        try write("named-only/dist/example.whl", in: root)
        try write("named-only/.venv/pyvenv.cfg", in: root)
        try write("unconfirmed/package.json", in: root)
        try write("unconfirmed/.next/notes.txt", in: root)
        try write("unconfirmed/dist/index.html", in: root)
        try write("unconfirmed-py/pyproject.toml", in: root)
        try write("unconfirmed-py/.venv/notes.txt", in: root)
        try write("unconfirmed-py/dist/backup.tar.gz", in: root)

        let result = try OldProjectsScanner.scan(roots: [root])
        XCTAssertFalse(result.isPartial)
        let artifacts = Dictionary(uniqueKeysWithValues: result.projects.map {
            ($0.url.lastPathComponent, $0.artifacts.map { $0.url.lastPathComponent })
        })
        XCTAssertEqual(artifacts, [
            "web": [".next", "dist", "node_modules"],
            "example": ["node_modules"],
            "jvm": ["build", "target"],
            "kotlin": ["build"],
            "python": [".venv", "dist"],
            "unconfirmed": [],
            "unconfirmed-py": []
        ])
        XCTAssertEqual(result.projects.first { $0.url.lastPathComponent == "jvm" }?.manifests,
                       ["build.gradle", "pom.xml"])
    }

    func testOverlappingRootsAndArtifactTreesAreScannedOnce() throws {
        let root = try fixture()
        try write("app/package.json", in: root)
        try write("app/node_modules/dep/package.json", in: root)
        try write("app/node_modules/dep/node_modules/a/index.js", in: root)
        try write("app/workspaces/local/package.json", in: root)
        try write("app-copy/pyproject.toml", in: root)
        try write("app-copy/.venv/pyvenv.cfg", in: root)
        let app = root.appendingPathComponent("app", isDirectory: true)
        let dependency = app.appendingPathComponent("node_modules/dep", isDirectory: true)
        let appCopy = root.appendingPathComponent("app-copy", isDirectory: true)
        let result = try OldProjectsScanner.scan(roots: [dependency, appCopy, app, app])

        XCTAssertFalse(result.isPartial)
        XCTAssertEqual(Set(result.projects.map { $0.url.lastPathComponent }), ["app", "app-copy", "local"])
        XCTAssertEqual(result.projects.count, 3)
        XCTAssertEqual(result.projects.flatMap(\.artifacts).count, 2)
    }

    func testSymlinksAreSkippedAtEveryBoundary() throws {
        let root = try fixture()
        let outside = try fixture()
        try write("external/package.json", in: outside)
        try write("external/node_modules/lib.js", in: outside, content: String(repeating: "x", count: 1000))
        try write("web/package.json", in: root)
        try write("web/node_modules/local.js", in: root, content: "abc")
        try write("fake/build/classes/Foo.class", in: root)
        try write("maven/pom.xml", in: root)
        let externalProject = outside.appendingPathComponent("external", isDirectory: true)
        let link = root.appendingPathComponent("outside")
        try files.createSymbolicLink(at: link, withDestinationURL: outside)
        try files.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
        try files.createSymbolicLink(at: root.appendingPathComponent("web/node_modules/link"), withDestinationURL: externalProject)
        try files.createSymbolicLink(at: root.appendingPathComponent("fake/build.gradle"),
                                     withDestinationURL: externalProject.appendingPathComponent("package.json"))
        try files.createSymbolicLink(at: root.appendingPathComponent("maven/target"),
                                     withDestinationURL: externalProject.appendingPathComponent("node_modules"))
        let result = try OldProjectsScanner.scan(roots: [root])
        XCTAssertFalse(result.isPartial)
        XCTAssertEqual(Set(result.projects.map { $0.url.lastPathComponent }), ["maven", "web"])
        XCTAssertEqual(result.projects.flatMap(\.artifacts).map(\.size), [3])

        let intermediate = link.appendingPathComponent("external", isDirectory: true)
        let refused = try OldProjectsScanner.scan(roots: [link, intermediate])
        XCTAssertEqual(Set(refused.unavailableRoots), [link, intermediate])
        XCTAssertTrue(refused.isPartial)
        XCTAssertTrue(refused.projects.isEmpty)
    }

    func testProtectedTreesAndReadOnlyMetadata() throws {
        let root = try fixture()
        try write("web/package.json", in: root)
        try write("web/package-lock.json", in: root)
        try write("web/.env.local", in: root)
        try write("web/.git/worktrees/stashed/package.json", in: root)
        try write("web/backups/snapshot/package.json", in: root)
        try write("web/src/app.js", in: root)
        try write("web/node_modules/local/index.js", in: root, content: "hello")
        try write("web/node_modules/.package-lock.json", in: root)
        try write("web/.next/BUILD_ID", in: root)
        try write("web/.next/nested/.env.production", in: root)
        try write("web/build/asset-manifest.json", in: root)
        try write("web/build/nested/yarn.lock", in: root)
        try write("web/dist/asset-manifest.json", in: root)
        try write("web/dist/user.sqlite", in: root)
        let knownDate = Date(timeIntervalSince1970: 1_650_000_000)
        let modules = root.appendingPathComponent("web/node_modules")
        try files.setAttributes([.modificationDate: knownDate], ofItemAtPath: modules.path)
        let before = try snapshot(root)

        let result = try OldProjectsScanner.scan(roots: [root])

        XCTAssertFalse(result.isPartial)
        XCTAssertEqual(result.projects.count, 1)
        let artifacts = try XCTUnwrap(result.projects.first?.artifacts)
        XCTAssertEqual(artifacts.map { $0.url.lastPathComponent }, ["node_modules"])
        XCTAssertEqual(artifacts.first?.size, 5)
        XCTAssertEqual(artifacts.first?.modificationDate, knownDate)
        XCTAssertEqual(try snapshot(root), before)
    }

    func testMissingRootsAndDepthLimitReportPartialResults() throws {
        let root = try fixture()
        try write("web/package.json", in: root)
        let deep = Array(repeating: "dir", count: 70).joined(separator: "/")
        try write("\(deep)/pom.xml", in: root)
        let missing = root.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        let result = try OldProjectsScanner.scan(roots: [root, missing])

        XCTAssertTrue(result.isPartial)
        XCTAssertEqual(result.unavailableRoots, [missing])
        XCTAssertEqual(result.projects.map { $0.url.lastPathComponent }, ["web"])
    }

    func testCancellationStopsScan() throws {
        let root = try fixture()
        let completed = expectation(description: "Scanner observes cancellation")
        Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try OldProjectsScanner.scan(roots: [root])
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
            completed.fulfill()
        }
        wait(for: [completed], timeout: 5)
    }

    func testUnreadableRootDoesNotSuppressReadableSibling() throws {
        let root = try fixture()
        try write("readable/pom.xml", in: root)
        try write("denied/pom.xml", in: root)
        let readable = root.appendingPathComponent("readable", isDirectory: true)
        let denied = root.appendingPathComponent("denied", isDirectory: true)
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: denied.path) }
        guard !files.isReadableFile(atPath: denied.path) else {
            throw XCTSkip("Runner can read directories with mode 000")
        }

        let scan = try OldProjectsScanner.scan(roots: [readable, denied])
        XCTAssertEqual(scan.projects.map(\.url), [readable])
        XCTAssertEqual(scan.unavailableRoots, [denied])
        XCTAssertTrue(scan.review.isPartial)
    }

    private func fixture() throws -> URL {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        return fixture.root
    }

    private func write(_ path: String, in root: URL, content: String = "{}") throws {
        let url = root.appendingPathComponent(path)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url, options: .withoutOverwriting)
    }

    private struct SnapshotEntry: Equatable {
        let type: FileAttributeType
        let modificationDate: Date?
        let contents: Data?
    }

    private func snapshot(_ root: URL) throws -> [String: SnapshotEntry] {
        let enumerator = try XCTUnwrap(files.enumerator(at: root, includingPropertiesForKeys: nil))
        var entries: [String: SnapshotEntry] = [:]
        for case let url as URL in enumerator {
            let attrs = try files.attributesOfItem(atPath: url.path)
            let type = try XCTUnwrap(attrs[.type] as? FileAttributeType)
            entries[url.path] = SnapshotEntry(
                type: type,
                modificationDate: attrs[.modificationDate] as? Date,
                contents: type == .typeRegular ? try Data(contentsOf: url) : nil
            )
        }
        return entries
    }
}
