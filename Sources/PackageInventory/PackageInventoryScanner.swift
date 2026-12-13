import Darwin
import Foundation

public enum PackageInventoryScanner {
    public static func scan(venvRoots: [URL], dockerDesktopRunning: Bool) throws -> [InventoryReport] {
        try InventoryScan(
            systemRoot: URL(fileURLWithPath: "/", isDirectory: true),
            home: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment,
            dockerQuery: LocalDockerQuery.get
        ).run(venvRoots: venvRoots, dockerDesktopRunning: dockerDesktopRunning)
    }
}

struct InventoryScan {
    let systemRoot: URL
    let home: URL
    let environment: [String: String]
    let dockerQuery: (DockerEndpoint, URL) throws -> Data
    var isDockerSocket: (stat) -> Bool = { $0.kind == S_IFSOCK }
    private let decoder = JSONDecoder()

    private var prefixes: [URL] {
        ["usr/local", "opt/homebrew", "opt/local"].map { systemRoot.appendingPathComponent($0, isDirectory: true) }
    }

    func run(venvRoots: [URL], dockerDesktopRunning: Bool) throws -> [InventoryReport] {
        let intel = try report(.brewIntel, files: InventoryFiles(scope: prefixes[0])) {
            try brew(prefixes[0], intel: true, files: $0)
        }
        let arm = try report(.brewARM, files: InventoryFiles(scope: prefixes[1])) {
            try brew(prefixes[1], intel: false, files: $0)
        }
        let formulae = (intel.items + arm.items).filter { URL(fileURLWithPath: $0.origin, isDirectory: true).pathComponents.contains("Cellar") }
        let budget = InventoryFiles.Budget()
        let nvmFiles = InventoryFiles(budget: budget)
        let nvmRoots = try nvmInstallations(nvmFiles, budget: budget)
        let nvmIssues = nvmFiles.issues
        return [
            intel, arm,
            try report(.npm, files: nvmFiles) { try npm(nvmRoots: nvmRoots, files: $0, budget: budget) },
            try report(.node, extraIssues: nvmIssues) { try node(nvmRoots: nvmRoots, formulae: formulae, files: $0) },
            try report(.jdk) { try jdks(formulae: formulae, files: $0) },
            try report(.python) { try python(venvRoots: venvRoots, formulae: formulae, files: $0) },
            try report(.maven) { try buildTools(.maven, formulae: formulae, files: $0) },
            try report(.gradle) { try buildTools(.gradle, formulae: formulae, files: $0) },
            try report(.docker) { try docker(desktopRunning: dockerDesktopRunning, files: $0) }
        ]
    }

    private func report(_ source: InventorySource, files: InventoryFiles = InventoryFiles(),
                        extraIssues: Set<InventoryReport.Issue> = [],
                        _ collect: (InventoryFiles) throws -> [InventoryItem]) throws -> InventoryReport {
        try Task.checkCancellation()
        var seen: Set<String> = []
        let items = try collect(files).filter { seen.insert($0.id).inserted }.sorted {
            ($0.name.lowercased(), $0.origin) < ($1.name.lowercased(), $1.origin)
        }
        let issues = files.issues.union(extraIssues)
        return InventoryReport(source: source, items: items, issues: InventoryReport.Issue.allCases.filter(issues.contains))
    }

    private func configured(_ key: String) -> URL? {
        guard let path = environment[key], path.hasPrefix("/"), path != "/", !path.utf8.contains(0),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
        else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func decoded<T: Decodable>(_ type: T.Type, at url: URL, files: InventoryFiles) -> T? {
        guard let data = files.read(url) else { return nil }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            files.issues.insert(.incomplete)
            return nil
        }
    }

    private func directories(_ url: URL, files: InventoryFiles) throws -> [URL] {
        try files.children(url).filter { files.info($0)?.kind == S_IFDIR }
    }

    private func item(_ name: String, _ version: String?, at url: URL, size: Int64? = nil,
                      dependency: InventoryItem.Dependency? = nil) -> InventoryItem {
        InventoryItem(name: name, version: InventoryMetadata.nonempty(version),
                      size: size, origin: url.path, dependency: dependency)
    }

