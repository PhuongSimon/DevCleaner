import Foundation

public enum InventorySource: String, CaseIterable, Sendable {
    case brewIntel = "Homebrew Intel"
    case brewARM = "Homebrew ARM"
    case npm = "npm global"
    case node = "Node / NVM"
    case jdk = "JDK"
    case python = "Python / venv"
    case maven = "Maven"
    case gradle = "Gradle"
    case docker = "Docker"
}

public struct InventoryItem: Identifiable, Sendable {
    public let name: String
    public let version: String?
    public let size: Int64?
    public let origin: String
    public let dependency: Dependency?

    public var id: String { "\(origin)\u{0}\(name)" }

    public enum Dependency: Equatable, Sendable {
        case requested
        case installedAsDependency
        case declared(Int)
        case linked
        case volumeReferences(Int)
    }
}

public struct InventoryReport: Identifiable, Sendable {
    public let source: InventorySource
    public let items: [InventoryItem]
    public let issues: [Issue]
    public var id: InventorySource { source }

    public enum Issue: String, Hashable, CaseIterable, Sendable {
        case permission
        case incomplete
        case dockerUnavailable
    }
}

enum InventoryMetadata {
    struct BrewReceipt: Decodable {
        let installed_on_request: Bool?
        let installed_as_dependency: Bool?

        var dependency: InventoryItem.Dependency? {
            if installed_on_request == true { return .requested }
            if installed_on_request == false || installed_as_dependency == true { return .installedAsDependency }
            return nil
        }
    }

    struct NPMManifest: Decodable {
        let name: String?
        let version: String?
        let dependencies: [String: String]?
    }

    struct DockerVersion: Decodable {
        let Version: String
    }

    struct DockerVolumes: Decodable {
        struct Volume: Decodable {
            struct Usage: Decodable {
                let Size: Int64?
                let RefCount: Int?
            }
            let Name: String
            let Driver: String?
            let UsageData: Usage?
        }
        let Volumes: [Volume]?
        let Warnings: [String]?

        enum CodingKeys: String, CodingKey { case Volumes, Warnings }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            Volumes = try values.decode([Volume]?.self, forKey: .Volumes)
            Warnings = try values.decodeIfPresent([String].self, forKey: .Warnings)
        }
    }

    static func settings(_ data: Data) -> [String: String]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !value.isEmpty { result[key] = value }
        }
        return result
    }

    static func headerVersion(_ data: Data, keys: [String]) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            if words.count >= 3, words[0] == "#define" {
                values[String(words[1])] = String(words[2])
            }
        }
        let components = keys.compactMap { values[$0] }.filter { Int($0) != nil }
        return components.count == keys.count ? components.joined(separator: ".") : nil
    }

    static func version(_ name: String, prefix: String = "", suffix: String = "") -> String? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix), name.count > prefix.count + suffix.count
        else { return nil }
        let value = name.dropFirst(prefix.count).dropLast(suffix.count)
        guard value.first?.isASCII == true, value.first?.isNumber == true else { return nil }
        return String(value)
    }

    static func nonempty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}
