import Darwin
import Foundation
import FixtureSupport
import XCTest
@testable import PackageInventory

final class PackageInventoryTests: XCTestCase {
    func testDiscoversFilesystemSourcesAndVersionFormats() throws {
        let fixture = try makeFixture()
        try write("s/usr/local/Cellar/wget/1.24/INSTALL_RECEIPT.json", #"{"installed_on_request":true}"#, in: fixture)
        try write("s/opt/homebrew/Cellar/libtool/2.4/INSTALL_RECEIPT.json", #"{"installed_as_dependency":true}"#, in: fixture)
        try write("s/opt/homebrew/Caskroom/editor/.metadata/INSTALL_RECEIPT.json", #"{"installed_on_request":false}"#, in: fixture)
        try write("s/opt/homebrew/Caskroom/editor/.metadata/1.3/stamp/Casks/editor.json", "{}", in: fixture)
        try write("s/opt/homebrew/Cellar/orphan/1.0/bin/orphan", "", in: fixture)
        try write("h/.nvm/versions/node/v20.0.1/bin/node", "", in: fixture)
        try write("h/.nvm/versions/node/v20.0.1/lib/node_modules/@scope/cli/package.json",
                  #"{"name":"@scope/cli","version":"2.0.0","dependencies":{"dep":"^1"}}"#, in: fixture)
        try write("s/usr/local/bin/node", "", in: fixture)
        try write("s/usr/local/include/node/node_version.h",
                  "#define NODE_MAJOR_VERSION 18\n#define NODE_MINOR_VERSION 19\n#define NODE_PATCH_VERSION 1\n", in: fixture)
        try write("s/Library/Java/JavaVirtualMachines/jdk.jdk/Contents/Home/bin/javac", "", in: fixture)
        try write("s/Library/Java/JavaVirtualMachines/jdk.jdk/Contents/Home/release",
                  "JAVA_VERSION=\"21.0.3\"\nIMPLEMENTOR=\"Example\"\n", in: fixture)
        try write("s/Library/Frameworks/Python.framework/Versions/3.12/bin/python3", "", in: fixture)
        try write("s/Library/Frameworks/Python.framework/Versions/3.12/include/python3.12/patchlevel.h",
                  "#define PY_MAJOR_VERSION 3\n#define PY_MINOR_VERSION 12\n#define PY_MICRO_VERSION 8\n", in: fixture)
        try write("project/.venv/pyvenv.cfg", "home = /python/bin\nversion = 3.12.8\n", in: fixture)
        try write("project/venv/pyvenv.cfg", "version = 0.0.1\n", in: fixture)
        try write("h/.virtualenvs/tools/pyvenv.cfg", "home = /python/bin\n", in: fixture)
        try write("h/.m2/wrapper/dists/apache-maven-3.9-bin/hash/apache-maven-3.9/bin/mvn", "", in: fixture)
        try write("h/.m2/wrapper/dists/apache-maven-3.9-bin/hash/apache-maven-3.9/lib/maven-core-3.9.9.jar", "", in: fixture)
        try write("h/.gradle/wrapper/dists/gradle-8.7-bin/hash/gradle-8.7/bin/gradle", "", in: fixture)
        try write("h/.gradle/wrapper/dists/gradle-8.7-bin/hash/gradle-8.7/lib/gradle-core-8.7.jar", "", in: fixture)
        try write("h/.gradle/wrapper/dists/gradle-9.1-bin/hash/gradle-9.1-bin.zip.part", "", in: fixture)

        let reports = try scan(fixture, venvRoots: [fixture.appendingPathComponent("project")])

        XCTAssertEqual(reports.count, InventorySource.allCases.count)
        XCTAssertEqual(reports[.brewIntel]?.items.first?.dependency, .requested)
        XCTAssertEqual(reports[.brewARM]?.items.map(\.name), ["editor", "libtool"])
        XCTAssertEqual(reports[.brewARM]?.items.map(\.dependency), [.installedAsDependency, .installedAsDependency])
        XCTAssertEqual(reports[.npm]?.items.first?.name, "@scope/cli")
        XCTAssertEqual(reports[.npm]?.items.first?.version, "2.0.0")
        XCTAssertEqual(reports[.npm]?.items.first?.dependency, .declared(1))
        XCTAssertTrue((reports[.npm]?.items.first?.size ?? 0) > 0)
        XCTAssertEqual(reports[.node]?.items.compactMap(\.version), ["18.19.1", "v20.0.1"])
        XCTAssertEqual(reports[.jdk]?.items.first?.name, "Example JDK")
        XCTAssertEqual(reports[.jdk]?.items.first?.version, "21.0.3")
        XCTAssertEqual(reports[.python]?.items.map(\.version), ["3.12.8", "3.12.8", nil])
        XCTAssertEqual(reports[.maven]?.items.first?.version, "3.9.9")
        XCTAssertEqual(reports[.gradle]?.items.map(\.version), ["8.7"])
        XCTAssertEqual(reports.values.flatMap(\.issues), [])
    }

    func testMalformedMissingAndLinkedMetadataStayUnknown() throws {
        let fixture = try makeFixture()
        let npm = "s/usr/local/lib/node_modules/"
        try write(npm + "partial/package.json", #"{"name":"partial"}"#, in: fixture)
        try write(npm + "broken/package.json", "{", in: fixture)
        try write("private-data/package.json", #"{"name":"private-data","version":"9.9.9"}"#, in: fixture)
        let link = fixture.appendingPathComponent(npm + "linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixture.appendingPathComponent("private-data"))
        try write("s/opt/homebrew/Cellar/sample/1/INSTALL_RECEIPT.json", "{}", in: fixture)
        try write("s/usr/bin/python3", "", in: fixture)
        let before = try contentSnapshot(fixture)

        let reports = try scan(fixture)

        XCTAssertEqual(reports[.npm]?.items.map(\.name), ["broken", "linked", "partial"])
        XCTAssertEqual(reports[.npm]?.items.map(\.version), [nil, nil, nil])
        XCTAssertEqual(reports[.npm]?.items.map(\.dependency), [nil, .linked, nil])
        XCTAssertEqual(reports[.npm]?.issues, [.incomplete])
        XCTAssertNil(reports[.brewARM]?.items.first?.dependency)
        XCTAssertEqual(reports[.python]?.items.count, 0)
        XCTAssertEqual(try contentSnapshot(fixture), before)
    }

    func testNVMRejectsLinkedVersionsAndBinary() throws {
        let fixture = try makeFixture()
        try write("other/node/v99/bin/node", "", in: fixture)
        try write("other/node/v99/lib/node_modules/leak/package.json", #"{"name":"leak"}"#, in: fixture)
        try write("h/.nvm/marker", "", in: fixture)
        try write("custom/versions/node/v18/bin/marker", "", in: fixture)
        try write("custom/versions/node/v20/bin/node", "", in: fixture)
        try write("custom/versions/node/v20/lib/node_modules/ok/package.json", #"{"name":"ok"}"#, in: fixture)
        for (link, target) in [("h/.nvm/versions", "other"),
                               ("custom/versions/node/v18/bin/node", "other/node/v99/bin/node")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let before = try contentSnapshot(fixture)
        let reports = try scan(fixture, environment: ["NVM_DIR": fixture.appendingPathComponent("custom").path])
        XCTAssertEqual(reports[.node]?.items.map(\.version), ["v20"])
        XCTAssertEqual(reports[.npm]?.items.map(\.name), ["ok"])
        XCTAssertEqual(reports[.node]?.issues, [.incomplete])
        XCTAssertEqual(reports[.npm]?.issues, [.incomplete])
        XCTAssertEqual(try contentSnapshot(fixture), before)
    }

    func testNPMRejectsLinkedLibraryScopeAndManifest() throws {
        let fixture = try makeFixture()
        let prefix = "h/.nvm/versions/node/v22/"
        let modules = "s/usr/local/lib/node_modules/"
        try write(prefix + "bin/node", "", in: fixture)
        try write(modules + "cli/marker", "", in: fixture)
        try write("other/node_modules/leak/package.json", #"{"name":"leak"}"#, in: fixture)
        for (link, target) in [(prefix + "lib", "other"), (modules + "@group", "other/node_modules"),
                               (modules + "cli/package.json", "other/node_modules/leak/package.json")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let reports = try scan(fixture)
        XCTAssertEqual(reports[.node]?.items.map(\.version), ["v22"])
        XCTAssertEqual(reports[.node]?.issues, [])
        XCTAssertEqual(reports[.npm]?.items.count, 0)
        XCTAssertEqual(reports[.npm]?.issues, [.incomplete])
    }

    func testNodeReadsBrewKegWithoutFollowingPrefixLink() throws {
        let fixture = try makeFixture()
        let keg = "s/usr/local/Cellar/node@20/20.1.0/"
        try write(keg + "INSTALL_RECEIPT.json", "{}", in: fixture)
        try write(keg + "bin/node", "", in: fixture)
        try write(keg + "include/node/node_version.h",
                  "#define NODE_MAJOR_VERSION 20\n#define NODE_MINOR_VERSION 1\n#define NODE_PATCH_VERSION 0", in: fixture)
        try write("s/usr/local/bin/marker", "", in: fixture)
        try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent("s/usr/local/bin/node"),
                                                   withDestinationURL: fixture.appendingPathComponent(keg + "bin/node"))
        let report = try XCTUnwrap(scan(fixture)[.node])
        XCTAssertEqual(report.items.map(\.version), ["20.1.0"])
        XCTAssertEqual(report.items.first?.origin, fixture.appendingPathComponent(keg + "bin/node").path)
    }

    func testNodeRejectsLinkedGlobalBinaryAndHeader() throws {
        let fixture = try makeFixture()
        try write("other/bin/node", "", in: fixture)
        try write("other/include/node/node_version.h",
                  "#define NODE_MAJOR_VERSION 99\n#define NODE_MINOR_VERSION 1\n#define NODE_PATCH_VERSION 0", in: fixture)
        try write("s/usr/local/bin/marker", "", in: fixture)
        try write("s/opt/homebrew/bin/node", "", in: fixture)
        for (link, target) in [("s/usr/local/bin/node", "other/bin/node"), ("s/opt/homebrew/include", "other/include")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let report = try XCTUnwrap(scan(fixture)[.node])
        XCTAssertEqual(report.items.count, 1)
        XCTAssertNil(report.items.first?.version)
        XCTAssertEqual(report.issues, [.incomplete])
    }

    func testJDKRejectsLinkedBundleCompilerAndRelease() throws {
        let fixture = try makeFixture()
        let base = "s/Library/Java/JavaVirtualMachines/"
        let external = "other.jdk/Contents/Home/"
        try write(external + "bin/javac", "", in: fixture)
        try write(external + "release", "JAVA_VERSION=99", in: fixture)
        try write(base + "valid.jdk/Contents/Home/bin/javac", "", in: fixture)
        try write(base + "valid.jdk/Contents/Home/release", "JAVA_VERSION=21", in: fixture)
        try write(base + "metadata.jdk/Contents/Home/bin/javac", "", in: fixture)
        try write(base + "compiler.jdk/Contents/Home/bin/marker", "", in: fixture)
        for (name, target) in [("alias.jdk", "other.jdk"),
                               ("compiler.jdk/Contents/Home/bin/javac", external + "bin/javac"),
                               ("metadata.jdk/Contents/Home/release", external + "release")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(base + name),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let before = try contentSnapshot(fixture)
        let report = try XCTUnwrap(scan(fixture)[.jdk])
        XCTAssertEqual(report.items.count, 2)
        XCTAssertEqual(report.items.compactMap(\.version), ["21"])
        XCTAssertEqual(report.issues, [.incomplete])
        XCTAssertEqual(try contentSnapshot(fixture), before)
    }

    func testJDKRejectsLinkedJavaHomeAndBrewLibexec() throws {
        let fixture = try makeFixture()
        let keg = "s/usr/local/Cellar/openjdk/21/"
        let root = "outside/openjdk.jdk/Contents/Home"
        try write(keg + "INSTALL_RECEIPT.json", "{}", in: fixture)
        try write(root + "/bin/javac", "", in: fixture)
        try write(root + "/release", "JAVA_VERSION=99", in: fixture)
        try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(keg + "libexec"),
                                                   withDestinationURL: fixture.appendingPathComponent("outside"))
        let alias = fixture.appendingPathComponent("configured")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.appendingPathComponent(root))
        let report = try XCTUnwrap(scan(fixture, environment: ["JAVA_HOME": alias.path])[.jdk])
        XCTAssertTrue(report.items.isEmpty)
        XCTAssertEqual(report.issues, [.incomplete])
        let valid = try XCTUnwrap(scan(fixture, environment: ["JAVA_HOME": fixture.appendingPathComponent(root).path])[.jdk])
        XCTAssertEqual(valid.items.map(\.version), ["99"])
    }

    func testPythonReadsVersionedPyenvAndBrewWithoutResolvingAliases() throws {
        let fixture = try makeFixture()
        let pyenv = "custom/versions/3.11.9/"
        let keg = "s/usr/local/Cellar/python@3.12/3.12.8/"
        let framework = keg + "Frameworks/Python.framework/Versions/3.12/"
        try write(pyenv + "bin/python3.11", "", in: fixture)
        try write(pyenv + "include/python3.10/patchlevel.h",
                  "#define PY_MAJOR_VERSION 3\n#define PY_MINOR_VERSION 10\n#define PY_MICRO_VERSION 1", in: fixture)
        try write(keg + "INSTALL_RECEIPT.json", "{}", in: fixture)
        try write(framework + "bin/python3.12", "", in: fixture)
        try write(framework + "include/python3.12/patchlevel.h",
                  "#define PY_MAJOR_VERSION 3\n#define PY_MINOR_VERSION 12\n#define PY_MICRO_VERSION 8", in: fixture)
        try write("other/python3", "", in: fixture)
        try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(pyenv + "bin/python3"),
                                                   withDestinationURL: fixture.appendingPathComponent("other/python3"))
        let environment = ["PYENV_ROOT": fixture.appendingPathComponent("custom").path]
        let report = try XCTUnwrap(scan(fixture, environment: environment)[.python])
        XCTAssertEqual(report.items.compactMap(\.version).sorted(), ["3.11.9", "3.12.8"])
        XCTAssertEqual(report.issues, [])
    }

    func testPythonRejectsLinkedVersionsBinaryAndInclude() throws {
        let fixture = try makeFixture()
        try write("other/versions/3.99/bin/python3", "", in: fixture)
        try write("other/include/python3.99/patchlevel.h",
                  "#define PY_MAJOR_VERSION 3\n#define PY_MINOR_VERSION 99\n#define PY_MICRO_VERSION 0", in: fixture)
        try write("h/.pyenv/marker", "", in: fixture)
        try write("s/usr/local/bin/marker", "", in: fixture)
        try write("s/opt/homebrew/bin/python3", "", in: fixture)
        for (link, target) in [("h/.pyenv/versions", "other/versions"),
                               ("s/usr/local/bin/python3", "other/versions/3.99/bin/python3"),
                               ("s/opt/homebrew/include", "other/include")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let before = try contentSnapshot(fixture)
        let report = try XCTUnwrap(scan(fixture)[.python])
        XCTAssertEqual(report.items.count, 1)
        XCTAssertNil(report.items.first?.version)
        XCTAssertEqual(report.issues, [.incomplete])
        XCTAssertEqual(try contentSnapshot(fixture), before)
    }

    func testVenvRejectsManagedAliasAndHardlinkedConfig() throws {
        let fixture = try makeFixture()
        try write("other/tools/pyvenv.cfg", "home = mock\nversion = 3.99", in: fixture)
        try write("h/marker", "", in: fixture)
        try write("project/.venv/marker", "", in: fixture)
        try write("active/pyvenv.cfg", "home = mock\nversion = 3.11", in: fixture)
        try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent("h/.virtualenvs"),
                                                   withDestinationURL: fixture.appendingPathComponent("other"))
        try FileManager.default.linkItem(at: fixture.appendingPathComponent("other/tools/pyvenv.cfg"),
                                         to: fixture.appendingPathComponent("project/.venv/pyvenv.cfg"))
        let environment = ["VIRTUAL_ENV": fixture.appendingPathComponent("active").path]
        let reports = try scan(fixture, environment: environment, venvRoots: [fixture.appendingPathComponent("project")])
        XCTAssertEqual(reports[.python]?.items.map(\.version), ["3.11"])
        XCTAssertEqual(reports[.python]?.issues, [.incomplete])
    }

    func testVenvRejectsLinkedParentsAndTraversal() throws {
        let root = try makeFixture()
        let project = root.appendingPathComponent("project", isDirectory: true)
        let outside = root.appendingPathComponent("other", isDirectory: true)
        try write("other/pyvenv.cfg", "home = mock\nversion = 3.12.0", in: root)
        try write("project/venv/pyvenv.cfg", "home = mock\nversion = 3.11.0", in: root)
        try FileManager.default.createSymbolicLink(at: project.appendingPathComponent(".venv", isDirectory: true),
                                                   withDestinationURL: outside)
        let linked = try scan(root, venvRoots: [project])
        XCTAssertEqual(linked[.python]?.items.map(\.version), ["3.11.0"])
        XCTAssertEqual(linked[.python]?.issues, [.incomplete])
        let traversal = try XCTUnwrap(URL(string: project.absoluteString + "../other/"))
        let rejected = try scan(root, venvRoots: [traversal])
        XCTAssertEqual(rejected[.python]?.items.count, 0)
        XCTAssertEqual(rejected[.python]?.issues, [.incomplete])
    }

    func testBuildToolsRejectLinkedWrapperAndHash() throws {
        let fixture = try makeFixture()
        try write("outside/dists/apache-maven-9-bin/hash/apache-maven-9/bin/mvn", "", in: fixture)
        try write("outside/hash/gradle-9/bin/gradle", "", in: fixture)
        try write("h/.m2/marker", "", in: fixture)
        let dists = "custom/wrapper/dists/gradle-8-bin/"
        try write(dists + "ok/gradle-8/bin/gradle", "", in: fixture)
        try write(dists + "ok/gradle-8/lib/gradle-core-8.7.jar", "", in: fixture)
        for (link, target) in [("h/.m2/wrapper", "outside"), (dists + "alias", "outside/hash")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let before = try contentSnapshot(fixture)
        let reports = try scan(fixture, environment: ["GRADLE_USER_HOME": fixture.appendingPathComponent("custom").path])
        XCTAssertEqual(reports[.maven]?.items.count, 0)
        XCTAssertEqual(reports[.maven]?.issues, [.incomplete])
        XCTAssertEqual(reports[.gradle]?.items.map(\.version), ["8.7"])
        XCTAssertEqual(reports[.gradle]?.issues, [.incomplete])
        XCTAssertEqual(try contentSnapshot(fixture), before)
    }

    func testBuildToolsRejectLinkedHomeLibraryAndJar() throws {
        let fixture = try makeFixture()
        try write("outside/bin/mvn", "", in: fixture)
        try write("outside/lib/maven-core-99.jar", "", in: fixture)
        try write("outside/lib/gradle-core-99.jar", "", in: fixture)
        try write("maven/bin/mvn", "", in: fixture)
        try write("gradle/bin/gradle", "", in: fixture)
        try write("gradle/lib/marker", "", in: fixture)
        for (link, target) in [("alias", "outside"), ("maven/lib", "outside/lib"),
                               ("gradle/lib/gradle-core-99.jar", "outside/lib/gradle-core-99.jar")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let reports = try scan(fixture, environment: ["MAVEN_HOME": fixture.appendingPathComponent("alias").path,
                                                      "M2_HOME": fixture.appendingPathComponent("maven").path,
                                                      "GRADLE_HOME": fixture.appendingPathComponent("gradle").path])
        for source in [InventorySource.maven, .gradle] {
            XCTAssertEqual(reports[source]?.items.count, 1)
            XCTAssertNil(reports[source]?.items.first?.version)
            XCTAssertEqual(reports[source]?.issues, [.incomplete])
        }
    }

    func testBuildToolsUseBrewKegAndRejectLinkedLauncher() throws {
        let fixture = try makeFixture()
        let prefix = "s/usr/local/"
        let keg = prefix + "Cellar/maven/3.9/"
        try write(keg + "INSTALL_RECEIPT.json", "{}", in: fixture)
        try write(keg + "libexec/bin/mvn", "", in: fixture)
        try write(keg + "libexec/lib/maven-core-3.9.9.jar", "", in: fixture)
        try write(prefix + "bin/marker", "", in: fixture)
        try write("outside/bin/gradle", "", in: fixture)
        for (link, target) in [("mvn", keg + "libexec/bin/mvn"), ("gradle", "outside/bin/gradle")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(prefix + "bin/" + link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let reports = try scan(fixture)
        XCTAssertEqual(reports[.maven]?.items.map(\.version), ["3.9.9"])
        XCTAssertEqual(reports[.maven]?.items.first?.origin, fixture.appendingPathComponent(keg + "libexec/bin/mvn").path)
        XCTAssertEqual(reports[.gradle]?.items.count, 0)
        XCTAssertEqual(reports[.gradle]?.issues, [.incomplete])
    }

    func testBuildToolsAmbiguousCoreJarsKeepVersionUnknown() throws {
        let fixture = try makeFixture()
        let root = "custom/wrapper/dists/apache-maven-3-bin/hash/apache-maven-3/"
        try write(root + "bin/mvn", "", in: fixture)
        try write(root + "lib/maven-core-3.8.jar", "", in: fixture)
        try write(root + "lib/maven-core-3.9.jar", "", in: fixture)
        let environment = ["MAVEN_USER_HOME": fixture.appendingPathComponent("custom").path,
                           "MAVEN_HOME": fixture.appendingPathComponent(root).path]
        let report = try XCTUnwrap(scan(fixture, environment: environment)[.maven])
        XCTAssertEqual(report.items.count, 1)
        XCTAssertNil(report.items.first?.version)
        XCTAssertEqual(report.issues, [.incomplete])
    }

    func testHomebrewRejectsLinkedCellarAndCaskMetadata() throws {
        let root = try makeFixture()
        let manager = FileManager.default
        let cellar = root.appendingPathComponent("outside/Cellar", isDirectory: true)
        let metadata = root.appendingPathComponent("outside/Cask/.metadata", isDirectory: true)
        try write("outside/Cellar/external/2.0/INSTALL_RECEIPT.json", "{}", in: root)
        try write("outside/Cask/.metadata/2.0/stamp/Casks/external.json", "{}", in: root)
        try write("s/usr/local/Homebrew/Cellar/local/1.0/INSTALL_RECEIPT.json", "{}", in: root)
        try write("s/opt/homebrew/Caskroom/external/placeholder", "", in: root)
        try manager.createSymbolicLink(at: root.appendingPathComponent("s/usr/local/Cellar"),
                                       withDestinationURL: cellar)
        try manager.createSymbolicLink(at: root.appendingPathComponent("s/opt/homebrew/Caskroom/external/.metadata"),
                                       withDestinationURL: metadata)

        let reports = try scan(root)
        XCTAssertEqual(reports[.brewIntel]?.items.map(\.name), ["local"])
        XCTAssertEqual(reports[.brewARM]?.items.count, 0)
        XCTAssertEqual(reports[.brewIntel]?.issues, [.incomplete])
        XCTAssertEqual(reports[.brewARM]?.issues, [.incomplete])
    }

    func testHomebrewReportsDeniedReceiptWithoutUsingIt() throws {
        let root = try makeFixture()
        let relative = "s/opt/homebrew/Cellar/denied/1.0/INSTALL_RECEIPT.json"
        try write(relative, "{}", in: root)
        let receipt = root.appendingPathComponent(relative)
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: receipt.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: receipt.path) }
        guard !manager.isReadableFile(atPath: receipt.path) else {
            throw XCTSkip("Runner can read files with mode 000")
        }

        let reports = try scan(root)
        XCTAssertEqual(reports[.brewARM]?.items.count, 0)
        XCTAssertEqual(reports[.brewARM]?.issues, [.permission])
    }

    func testScopedReceiptReadRejectsParentReplacedAfterListing() throws {
        let root = try makeFixture()
        try write("prefix/Cellar/sample/1/INSTALL_RECEIPT.json", "{}", in: root)
        try write("outside/1/INSTALL_RECEIPT.json", #"{"installed_on_request":true}"#, in: root)
        let prefix = root.appendingPathComponent("prefix", isDirectory: true)
        let cellar = prefix.appendingPathComponent("Cellar", isDirectory: true)
        let formula = cellar.appendingPathComponent("sample", isDirectory: true)
        let receipt = formula.appendingPathComponent("1/INSTALL_RECEIPT.json")
        let inventory = InventoryFiles(scope: prefix)
        XCTAssertEqual(try inventory.children(cellar).map(\.lastPathComponent), ["sample"])
        XCTAssertTrue(inventory.isFile(receipt))
        let manager = FileManager.default
        try manager.moveItem(at: formula, to: cellar.appendingPathComponent("original"))
        try manager.createSymbolicLink(at: formula, withDestinationURL: root.appendingPathComponent("outside"))

        XCTAssertNil(inventory.read(receipt))
        XCTAssertEqual(inventory.issues, [.incomplete])
    }

    func testDockerRejectsLinkedBundleCLIAndSocketParent() throws {
        let fixture = try makeFixture()
        let data = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.docker.docker"],
                                                      format: .xml, options: 0)
        try write("outside/Contents/Info.plist", String(decoding: data, as: UTF8.self), in: fixture)
        try write("outside/docker", "", in: fixture)
        try write("outside/docker.sock", "", in: fixture)
        try write("s/Applications/marker", "", in: fixture)
        try write("s/usr/local/bin/marker", "", in: fixture)
        try write("h/.docker/marker", "", in: fixture)
        for (link, target) in [("s/Applications/Docker.app", "outside"),
                               ("s/usr/local/bin/docker", "outside/docker"), ("h/.docker/run", "outside")] {
            try FileManager.default.createSymbolicLink(at: fixture.appendingPathComponent(link),
                                                       withDestinationURL: fixture.appendingPathComponent(target))
        }
        let before = try contentSnapshot(fixture)
        var calls = 0
        let reports = try scan(fixture, desktopRunning: true) { _, _ in
            calls += 1
            return Data("{}".utf8)
        }
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(reports[.docker]?.items.count, 0)
        XCTAssertEqual(reports[.docker]?.issues, [.incomplete, .dockerUnavailable])
        XCTAssertEqual(try contentSnapshot(fixture), before)
    }

    func testDockerRejectsReplacedSocketDuringVersionQuery() throws {
        let fixture = try makeFixture()
        let path = "h/.docker/run/docker.sock"
        try write(path, "first", in: fixture)
        var endpoints: [String] = []
        let reports = try scan(fixture, desktopRunning: true) { endpoint, socket in
            endpoints.append(endpoint.rawValue)
            if endpoint == .version {
                try FileManager.default.moveItem(at: socket, to: fixture.appendingPathComponent("original"))
                try self.write(path, "replacement", in: fixture)
                return Data(#"{"Version":"untrusted"}"#.utf8)
            }
            return Data(#"{"Volumes":[]}"#.utf8)
        }
        XCTAssertEqual(endpoints, ["/version"])
        XCTAssertEqual(reports[.docker]?.items.count, 0)
        XCTAssertEqual(reports[.docker]?.issues, [.incomplete, .dockerUnavailable])
    }

    func testDockerBundledCLIAndReplacedSocketDuringVolumeQuery() throws {
        let fixture = try makeFixture()
        let contents = "h/Applications/Docker.app/Contents/"
        let data = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.docker.docker"],
                                                      format: .xml, options: 0)
        try write(contents + "Info.plist", String(decoding: data, as: UTF8.self), in: fixture)
        try write(contents + "Resources/bin/docker", "", in: fixture)
        try write("h/.docker/run/docker.sock", "first", in: fixture)
        let reports = try scan(fixture, desktopRunning: true) { endpoint, socket in
            if endpoint == .version { return Data(#"{"Version":"27.3.1"}"#.utf8) }
            let moved = fixture.appendingPathComponent("original")
            try FileManager.default.moveItem(at: socket, to: moved)
            try FileManager.default.createSymbolicLink(at: socket, withDestinationURL: moved)
            return Data(#"{"Volumes":[{"Name":"untrusted"}]}"#.utf8)
        }
        XCTAssertEqual(reports[.docker]?.items.map(\.name), ["Docker CLI", "Docker Desktop", "Docker Engine"])
        XCTAssertEqual(reports[.docker]?.issues, [.incomplete, .dockerUnavailable])
    }

    func testDockerUsesLocalSocketOnlyWhenDesktopIsRunning() throws {
        let fixture = try makeFixture()
        let info = ["CFBundleIdentifier": "com.docker.docker", "CFBundleShortVersionString": "4.35.0"]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try write("s/Applications/Docker.app/Contents/Info.plist", String(decoding: plist, as: UTF8.self), in: fixture)
        let socketURL = fixture.appendingPathComponent("h/.docker/run/docker.sock")
        try write("h/.docker/run/docker.sock", "regular file", in: fixture)
        XCTAssertNil(LocalDockerQuery.identity(socket: socketURL, files: InventoryFiles(scope: fixture)))
        var endpoints: [String] = []
        let query: (DockerEndpoint, URL) throws -> Data = { endpoint, socket in
            XCTAssertEqual(socket.path, socketURL.path)
            endpoints.append(endpoint.rawValue)
            switch endpoint {
            case .version: return Data(#"{"Version":"27.3.1"}"#.utf8)
            case .volumes:
                return Data(#"{"Volumes":[{"Name":"known","Driver":"local","UsageData":{"Size":128,"RefCount":0}},{"Name":"unknown","UsageData":{"Size":-1,"RefCount":-1}},{"Name":"unreported"}],"Warnings":["driver not reachable"]}"#.utf8)
            }
        }

        let stopped = try scan(fixture, dockerQuery: query)
        XCTAssertEqual(stopped[.docker]?.items.map(\.version), ["4.35.0"])
        XCTAssertEqual(stopped[.docker]?.issues, [.dockerUnavailable])
        XCTAssertTrue(endpoints.isEmpty)
        let running = try scan(fixture, desktopRunning: true, dockerQuery: query)
        XCTAssertEqual(endpoints, ["/version", "/volumes"])
        XCTAssertEqual(running[.docker]?.items.map(\.name), ["Docker Desktop", "Docker Engine", "known", "unknown", "unreported"])
        XCTAssertEqual(running[.docker]?.items.map(\.size), [nil, nil, 128, nil, nil])
        XCTAssertEqual(running[.docker]?.items.map(\.dependency), [nil, nil, .volumeReferences(0), nil, nil])
        XCTAssertEqual(running[.docker]?.issues, [.incomplete])
    }

    func testDockerFailureRetainsVersionAndEmptyVolumesParse() throws {
        let fixture = try makeFixture()
        try write("h/.docker/run/docker.sock", "fixture", in: fixture)
        let reports = try scan(fixture, desktopRunning: true) { endpoint, _ in
            switch endpoint {
            case .version: return Data(#"{"Version":"27.3.1"}"#.utf8)
            case .volumes: return Data(#"{"message":"unavailable"}"#.utf8)
            }
        }
        XCTAssertEqual(reports[.docker]?.items.map(\.version), ["27.3.1"])
        XCTAssertEqual(reports[.docker]?.issues, [.incomplete, .dockerUnavailable])
        let empty = try JSONDecoder().decode(InventoryMetadata.DockerVolumes.self, from: Data(#"{"Volumes":null}"#.utf8))
        XCTAssertNil(empty.Volumes)
    }

    func testCommandRunnerPreservesArgumentsAndBoundsOutputAndTime() throws {
        let literal = "literal $(ignored) *"
        let output = try BoundedProcess.run(executable: URL(fileURLWithPath: "/bin/echo"), arguments: [literal],
                                            timeout: .seconds(2), outputLimit: 1024)
        XCTAssertEqual(String(decoding: output, as: UTF8.self), literal + "\n")
        do {
            _ = try BoundedProcess.run(executable: URL(fileURLWithPath: "/usr/bin/yes"), arguments: [],
                                       timeout: .seconds(2), outputLimit: 1024)
            XCTFail("Expected output limit")
        } catch {
            XCTAssertEqual(error as? BoundedProcess.Failure, .outputLimit)
        }
        do {
            _ = try BoundedProcess.run(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["5"],
                                       timeout: .milliseconds(200), outputLimit: 1024)
            XCTFail("Expected timeout")
        } catch {
            XCTAssertEqual(error as? BoundedProcess.Failure, .timeout)
        }
    }

    private func scan(_ fixture: URL, environment: [String: String] = [:], venvRoots: [URL] = [], desktopRunning: Bool = false,
                      dockerQuery: @escaping (DockerEndpoint, URL) throws -> Data = { _, _ in
                          XCTFail("Unexpected Docker query")
                          throw CocoaError(.fileReadUnknown)
                      }) throws -> [InventorySource: InventoryReport] {
        let reports = try InventoryScan(systemRoot: fixture.appendingPathComponent("s"),
                                        home: fixture.appendingPathComponent("h"), environment: environment,
                                        dockerQuery: dockerQuery, isDockerSocket: { $0.kind == S_IFREG })
            .run(venvRoots: venvRoots, dockerDesktopRunning: desktopRunning)
        return Dictionary(uniqueKeysWithValues: reports.map { ($0.source, $0) })
    }

    private func makeFixture() throws -> URL {
        let fixture = try WorkspaceFixture()
        addTeardownBlock { try fixture.tearDown() }
        return fixture.root
    }

    private func write(_ path: String, _ contents: String, in root: URL) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url, options: .withoutOverwriting)
    }

    private func contentSnapshot(_ root: URL) throws -> [String: Data] {
        let entries = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]))
        var snapshot: [String: Data] = [:]
        for case let url as URL in entries {
            let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if attrs.isRegularFile == true, attrs.isSymbolicLink != true {
                snapshot[url.path] = try Data(contentsOf: url)
            }
        }
        return snapshot
    }
}