    private func brew(_ prefix: URL, intel: Bool, files: InventoryFiles) throws -> [InventoryItem] {
        var result: [InventoryItem] = []
        var cellars = [prefix.appendingPathComponent("Cellar")]
        if intel { cellars.append(prefix.appendingPathComponent("Homebrew/Cellar")) }
        for cellar in cellars {
            for formula in try directories(cellar, files: files) {
                for keg in try directories(formula, files: files) {
                    let receiptURL = keg.appendingPathComponent("INSTALL_RECEIPT.json")
                    guard files.isFile(receiptURL) else { continue }
                    guard let receipt = decoded(InventoryMetadata.BrewReceipt.self, at: receiptURL, files: files)
                    else { continue }
                    result.append(try item(formula.lastPathComponent, keg.lastPathComponent, at: keg,
                                           size: files.size(keg), dependency: receipt.dependency))
                }
            }
        }
        for cask in try directories(prefix.appendingPathComponent("Caskroom"), files: files) {
            let metadata = cask.appendingPathComponent(".metadata")
            let receipt = decoded(InventoryMetadata.BrewReceipt.self,
                                  at: metadata.appendingPathComponent("INSTALL_RECEIPT.json"), files: files)
            for version in try directories(metadata, files: files) {
                result.append(item(cask.lastPathComponent, version.lastPathComponent, at: version,
                                   dependency: receipt?.dependency))
            }
        }
        if result.isEmpty, files.isFile(prefix.appendingPathComponent("bin/brew"), follow: true) {
            result.append(item("Homebrew", nil, at: prefix))
        }
        return result
    }

    private struct NodeInstallation {
        let prefix: URL
        let scope: InventoryFiles
    }

    private func nvmInstallations(_ files: InventoryFiles, budget: InventoryFiles.Budget) throws -> [NodeInstallation] {
        var roots = [(home.appendingPathComponent(".nvm", isDirectory: true), home),
                     (home.appendingPathComponent(".config/nvm", isDirectory: true), home)]
        if let root = configured("NVM_DIR") { roots.append((root, root)) }
        if let xdg = configured("XDG_CONFIG_HOME") {
            roots.append((xdg.appendingPathComponent("nvm", isDirectory: true), xdg))
        }
        var seen: Set<String> = []
        var result: [NodeInstallation] = []
        for (root, anchor) in roots where seen.insert(root.path).inserted {
            let scope = InventoryFiles(scope: anchor, budget: budget)
            let versions = root.appendingPathComponent("versions/node", isDirectory: true)
            for prefix in try scope.children(versions) {
                guard InventoryMetadata.version(prefix.lastPathComponent, prefix: "v") != nil,
                      scope.isFile(prefix.appendingPathComponent("bin/node", isDirectory: false), follow: true)
                else { continue }
                result.append(NodeInstallation(prefix: prefix, scope: scope))
            }
            files.issues.formUnion(scope.issues)
        }
        return result
    }

    private func npm(nvmRoots: [NodeInstallation], files report: InventoryFiles,
                     budget: InventoryFiles.Budget) throws -> [InventoryItem] {
        // Reuse the NVM descriptor for every version. Never reopen a discovered prefix as a trust root.
        let global = prefixes + [configured("NPM_CONFIG_PREFIX"), configured("npm_config_prefix")].compactMap { $0 }
        var installs = nvmRoots
        installs.append(NodeInstallation(prefix: home.appendingPathComponent(".npm-global", isDirectory: true),
                                         scope: InventoryFiles(scope: home, budget: budget)))
        installs += global.map { NodeInstallation(prefix: $0, scope: InventoryFiles(scope: $0, budget: budget)) }
        var seen: Set<String> = []
        var result: [InventoryItem] = []
        for install in installs where seen.insert(install.prefix.path).inserted {
            try Task.checkCancellation()
            let files = install.scope
            defer { report.issues.formUnion(files.issues) }
            let root = install.prefix.appendingPathComponent("lib/node_modules", isDirectory: true)
            for child in try files.children(root) where !child.lastPathComponent.hasPrefix(".") {
                let name = child.lastPathComponent
                if name.hasPrefix("@"), files.info(child, follow: true)?.kind == S_IFDIR {
                    for scoped in try files.children(child) {
                        if let package = try npmPackage(scoped, fallback: name + "/" + scoped.lastPathComponent, files: files) {
                            result.append(package)
                        }
                    }
                } else if !name.hasPrefix("@"), let package = try npmPackage(child, fallback: name, files: files) {
                    result.append(package)
                }
            }
        }
        return result
    }

