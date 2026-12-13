import Darwin
import Foundation

public struct DeveloperCacheResult: Identifiable, Sendable {
    public var id: URL { location }
    public let name: String
    public let location: URL
    public let reviewOnly: Bool
    public let status: Status

    public enum Status: Equatable, Sendable {
        case measured(Int64)
        case missing
        case permission
        case incomplete
    }
}

public enum DeveloperCacheScanner {
    private static let sources: [(name: String, path: String, reviewOnly: Bool)] = [
        ("Homebrew", "Library/Caches/Homebrew", false),
        ("npm", ".npm/_cacache", false),
        ("pip", "Library/Caches/pip", false),
        ("VS Code · Cache", "Library/Application Support/Code/Cache", false),
        ("VS Code · CachedData", "Library/Application Support/Code/CachedData", false),
        ("VS Code · Nhật ký", "Library/Application Support/Code/logs", true),
        ("Maven · Repository", ".m2/repository", true),
        ("Gradle · Thư viện phụ thuộc", ".gradle/caches/modules-2/files-2.1", true),
        ("Gradle · Wrapper", ".gradle/wrapper/dists", true)
    ]

    public static var sourceCount: Int { sources.count }

    public static func scan(onResult: @Sendable (DeveloperCacheResult) async -> Void) async throws {
        try await scan(home: FileManager.default.homeDirectoryForCurrentUser, onResult: onResult)
    }

    static func scan(home: URL, onResult: @Sendable (DeveloperCacheResult) async -> Void) async throws {
        let files = InventoryFiles(scope: home, localOnly: true)
        let homeUnavailable = files.info(home, follow: true) == nil
        let rootIssue = files.issues.contains(.permission) ? DeveloperCacheResult.Status.permission : .incomplete
        for source in sources {
            try Task.checkCancellation()
            files.issues.removeAll()
            let location = home.appendingPathComponent(source.path, isDirectory: true)
            let status: DeveloperCacheResult.Status
            if homeUnavailable {
                status = rootIssue
            } else if let info = files.info(location, follow: true) {
                if info.kind == S_IFDIR, let size = try files.size(location, allocated: true) {
                    status = .measured(size)
                } else {
                    status = files.issues.contains(.permission) ? .permission : .incomplete
                }
            } else if files.issues.isEmpty {
                status = .missing
            } else {
                status = files.issues.contains(.permission) ? .permission : .incomplete
            }
            try Task.checkCancellation()
            await onResult(DeveloperCacheResult(name: source.name, location: location,
                                                reviewOnly: source.reviewOnly, status: status))
        }
        try Task.checkCancellation()
    }
}
