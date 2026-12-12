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
    var dockerSocketAvailable: (URL, InventoryFiles) -> Bool = LocalDockerQuery.available
    private let decoder = JSONDecoder()

    private var prefixes: [URL] { ["usr/local", "opt/homebrew", "opt/local"].map(system) }

    func run(venvRoots: [URL], dockerDesktopRunning: Bool) throws -> [InventoryReport] {
        let intel = try report(.brewIntel, files: InventoryFiles(scope: prefixes[0])) {
            try brew(prefixes[0], intel: true, files: $0)
        }
        let arm = try report(.brewARM, files: InventoryFiles(scope: prefixes[1])) {
            try brew(prefixes[1], intel: false, files: $0)
        }
        let formulae = (intel.items + arm.items).filter { URL(fileURLWithPath: $0.origin).pathComponents.contains("Cellar") }
        let nvmFiles = InventoryFiles()
        let nvmRoots = try nvmInstallations(nvmFiles)
        let nvmIssues = nvmFiles.issues
        return [
            intel, arm,
            try report(.npm, files: nvmFiles) { try npm(nvmRoots: nvmRoots, files: $0) },
            try report(.node, extraIssues: nvmIssues) { try node(nvmRoots: nvmRoots, files: $0) },
            try report(.jdk) { try jdks(formulae: formulae, files: $0) },
            try report(.python) { try python(venvRoots: venvRoots, files: $0) },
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

    private func system(_ path: String) -> URL { systemRoot.appendingPathComponent(path) }
    private func user(_ path: String) -> URL { home.appendingPathComponent(path) }

    private func configured(_ key: String) -> URL? {
        guard let path = environment[key], path.hasPrefix("/"), path != "/", !path.utf8.contains(0),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
        else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func unique(_ urls: [URL]) -> [URL] {
        var seen: Set<String> = []
        return urls.filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }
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

    private func nvmInstallations(_ files: InventoryFiles) throws -> [URL] {
        let roots = unique([
            configured("NVM_DIR"), configured("XDG_CONFIG_HOME")?.appendingPathComponent("nvm"),
            user(".nvm"), user(".config/nvm")
        ].compactMap { $0 })
        return try roots.flatMap { root in
            try directories(root.appendingPathComponent("versions/node"), files: files).filter {
                InventoryMetadata.version($0.lastPathComponent, prefix: "v") != nil
                    && files.isFile($0.appendingPathComponent("bin/node"), follow: true)
            }
        }
    }

    private func npm(nvmRoots: [URL], files: InventoryFiles) throws -> [InventoryItem] {
        let roots = prefixes + nvmRoots + [
            configured("NPM_CONFIG_PREFIX"), configured("npm_config_prefix"), user(".npm-global")
        ].compactMap { $0 }
        var result: [InventoryItem] = []
        for root in unique(roots.map({ $0.appendingPathComponent("lib/node_modules") })) {
            for child in try files.children(root) where !child.lastPathComponent.hasPrefix(".") {
                let name = child.lastPathComponent
                if name.hasPrefix("@"), files.info(child)?.kind == S_IFDIR {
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
            let manifest = url.appendingPathComponent("package.json")
            guard files.isFile(manifest) else { return nil }
            let metadata = decoded(InventoryMetadata.NPMManifest.self, at: manifest, files: files)
            return try item(InventoryMetadata.nonempty(metadata?.name) ?? fallback, metadata?.version, at: url,
                            size: files.size(url), dependency: metadata?.dependencies.map { .declared($0.count) })
        default: return nil
        }
    }

    private func node(nvmRoots: [URL], files: InventoryFiles) throws -> [InventoryItem] {
        var result: [InventoryItem] = []
        var seen: Set<String> = []
        for prefix in unique(nvmRoots + prefixes) {
            let binary = prefix.appendingPathComponent("bin/node")
            guard files.isFile(binary, follow: true), seen.insert(binary.resolvingSymlinksInPath().path).inserted
            else { continue }
            let installation = binary.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            let nvm = nvmRoots.contains(prefix)
            let version = nvm ? prefix.lastPathComponent :
                files.read(installation.appendingPathComponent("include/node/node_version.h"))
                    .flatMap { InventoryMetadata.headerVersion($0, keys: ["NODE_MAJOR_VERSION", "NODE_MINOR_VERSION", "NODE_PATCH_VERSION"]) }
            result.append(item(nvm ? "Node.js (NVM)" : "Node.js", version, at: binary))
        }
        return result
    }

    private func jdks(formulae: [InventoryItem], files: InventoryFiles) throws -> [InventoryItem] {
        var roots = [configured("JAVA_HOME")].compactMap { $0 }
        for base in [system("Library/Java/JavaVirtualMachines"), user("Library/Java/JavaVirtualMachines")] {
            roots += try files.children(base).filter { $0.pathExtension == "jdk" }
                .map { $0.appendingPathComponent("Contents/Home") }
        }
        roots += formulae.filter { $0.name == "openjdk" || $0.name.hasPrefix("openjdk@") }.map {
            URL(fileURLWithPath: $0.origin).appendingPathComponent("libexec/openjdk.jdk/Contents/Home")
        }
        return unique(roots).compactMap { root in
            guard files.isFile(root.appendingPathComponent("bin/javac"), follow: true) else { return nil }
            let release = files.read(root.appendingPathComponent("release")).flatMap(InventoryMetadata.settings)
            let version = release?["JAVA_VERSION"]
            let name = release?["IMPLEMENTOR"].map { $0 + " JDK" } ?? "JDK"
            return item(name, version, at: root)
        }
    }

    private func python(venvRoots: [URL], files: InventoryFiles) throws -> [InventoryItem] {
        let framework = system("Library/Frameworks/Python.framework/Versions")
        let pyenv = configured("PYENV_ROOT") ?? user(".pyenv")
        let installations = try directories(framework, files: files)
            + directories(pyenv.appendingPathComponent("versions"), files: files)
        var result: [InventoryItem] = []
        var seen: Set<String> = []
        for root in unique(installations + prefixes) {
            let binary = root.appendingPathComponent("bin/python3")
            guard files.isFile(binary, follow: true), seen.insert(binary.resolvingSymlinksInPath().path).inserted
            else { continue }
            let install = binary.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            let includes = try directories(install.appendingPathComponent("include"), files: files)
            let version = includes.lazy.filter { $0.lastPathComponent.hasPrefix("python3.") }
                .compactMap { files.read($0.appendingPathComponent("patchlevel.h")) }
                .compactMap { InventoryMetadata.headerVersion($0, keys: ["PY_MAJOR_VERSION", "PY_MINOR_VERSION", "PY_MICRO_VERSION"]) }
                .first
            result.append(item("Python", version ?? InventoryMetadata.version(install.lastPathComponent), at: binary))
        }

        let selected = venvRoots.filter {
            let parts = $0.path.split(separator: "/")
            return $0.isFileURL && $0.host?.isEmpty != false && $0.path.hasPrefix("/") && !$0.path.utf8.contains(0)
                && !parts.isEmpty && !parts.contains(".") && !parts.contains("..") && $0.path != home.path
        }
        if selected.count != venvRoots.count { files.issues.insert(.incomplete) }
        let roots = try directories(user(".virtualenvs"), files: files) + [configured("VIRTUAL_ENV")].compactMap { $0 }
            + selected.flatMap { [$0, $0.appendingPathComponent(".venv", isDirectory: true),
                                   $0.appendingPathComponent("venv", isDirectory: true)] }
        var checked: Set<String> = []
        for root in roots where checked.insert(root.path).inserted {
            try Task.checkCancellation()
            let configURL = root.appendingPathComponent("pyvenv.cfg", isDirectory: false)
            guard let data = files.read(configURL, rejectLinkedParents: true),
                  let config = InventoryMetadata.settings(data), config["home"] != nil
            else { continue }
            result.append(item("venv · " + root.lastPathComponent, config["version"] ?? config["version_info"], at: root))
        }
        return result
    }

    private func buildTools(_ source: InventorySource, formulae: [InventoryItem],
                            files: InventoryFiles) throws -> [InventoryItem] {
        let maven = source == .maven
        let executable = maven ? "mvn" : "gradle"
        let formula = maven ? "maven" : "gradle"
        var roots = (maven ? ["MAVEN_HOME", "M2_HOME"] : ["GRADLE_HOME"]).compactMap(configured)
        roots += formulae.filter { $0.name == formula || $0.name.hasPrefix(formula + "@") }.map {
            URL(fileURLWithPath: $0.origin).appendingPathComponent("libexec")
        }
        let userHome = maven ? configured("MAVEN_USER_HOME") ?? user(".m2") : configured("GRADLE_USER_HOME") ?? user(".gradle")
        let wrapper = userHome.appendingPathComponent("wrapper/dists")
        let family = maven ? "apache-maven-" : "gradle-"
        for distribution in try directories(wrapper, files: files) where distribution.lastPathComponent.hasPrefix(family) {
            for hash in try directories(distribution, files: files) {
                roots += try directories(hash, files: files).filter { $0.lastPathComponent.hasPrefix(family) }
            }
        }
        for prefix in prefixes {
            let binary = prefix.appendingPathComponent("bin/" + executable)
            if files.isFile(binary, follow: true) {
                roots.append(binary.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent())
            }
        }
        var result: [InventoryItem] = []
        for root in unique(roots) {
            let binary = root.appendingPathComponent("bin/" + executable)
            guard files.isFile(binary, follow: true) else { continue }
            let jarPrefix = maven ? "maven-core-" : "gradle-core-"
            let library = try files.children(root.appendingPathComponent("lib"))
            let version = library.lazy.filter { files.isFile($0) }.compactMap {
                InventoryMetadata.version($0.lastPathComponent, prefix: jarPrefix, suffix: ".jar")
            }.first
            result.append(item(source.rawValue, version, at: binary))
        }
        return result
    }

    private func docker(desktopRunning: Bool, files: InventoryFiles) throws -> [InventoryItem] {
        var result: [InventoryItem] = []
        for app in [system("Applications/Docker.app"), user("Applications/Docker.app")] {
            guard let data = files.read(app.appendingPathComponent("Contents/Info.plist")),
                  let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  plist["CFBundleIdentifier"] as? String == "com.docker.docker" else { continue }
            result.append(item("Docker Desktop", plist["CFBundleShortVersionString"] as? String, at: app))
        }
        for cli in unique((prefixes + [user(".docker")]).map { $0.appendingPathComponent("bin/docker") }) {
            if files.isFile(cli, follow: true) { result.append(item("Docker CLI", nil, at: cli)) }
        }
        let socket = user(".docker/run/docker.sock")
        guard desktopRunning, dockerSocketAvailable(socket, files) else {
            if desktopRunning || !result.isEmpty { files.issues.insert(.dockerUnavailable) }
            return result
        }
        do {
            let engine = try decoder.decode(InventoryMetadata.DockerVersion.self, from: dockerQuery(.version, socket))
            result.append(item("Docker Engine", engine.Version, at: socket))
            let volumes = try decoder.decode(InventoryMetadata.DockerVolumes.self, from: dockerQuery(.volumes, socket))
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