    private func npmPackage(_ url: URL, fallback: String, files: InventoryFiles) throws -> InventoryItem? {
        switch files.info(url)?.kind {
        case S_IFLNK: return item(fallback, nil, at: url, dependency: .linked)
        case S_IFDIR:
            let manifest = url.appendingPathComponent("package.json", isDirectory: false)
            guard files.isFile(manifest, follow: true) else { return nil }
            let metadata = decoded(InventoryMetadata.NPMManifest.self, at: manifest, files: files)
            return try item(InventoryMetadata.nonempty(metadata?.name) ?? fallback, metadata?.version, at: url,
                            size: files.size(url), dependency: metadata?.dependencies.map { .declared($0.count) })
        default: return nil
        }
    }

    private func node(nvmRoots: [NodeInstallation], formulae: [InventoryItem], files: InventoryFiles) throws -> [InventoryItem] {
        var result: [InventoryItem] = []
        for installation in nvmRoots {
            try Task.checkCancellation()
            let binary = installation.prefix.appendingPathComponent("bin/node", isDirectory: false)
            result.append(item("Node.js (NVM)", installation.prefix.lastPathComponent, at: binary))
        }
        // Inspect receipt-backed kegs directly, even when bin/node at the prefix is a symlink.
        let kegs = formulae.filter { $0.name == "node" || $0.name.hasPrefix("node@") }
            .map { URL(fileURLWithPath: $0.origin, isDirectory: true) }
        for prefix in prefixes {
            let scope = InventoryFiles(scope: prefix)
            defer { files.issues.formUnion(scope.issues) }
            for root in [prefix] + kegs.filter({ $0.pathComponents.starts(with: prefix.pathComponents) }) {
                try Task.checkCancellation()
                let binary = root.appendingPathComponent("bin/node", isDirectory: false)
                guard scope.isFile(binary, follow: true) else { continue }
                let header = root.appendingPathComponent("include/node/node_version.h", isDirectory: false)
                let version = scope.read(header).flatMap {
                    InventoryMetadata.headerVersion($0, keys: ["NODE_MAJOR_VERSION", "NODE_MINOR_VERSION", "NODE_PATCH_VERSION"])
                }
                result.append(item("Node.js", version, at: binary))
            }
        }
        return result
    }

    private func jdks(formulae: [InventoryItem], files: InventoryFiles) throws -> [InventoryItem] {
        var result: [InventoryItem] = []

        func inspect(_ root: URL, within scope: InventoryFiles) throws {
            try Task.checkCancellation()
            let compiler = root.appendingPathComponent("bin/javac", isDirectory: false)
            guard scope.isFile(compiler, follow: true) else { return }
            let metadata = root.appendingPathComponent("release", isDirectory: false)
            let release = scope.read(metadata).flatMap(InventoryMetadata.settings)
            let name = release?["IMPLEMENTOR"].map { $0 + " JDK" } ?? "JDK"
            result.append(item(name, release?["JAVA_VERSION"], at: root))
        }

        // JAVA_HOME is an explicit installation root. Never resolve aliases for deduplication.
        if let root = configured("JAVA_HOME"), root.path != "/" {
            let scope = InventoryFiles(scope: root)
            try inspect(root, within: scope)
            files.issues.formUnion(scope.issues)
        }
        let library = systemRoot.appendingPathComponent("Library", isDirectory: true)
        for (anchor, directory) in [(library, "Java/JavaVirtualMachines"), (home, "Library/Java/JavaVirtualMachines")] {
            let scope = InventoryFiles(scope: anchor)
            let base = anchor.appendingPathComponent(directory, isDirectory: true)
            for bundle in try scope.children(base) where bundle.pathExtension == "jdk" {
                try inspect(bundle.appendingPathComponent("Contents/Home", isDirectory: true), within: scope)
            }
            files.issues.formUnion(scope.issues)
        }
        // Keep the Homebrew prefix as the device boundary, even for a nested JDK.
        for prefix in prefixes.prefix(2) {
            let scope = InventoryFiles(scope: prefix)
            for formula in formulae where formula.name == "openjdk" || formula.name.hasPrefix("openjdk@") {
                let keg = URL(fileURLWithPath: formula.origin, isDirectory: true)
                guard keg.pathComponents.starts(with: prefix.pathComponents) else { continue }
                let root = keg.appendingPathComponent("libexec/openjdk.jdk/Contents/Home", isDirectory: true)
                try inspect(root, within: scope)
            }
            files.issues.formUnion(scope.issues)
        }
        return result
    }

