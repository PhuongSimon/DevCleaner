import Foundation
import FixtureSupport
import XCTest
@testable import OldProjects

final class SafetyPolicyTests: XCTestCase {
    private let files = FileManager.default
    private let cache = ".build/arm64-apple-macosx/debug/ModuleCache"

    func testFixtureRejectsReplacedDirectoryAndUnexpectedMoveSource() throws {
        let container = try fixture()
        let app = try maven("app", in: container)
        let other = try maven("other", in: container)
        let otherTarget = other.appendingPathComponent("target", isDirectory: true)
        do {
            try fakeTrash(otherTarget, expectedProject: app, destination: container.appendingPathComponent("trash"))
            XCTFail("Unexpected move source accepted")
        } catch {
            XCTAssertEqual(error as? WorkspaceFixture.SafetyError, .unexpectedSource)
        }
        XCTAssertTrue(files.fileExists(atPath: otherTarget.path))

        let subject = try WorkspaceFixture()
        try files.moveItem(at: subject.root, to: container.appendingPathComponent("original"))
        try files.moveItem(at: other, to: subject.root)
        do {
            try subject.tearDown()
            XCTFail("Replaced directory removed")
        } catch {
            XCTAssertEqual(error as? WorkspaceFixture.SafetyError, .unexpectedDirectory)
        }
        try files.moveItem(at: subject.root, to: other)
        XCTAssertTrue(files.fileExists(atPath: otherTarget.path))
    }

    func testOnlyExplicitProjectsAndVerifiedLayoutsCanBeSelected() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        try write("build.gradle.kts", in: app)
        try write("build/classes/kotlin/main/demo/Example.class", in: app)
        try write("Package.swift", in: app)
        try write(cache + "/ABCDEF123/Foundation-123ABC.pcm", in: app)
        try write("package.json", in: app)
        try write("node_modules/package/index.js", in: app)
        try write("pyproject.toml", in: app)
        try write(".venv/pyvenv.cfg", in: app)
        let unselected = try OldProjectsScanner.scan(roots: [root]).review
        XCTAssertTrue(unselected.items.allSatisfy { $0.block == .unselectedRoot })

