import Foundation
import os

// All copies of one preview share a single attempt, including copies held by an open sheet.
final class ReviewAttempt: @unchecked Sendable {
    private let lock = NSLock()
    private var consumed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !consumed else { return false }
        consumed = true
        return true
    }
}

public struct ReviewSelection: Sendable {
    enum Purpose: Sendable { case dryRun, trash }

    let purpose: Purpose
    public let preview: ReviewPreview
    public private(set) var selected: Set<UUID> = []
    public private(set) var confirmed: Set<URL> = []

    public init(preview: ReviewPreview) {
        self.init(preview: preview, purpose: .dryRun)
    }

    init(preview: ReviewPreview, purpose: Purpose) {
        self.preview = preview
        self.purpose = purpose
    }

    public mutating func select(_ id: UUID, enabled: Bool) {
        guard !preview.isPartial, let item = preview.items.first(where: { $0.id == id }),
              item.snapshot != nil, item.block == nil else { return }
        if enabled { selected.insert(id) } else { selected.remove(id) }
        confirmed.remove(item.project)
    }

    public mutating func confirm(_ project: URL, enabled: Bool) {
        if enabled, items.contains(where: { $0.project == project }) {
            confirmed.insert(project)
        } else {
            confirmed.remove(project)
        }
    }

    var items: [ReviewItem] { preview.items.filter { selected.contains($0.id) } }

    public var ready: Bool {
        guard !preview.isPartial, preview.policyVersion == SafetyPolicy.version, !selected.isEmpty else { return false }
        return items.allSatisfy { $0.snapshot != nil && $0.block == nil && confirmed.contains($0.project) }
    }
}

public struct ReviewResult: Identifiable, Sendable {
    public let id: UUID
    public let outcome: Outcome

    public enum Outcome: Equatable, Sendable {
        case checked
        case moved
        case blocked(ReviewBlock)

        var code: String {
            switch self {
            case .checked: return "dryRun"
            case .moved: return "trashed"
            case .blocked(let reason): return reason.rawValue
            }
        }
    }
}

public enum ReviewDryRun {
    public static func run(_ selection: ReviewSelection) -> [ReviewResult] {
        ReviewBatch.process(selection, operation: .check)
    }
}

public enum CleanupExecutor {
    // No CI evidence yet. FileManager's path-based move cannot pin the inspected inode.
    // Both conditions must be resolved in code before the real adapter can be released.
    public static var canClean: Bool { false }

    public static func run(_ selection: ReviewSelection) -> [ReviewResult] {
        guard canClean else { return ReviewBatch.process(selection, operation: .locked) }
        return ReviewBatch.process(selection, operation: .trash { url in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        })
    }
}

enum ReviewBatch {
    enum Operation {
        case check
        case locked
        case trash((URL) throws -> Void)

        func accepts(_ purpose: ReviewSelection.Purpose) -> Bool {
            switch (self, purpose) {
            case (.check, .dryRun), (.trash, .trash): return true
            default: return false
            }
        }
    }

    private static let log = Logger(subsystem: "DevCleaner", category: "Review")

    // Only random identifiers and closed-set outcome codes enter the local unified log.
    static func audit(_ scan: UUID, _ result: ReviewResult) {
        log.notice("scan=\(scan.uuidString, privacy: .public) item=\(result.id.uuidString, privacy: .public) result=\(result.outcome.code, privacy: .public)")
    }

    static func process(_ selection: ReviewSelection, operation: Operation,
                        audit record: (UUID, ReviewResult) -> Void = audit) -> [ReviewResult] {
        let items = selection.items
        let authorized = operation.accepts(selection.purpose) && selection.ready && selection.preview.attempt.claim()
        let conflicts = overlapping(items.map(\.url))
        var results: [ReviewResult] = []
        for item in items {
            let outcome: ReviewResult.Outcome
            if !authorized {
                outcome = .blocked(.locked)
            } else if conflicts.contains(item.url) {
                outcome = .blocked(.overlap)
            } else {
                outcome = perform(operation, on: item)
            }
            let result = ReviewResult(id: item.id, outcome: outcome)
            record(selection.preview.id, result)
            results.append(result)
        }
        return results
    }

    private static func perform(_ operation: Operation, on item: ReviewItem) -> ReviewResult.Outcome {
        do {
            try Task.checkCancellation()
            try SafetyPolicy.revalidate(item)
            try Task.checkCancellation()
        } catch let reason as ReviewBlock {
            return .blocked(reason)
        } catch is CancellationError {
            return .blocked(.cancelled)
        } catch {
            return .blocked(.incomplete)
        }

        guard case .trash(let move) = operation else { return .checked }
        do {
            try move(item.url)
            return .moved
        } catch {
            return .blocked(.trashFailed)
        }
    }

    static func overlapping(_ urls: [URL]) -> Set<URL> {
        let byPath = Dictionary(grouping: urls) { $0.pathComponents.map { $0.lowercased() } }
        var conflicts: Set<URL> = []
        for (path, group) in byPath {
            if group.count > 1 { conflicts.formUnion(group) }
            var ancestor = path
            while ancestor.count > 1 {
                ancestor.removeLast()
                if let parents = byPath[ancestor] {
                    conflicts.formUnion(parents)
                    conflicts.formUnion(group)
                }
            }
        }
        return conflicts
    }
}