    private func pythonRuntime(_ root: URL, scope: InventoryFiles) throws -> InventoryItem? {
        // Framework and pyenv installations often expose python3 as an alias.
        // Probe the versioned file directly without reading the link destination.
        let parts = root.lastPathComponent.split(separator: ".", omittingEmptySubsequences: false)
        var names = ["python3"]
        if parts.count >= 2, parts[0] == "3", !parts[1].isEmpty,
           parts[1].allSatisfy({ $0.isASCII && $0.isNumber }) {
            names.insert("python3." + parts[1], at: 0)
        }
        let binaries = names.map { root.appendingPathComponent("bin/" + $0, isDirectory: false) }
        guard let binary = binaries.first(where: { scope.isFile($0, follow: true) }) else { return nil }
        let include = root.appendingPathComponent("include", isDirectory: true)
        // A shared prefix can have headers for several interpreters.
        let headers = try scope.children(include).filter {
            names.count > 1 ? $0.lastPathComponent == names[0] : $0.lastPathComponent.hasPrefix("python3.")
        }
        var version: String?
        if headers.count == 1, let header = headers.first {
            let patch = header.appendingPathComponent("patchlevel.h", isDirectory: false)
            if let data = scope.read(patch) {
                version = InventoryMetadata.headerVersion(data, keys: ["PY_MAJOR_VERSION", "PY_MINOR_VERSION", "PY_MICRO_VERSION"])
            }
        }
        return item("Python", version ?? InventoryMetadata.version(root.lastPathComponent), at: binary)
    }

    private func python(venvRoots: [URL], formulae: [InventoryItem], files: InventoryFiles) throws -> [InventoryItem] {
        let budget = InventoryFiles.Budget()
        var result: [InventoryItem] = []
        func versions(in base: URL, scope: InventoryFiles) throws {
            for root in try scope.children(base) where root.lastPathComponent != "Current" {
                try Task.checkCancellation()
                if let runtime = try pythonRuntime(root, scope: scope) { result.append(runtime) }
            }
        }

        let library = systemRoot.appendingPathComponent("Library", isDirectory: true)
        let framework = "Frameworks/Python.framework/Versions"
        let systemFiles = InventoryFiles(scope: library, budget: budget)
        try versions(in: library.appendingPathComponent(framework, isDirectory: true), scope: systemFiles)
        files.issues.formUnion(systemFiles.issues)

        let homeFiles = InventoryFiles(scope: home, budget: budget)
        let pyenv = configured("PYENV_ROOT")
        let pyenvScope = pyenv.map { InventoryFiles(scope: $0, budget: budget) } ?? homeFiles
        let pyenvRoot = pyenv ?? home.appendingPathComponent(".pyenv", isDirectory: true)
        try versions(in: pyenvRoot.appendingPathComponent("versions", isDirectory: true), scope: pyenvScope)
        files.issues.formUnion(pyenvScope.issues)

        let kegs = formulae.filter { $0.name == "python" || $0.name.hasPrefix("python@") }
            .map { URL(fileURLWithPath: $0.origin, isDirectory: true) }
        for prefix in prefixes {
            let scope = InventoryFiles(scope: prefix, budget: budget)
            if let runtime = try pythonRuntime(prefix, scope: scope) { result.append(runtime) }
            for keg in kegs where keg.pathComponents.starts(with: prefix.pathComponents) {
                try versions(in: keg.appendingPathComponent(framework, isDirectory: true), scope: scope)
            }
            files.issues.formUnion(scope.issues)
        }

        var checked: Set<String> = []
        func inspectVenv(_ root: URL, scope: InventoryFiles) throws {
            try Task.checkCancellation()
            guard checked.insert(root.path).inserted else { return }
            let configURL = root.appendingPathComponent("pyvenv.cfg", isDirectory: false)
            guard let data = scope.read(configURL),
                  let config = InventoryMetadata.settings(data), config["home"] != nil
            else { return }
            result.append(item("venv · " + root.lastPathComponent, config["version"] ?? config["version_info"], at: root))
        }
        let managed = home.appendingPathComponent(".virtualenvs", isDirectory: true)
        for root in try homeFiles.children(managed) {
            try inspectVenv(root, scope: homeFiles)
        }
        files.issues.formUnion(homeFiles.issues)

        for root in venvRoots {
            try Task.checkCancellation()
            let parts = root.path.split(separator: "/")
            guard root.isFileURL, root.host?.isEmpty != false, root.path.hasPrefix("/"), !root.path.utf8.contains(0),
                  !parts.isEmpty, !parts.contains("."), !parts.contains(".."), root.path != home.path else {
                files.issues.insert(.incomplete)
                continue
            }
            let scope = InventoryFiles(scope: root, budget: budget)
            try inspectVenv(root, scope: scope)
            for name in [".venv", "venv"] {
                try inspectVenv(root.appendingPathComponent(name, isDirectory: true), scope: scope)
            }
            files.issues.formUnion(scope.issues)
        }
        if let root = configured("VIRTUAL_ENV"), root.path != "/", root.path != home.path {
            let scope = InventoryFiles(scope: root, budget: budget)
            try inspectVenv(root, scope: scope)
            files.issues.formUnion(scope.issues)
        }
        return result
    }