        let preview = try OldProjectsScanner.scan(roots: [app]).review
        let allowed = preview.items.filter { $0.block == nil }
        XCTAssertEqual(Set(allowed.map { $0.url.lastPathComponent }), ["ModuleCache", "build", "target"])
        XCTAssertEqual(allowed.filter(\.isCache).count, 1)
        XCTAssertEqual(preview.items.compactMap(\.block), [.unsupported, .unsupported])
        var request = ReviewSelection(preview: preview)
        XCTAssertTrue(request.selected.isEmpty)
        XCTAssertFalse(request.ready)
        for item in preview.items { request.select(item.id, enabled: true) }
        XCTAssertEqual(request.selected.count, 3)
        XCTAssertFalse(request.ready)
        request.confirm(app, enabled: true)
        XCTAssertTrue(request.ready)
        request.select(allowed[0].id, enabled: false)
        XCTAssertFalse(request.ready)
        request.confirm(app, enabled: true)
        XCTAssertFalse(CleanupExecutor.canClean)
        XCTAssertEqual(process(request, operation: .trash { _ in XCTFail("Dry-run authorization reused") }),
                       [.blocked(.locked), .blocked(.locked)])
        XCTAssertEqual(process(request), [.checked, .checked])
        XCTAssertEqual(process(request), [.blocked(.locked), .blocked(.locked)])
        XCTAssertTrue(files.fileExists(atPath: app.appendingPathComponent("target/classes/A.class").path))
    }

    func testComponentBoundariesTraversalAndBroadRoots() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let sibling = try maven("app-copy", in: root)
        let siblingTarget = sibling.appendingPathComponent("target")
        let traversal = try XCTUnwrap(URL(string: app.absoluteString + "../app-copy/target"))
        let encoded = try XCTUnwrap(URL(string: app.absoluteString + "%2e%2e/app-copy/target"))
        for target in [siblingTarget, traversal, encoded, app] {
            assertUnsafe(project: app, target: target)
        }
        for path in ["/", "/Users", NSHomeDirectory(), NSHomeDirectory() + "/Documents",
                     "/System/Library", "/Applications/Example.app", "/usr/local/Cellar/x/1"] {
            let broad = URL(fileURLWithPath: path, isDirectory: true)
            assertUnsafe(project: broad, target: broad.appendingPathComponent("target", isDirectory: true))
        }
        for component in [".git", "Library", "node_modules", "Cellar", "Docker/volumes", ".docker", "src", ".ssh"] {
            let protected = app.appendingPathComponent(component, isDirectory: true)
            assertUnsafe(project: protected, target: protected.appendingPathComponent("target", isDirectory: true))
        }
    }

    func testNestedAndDuplicateSelectionsAreRejectedByComponent() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let target = app.appendingPathComponent("target", isDirectory: true)
        let child = target.appendingPathComponent("classes", isDirectory: true)
        let similar = app.appendingPathComponent("target-copy", isDirectory: true)
        XCTAssertEqual(ReviewBatch.overlapping([child, similar, target]), [child, target])
        XCTAssertEqual(ReviewBatch.overlapping([target, target]), [target])
        XCTAssertEqual(ReviewBatch.overlapping([target, similar]), [])
        let nested = try OldProjectsScanner.scan(roots: [app, child]).review
        XCTAssertEqual(nested.items.first?.block, .overlap)
    }

    func testDenylistUnverifiedContentAndLinksBlockEntireTree() throws {
        let root = try fixture()
        for (index, name) in ["Example.java", "main.swift", "package.json", "pom.xml", "yarn.lock",
                              ".package-lock.json", "id_rsa", ".env", ".git/config", "db.sqlite", "secret.pem",
                              "data/Example.class", "node_modules/x/A.class", "Docker/volumes/A.class",
                              "unknown.bin"].enumerated() {
            let app = try maven("app\(index)", in: root)
            try write("target/classes/" + name, in: app)
            let preview = try OldProjectsScanner.scan(roots: [app]).review
            XCTAssertFalse(preview.items.contains { $0.block == nil })
        }
        let app = try maven("links", in: root)
        let file = app.appendingPathComponent("target/classes/A.class")
        try files.linkItem(at: file, to: root.appendingPathComponent("duplicate.class"))
        XCTAssertEqual(try OldProjectsScanner.scan(roots: [app]).review.items.first?.block, .link)
        let other = try maven("other", in: root)
        try files.createSymbolicLink(at: other.appendingPathComponent("target/classes/B.class"), withDestinationURL: file)
        XCTAssertEqual(try OldProjectsScanner.scan(roots: [other]).review.items.first?.block, .link)
        try write("Package.swift", in: app)
        try write(cache + "/ABCDEF123/Foundation-123ABC.pcm", in: app)
        try write(cache + "/helper.swift", in: app)
        XCTAssertFalse(try OldProjectsScanner.scan(roots: [app]).review.items.contains { $0.block == nil })
    }

    func testParentSymlinkRootReplacementAndMissingTargetBeforeAction() throws {
        let root = try fixture()
        let app = try maven("parent/app", in: root)
        let first = try confirmed([app])
        let parent = root.appendingPathComponent("parent")
        let renamed = root.appendingPathComponent("renamed")
        try files.moveItem(at: parent, to: renamed)
        try files.createSymbolicLink(at: parent, withDestinationURL: renamed)
        XCTAssertEqual(refused(first), [.blocked(.link)])

        let swapped = try maven("swap", in: root)
        let second = try confirmed([swapped])
        try files.moveItem(at: swapped, to: root.appendingPathComponent("old-swap"))
        _ = try maven("swap", in: root)
        XCTAssertEqual(refused(second), [.blocked(.changed)])

        let missing = try maven("missing", in: root)
        let third = try confirmed([missing])
        try files.moveItem(at: missing.appendingPathComponent("target"), to: root.appendingPathComponent("moved"))
        XCTAssertEqual(refused(third), [.blocked(.missing)])
    }

    func testHardlinkAddedAfterPreviewBlocksExecutor() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let request = try confirmed([app])
        let original = app.appendingPathComponent("target/classes/A.class")
        let linked = root.appendingPathComponent("linked.class")
        try files.linkItem(at: original, to: linked)

        XCTAssertEqual(refused(request), [.blocked(.link)])
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: linked))
    }

    func testConfirmedReviewIsConsumedAcrossCopiesAndHonorsCancellation() async throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let preview = try OldProjectsScanner.scan(roots: [app]).review
        let candidate = try XCTUnwrap(preview.items.first)
        var selection = ReviewSelection(preview: preview)
        selection.confirm(app, enabled: true)
        selection.select(candidate.id, enabled: true)
        XCTAssertFalse(selection.ready)
        selection.confirm(app, enabled: true)
        XCTAssertTrue(selection.ready)
        let submitted = selection
        let operation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return ReviewDryRun.run(submitted).map(\.outcome)
        }
        let outcomes = await operation.value
        XCTAssertEqual(outcomes, [.blocked(.cancelled)])
        XCTAssertEqual(ReviewDryRun.run(selection).map(\.outcome), [.blocked(.locked)])
        XCTAssertTrue(files.fileExists(atPath: candidate.url.path))
    }

    func testMutationWithinTreeAndPermissionLossAfterPreview() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let first = try confirmed([app])
        let file = app.appendingPathComponent("target/classes/A.class")
        try files.moveItem(at: file, to: root.appendingPathComponent("saved.class"))
        try write("target/classes/A.class", in: app)
        XCTAssertEqual(refused(first), [.blocked(.changed)])

        let second = try confirmed([app])
        try write("target/classes/.env", in: app)
        XCTAssertEqual(refused(second), [.blocked(.protectedContent)])

        let denied = try maven("denied", in: root)
        let third = try confirmed([denied])
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: denied.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: denied.path) }
        XCTAssertEqual(refused(third), [.blocked(.permission)])
    }

    func testNonmatchingRuleMissingManifestAndPartialScanFailClosed() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        try write("build/classes/java/main/demo/Example.class", in: app)
        try write("package.json", in: app)
        try write("build/asset-manifest.json", in: app)
        let preview = try OldProjectsScanner.scan(roots: [app]).review
        XCTAssertEqual(preview.items.first { $0.url.lastPathComponent == "build" }?.block, .unsupported)
        let partial = try OldProjectsScanner.scan(roots: [app, root.appendingPathComponent("missing")]).review
        var request = ReviewSelection(preview: partial)
        for item in partial.items { request.select(item.id, enabled: true) }
        XCTAssertTrue(request.selected.isEmpty)
        let selection = try confirmed([app])
        try files.moveItem(at: app.appendingPathComponent("pom.xml"), to: root.appendingPathComponent("pom.xml"))
        XCTAssertEqual(refused(selection), [.blocked(.missing)])
    }

    func testWrongVolumeAndCacheWithoutCompiledModulesFailClosed() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        try write("Package.swift", in: app)
        try write(cache + "/modules.timestamp", in: app)
        let preview = try OldProjectsScanner.scan(roots: [app]).review
        XCTAssertEqual(preview.items.first { $0.url.lastPathComponent == "ModuleCache" }?.block, .incomplete)
        let target = try XCTUnwrap(preview.items.first { $0.url.lastPathComponent == "target" })
        let snapshot = try XCTUnwrap(target.snapshot)
        var budget = 100
        do {
            _ = try ReviewSnapshot.capture(project: app, target: target.url, rule: snapshot.rule,
                                           expectedDevice: snapshot.project.device ^ 1, budget: &budget)
            XCTFail("Unexpected volume accepted")
        } catch {
            XCTAssertEqual(error as? ReviewBlock, .volume)
        }
    }

    func testCancellationAfterFirstItemAndPerGroupConfirmation() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let other = try maven("other", in: root)
        var request = try confirmed([app, other])
        request.confirm(other, enabled: false)
        XCTAssertFalse(request.ready)
        XCTAssertEqual(refused(request), [.blocked(.locked), .blocked(.locked)])
        request.confirm(other, enabled: true)
        let finished = expectation(description: "Stop before second fixture")
        Task { [request] in
            let results = self.process(request, operation: .trash { url in
                try self.fakeTrash(url, expectedProject: app, destination: app.appendingPathComponent("fixture-trash"))
                withUnsafeCurrentTask { $0?.cancel() }
            })
            XCTAssertEqual(results, [.moved, .blocked(.cancelled)])
            XCTAssertTrue(self.files.fileExists(atPath: other.appendingPathComponent("target/classes/A.class").path))
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
    }

    func testFakeTrashPartialFailureAuditAndNoFallback() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let other = try maven("other", in: root)
        let quarantine = root.appendingPathComponent("fixture-trash", isDirectory: true)
        try files.createDirectory(at: quarantine, withIntermediateDirectories: false)
        let request = try confirmed([app, other])
        var recorded: [ReviewResult] = []
        let results = ReviewBatch.process(request, operation: .trash { url in
            if url.deletingLastPathComponent().path == app.path { throw CocoaError(.fileWriteNoPermission) }
            try self.fakeTrash(url, expectedProject: other, destination: quarantine.appendingPathComponent("target"))
        }, audit: { scan, result in
            XCTAssertEqual(scan, request.preview.id)
            recorded.append(result)
        })
        XCTAssertEqual(results.map(\.outcome), [.blocked(.trashFailed), .moved])
        XCTAssertEqual(recorded.map(\.id), results.map(\.id))
        XCTAssertEqual(recorded.map { $0.outcome.code }, ["trashFailed", "trashed"])
        XCTAssertTrue(files.fileExists(atPath: app.appendingPathComponent("target/classes/A.class").path))
        XCTAssertTrue(files.fileExists(atPath: quarantine.appendingPathComponent("target/classes/A.class").path))
        XCTAssertTrue(files.fileExists(atPath: other.appendingPathComponent("pom.xml").path))
        XCTAssertEqual(refused(request), [.blocked(.locked), .blocked(.locked)])
    }

    func testRechecksNextItemAfterEarlierAction() throws {
        let root = try fixture()
        let app = try maven("app", in: root)
        let other = try maven("other", in: root)
        let request = try confirmed([app, other])
        var calls = 0
        let results = process(request, operation: .trash { url in
            calls += 1
            try self.fakeTrash(url, expectedProject: app, destination: app.appendingPathComponent("fixture-trash"))
            let next = other.appendingPathComponent("target")
            let moved = other.appendingPathComponent("renamed")
            try self.files.moveItem(at: next, to: moved)
            try self.files.createSymbolicLink(at: next, withDestinationURL: moved)
        })
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(results, [.moved, .blocked(.link)])
    }

    private func fixture() throws -> URL {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        return fixture.root
    }

    private func fakeTrash(_ reported: URL, expectedProject: URL, destination: URL) throws {
        let target = expectedProject.appendingPathComponent("target", isDirectory: true)
        let parent = destination.deletingLastPathComponent()
        guard reported == target, target.resolvingSymlinksInPath().path == target.path,
              parent.resolvingSymlinksInPath().path == parent.path
        else { throw WorkspaceFixture.SafetyError.unexpectedSource }
        try files.moveItem(at: target, to: destination)
    }

    private func maven(_ path: String, in root: URL) throws -> URL {
        let app = root.appendingPathComponent(path, isDirectory: true)
        try write("pom.xml", in: app)
        try write("target/classes/A.class", in: app)
        return app
    }

    private func write(_ name: String, in root: URL) throws {
        let file = root.appendingPathComponent(name)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: file, options: .withoutOverwriting)
    }

    private func assertUnsafe(project: URL, target: URL) {
        do {
            _ = try SafetyPolicy.relativePath(project: project, target: target)
            XCTFail("Expected unsafe path")
        } catch {
            XCTAssertEqual(error as? ReviewBlock, .unsafePath)
        }
    }

    private func confirmed(_ roots: [URL]) throws -> ReviewSelection {
        let preview = try OldProjectsScanner.scan(roots: roots).review
        var selection = ReviewSelection(preview: preview, purpose: .trash)
        for item in preview.items { selection.select(item.id, enabled: true) }
        for project in roots { selection.confirm(project, enabled: true) }
        XCTAssertTrue(selection.ready)
        return selection
    }

    private func refused(_ selection: ReviewSelection) -> [ReviewResult.Outcome] {
        process(selection, operation: .trash { _ in XCTFail("Unexpected Trash call") })
    }

    private func process(_ selection: ReviewSelection, operation: ReviewBatch.Operation = .check) -> [ReviewResult.Outcome] {
        ReviewBatch.process(selection, operation: operation, audit: { _, _ in }).map(\.outcome)
    }
}