    private func buildTools(_ source: InventorySource, formulae: [InventoryItem],
                            files: InventoryFiles) throws -> [InventoryItem] {
        let maven = source == .maven
        let executable = maven ? "mvn" : "gradle"
        let formula = maven ? "maven" : "gradle"
        let jarPrefix = formula + "-core-"
        let budget = InventoryFiles.Budget()
        var result: [InventoryItem] = []
        var seen: Set<String> = []

        func inspect(_ root: URL, scope: InventoryFiles) throws {
            try Task.checkCancellation()
            let binary = root.appendingPathComponent("bin/" + executable, isDirectory: false)
            guard seen.insert(binary.path).inserted, scope.isFile(binary, follow: true) else { return }
            let library = root.appendingPathComponent("lib", isDirectory: true)
            let versions = try scope.children(library).compactMap { entry -> String? in
                guard let version = InventoryMetadata.version(entry.lastPathComponent, prefix: jarPrefix, suffix: ".jar"),
                      scope.isFile(entry, follow: true) else { return nil }
                return version
            }
            if versions.count > 1 { scope.issues.insert(.incomplete) }
            result.append(item(source.rawValue, versions.count == 1 ? versions.first : nil, at: binary))
        }

        // Keep the same device boundary from the wrapper root through the core JAR.
        let custom = configured(maven ? "MAVEN_USER_HOME" : "GRADLE_USER_HOME")
        let userHome = custom ?? home.appendingPathComponent(maven ? ".m2" : ".gradle", isDirectory: true)
        let wrapper = userHome.appendingPathComponent("wrapper/dists", isDirectory: true)
        let family = maven ? "apache-maven-" : "gradle-"
        let wrappers = InventoryFiles(scope: custom ?? home, budget: budget)
        for distribution in try wrappers.children(wrapper) where distribution.lastPathComponent.hasPrefix(family) {
            for hash in try wrappers.children(distribution) {
                for root in try wrappers.children(hash) where root.lastPathComponent.hasPrefix(family) {
                    try inspect(root, scope: wrappers)
                }
            }
        }
        files.issues.formUnion(wrappers.issues)

        let kegs = formulae.filter { $0.name == formula || $0.name.hasPrefix(formula + "@") }
            .map { URL(fileURLWithPath: $0.origin, isDirectory: true) }
        for prefix in prefixes {
            let scope = InventoryFiles(scope: prefix, budget: budget)
            try inspect(prefix, scope: scope)
            for keg in kegs where keg.pathComponents.starts(with: prefix.pathComponents) {
                try inspect(keg.appendingPathComponent("libexec", isDirectory: true), scope: scope)
            }
            files.issues.formUnion(scope.issues)
        }
        for key in maven ? ["MAVEN_HOME", "M2_HOME"] : ["GRADLE_HOME"] {
            guard let root = configured(key), root.path != "/" else { continue }
            let scope = InventoryFiles(scope: root, budget: budget)
            try inspect(root, scope: scope)
            files.issues.formUnion(scope.issues)
        }
        return result
    }

    private func docker(desktopRunning: Bool, files: InventoryFiles) throws -> [InventoryItem] {
        var result: [InventoryItem] = []
        let applications = systemRoot.appendingPathComponent("Applications", isDirectory: true)
        let systemFiles = InventoryFiles(scope: applications)
        let homeFiles = InventoryFiles(scope: home)
        defer {
            files.issues.formUnion(systemFiles.issues)
            files.issues.formUnion(homeFiles.issues)
        }
        let apps = [(applications.appendingPathComponent("Docker.app", isDirectory: true), systemFiles),
                    (home.appendingPathComponent("Applications/Docker.app", isDirectory: true), homeFiles)]
        for (app, scope) in apps {
            let metadata = app.appendingPathComponent("Contents/Info.plist", isDirectory: false)
            guard let data = scope.read(metadata),
                  let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  plist["CFBundleIdentifier"] as? String == "com.docker.docker" else { continue }
            result.append(item("Docker Desktop", plist["CFBundleShortVersionString"] as? String, at: app))
            let bundled = app.appendingPathComponent("Contents/Resources/bin/docker", isDirectory: false)
            if scope.isFile(bundled, follow: true) { result.append(item("Docker CLI", nil, at: bundled)) }
        }
        for prefix in prefixes {
            let scope = InventoryFiles(scope: prefix)
            let cli = prefix.appendingPathComponent("bin/docker", isDirectory: false)
            if scope.isFile(cli, follow: true) { result.append(item("Docker CLI", nil, at: cli)) }
            files.issues.formUnion(scope.issues)
        }
        let cli = home.appendingPathComponent(".docker/bin/docker", isDirectory: false)
        if homeFiles.isFile(cli, follow: true) { result.append(item("Docker CLI", nil, at: cli)) }

        let socket = home.appendingPathComponent(".docker/run/docker.sock", isDirectory: false)
        guard desktopRunning,
              let expected = LocalDockerQuery.identity(socket: socket, files: homeFiles, isSocket: isDockerSocket) else {
            if desktopRunning || !result.isEmpty { files.issues.insert(.dockerUnavailable) }
            return result
        }

        // curl reconnects by pathname. Reject results if the endpoint changed around either request.
        func verifySocket() throws {
            try Task.checkCancellation()
            let scope = InventoryFiles(scope: home)
            defer { files.issues.formUnion(scope.issues) }
            guard LocalDockerQuery.identity(socket: socket, files: scope, isSocket: isDockerSocket) == expected
            else { throw BoundedProcess.Failure.inaccessible }
        }
        func query(_ endpoint: DockerEndpoint) throws -> Data {
            try verifySocket()
            let data = try dockerQuery(endpoint, socket)
            try verifySocket()
            return data
        }

        do {
            let engine = try decoder.decode(InventoryMetadata.DockerVersion.self, from: query(.version))
            result.append(item("Docker Engine", engine.Version, at: socket))
            let volumes = try decoder.decode(InventoryMetadata.DockerVolumes.self, from: query(.volumes))
            if volumes.Warnings?.isEmpty == false { files.issues.insert(.incomplete) }
            for volume in volumes.Volumes ?? [] {
                let usage = volume.UsageData
                let label = InventoryMetadata.nonempty(volume.Driver).map { " · " + $0 } ?? ""
                let size = usage?.Size.flatMap { $0 >= 0 ? $0 : nil }
                let references = usage?.RefCount.flatMap { $0 >= 0 ? InventoryItem.Dependency.volumeReferences($0) : nil }
                result.append(InventoryItem(name: volume.Name, version: nil, size: size,
                                            origin: socket.path + " (volume" + label + ")", dependency: references))
            }
        } catch let error as CancellationError {
            throw error
        } catch {
            files.issues.insert(.incomplete)
            files.issues.insert(.dockerUnavailable)
        }
        return result
    }
}
