import Darwin
import Foundation

public struct OperationRecord: Codable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable {
        case prepared, applied, restored, completed, cancelled, failed, needsReview, conflict
        public var needsRecovery: Bool { [.prepared, .applied, .needsReview, .conflict].contains(self) }
        public var label: String {
            switch self {
            case .prepared: return "Prepared"
            case .applied: return "Applied"
            case .restored: return "Restored"
            case .completed: return "Completed"
            case .cancelled: return "Cancelled"
            case .failed: return "Failed"
            case .needsReview: return "Needs review"
            case .conflict: return "Conflict"
            }
        }
    }
    public let id: UUID
    public let created: Date
    public let capability: String
    public let title: String
    public let original: Bool?
    public let intended: Bool?
    public var state: State
    public var detail: String
    /// When the outcome was last recorded; nil for records that were never updated, including those written
    /// before this field existed (decoded when present, so older history still loads under journal version 1).
    public var updated: Date?
    /// Set only for a harness route edit (`RouteEditRecord.capability`): the one key's origins, never file content.
    public var routeEdit: RouteEditRecord?

    public init(capability: String, title: String, original: Bool? = nil, intended: Bool? = nil) {
        id = UUID(); created = Date(); self.capability = capability; self.title = title
        self.original = original; self.intended = intended; state = .prepared; detail = "Prepared; outcome not yet verified."
    }
}

/// Hold the advisory lock for the lifetime of the mutation owner. A lock file's existence
/// alone never proves ownership; the kernel releases flock on process termination.
public final class OperationJournal {
    private struct Envelope: Codable { let version: Int; let uid: uid_t; var records: [OperationRecord] }
    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AI Switch", isDirectory: true)
    }
    public let directory: URL
    public private(set) var canWrite: Bool
    public private(set) var records: [OperationRecord]
    private let descriptor: Int32
    private let replaceFile: ReplaceFile
    private var file: URL { directory.appendingPathComponent("operations.json") }

    /// How the history file is replaced. Tests inject a failure; the app always uses `DurableFile.replace`.
    public typealias ReplaceFile = @Sendable (URL, Data) throws -> Void
    public static let durableReplace: ReplaceFile = { try DurableFile.replace($0, with: $1) }

    public init(directory: URL = OperationJournal.defaultDirectory, replaceFile: @escaping ReplaceFile = OperationJournal.durableReplace) throws {
        self.directory = directory
        self.replaceFile = replaceFile
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        guard (try directory.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else {
            throw ControlError.message("The recovery directory must not be a symbolic link.")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let fd = open(directory.appendingPathComponent("writer.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ControlError.message("Cannot open the mutation ownership lock.") }
        descriptor = fd
        canWrite = flock(fd, LOCK_EX | LOCK_NB) == 0
        records = []
        let location = directory.appendingPathComponent("operations.json")
        do {
            if FileManager.default.fileExists(atPath: location.path) {
                guard (try location.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else {
                    throw ControlError.message("Recovery file is a symbolic link. No changes are allowed.")
                }
                let envelope = try JSONDecoder().decode(Envelope.self, from: Data(contentsOf: location))
                guard envelope.version == 1, envelope.uid == getuid() else {
                    throw ControlError.message("Recovery history belongs to another user or an unsupported version. Keep it for recovery with the previous app.")
                }
                records = envelope.records
            }
        } catch { close(fd); throw error }
    }

    deinit { close(descriptor) }

    public func append(_ record: OperationRecord) throws {
        try save(records + [record])
    }

    public func update(_ id: UUID, state: OperationRecord.State, detail: String) throws {
        var next = records
        guard let index = next.firstIndex(where: { $0.id == id }) else {
            throw ControlError.message("Recovery record is missing; action stopped.")
        }
        next[index].state = state; next[index].detail = detail; next[index].updated = Date()
        try save(next)
    }

    /// Resolved records expire 30 days after their last recorded outcome, so a long-pending change resolved
    /// today stays in history for the full period.
    public func prune(now: Date = Date(), clearResolved: Bool = false) throws {
        let cutoff = now.addingTimeInterval(-30 * 86_400)
        let retained = records.filter { $0.state.needsRecovery || (!clearResolved && ($0.updated ?? $0.created) >= cutoff) }
        guard retained.count != records.count else { return }
        try save(retained)
    }

    private func save(_ next: [OperationRecord]) throws {
        guard canWrite else { throw ControlError.message("Another AI Switch instance owns changes. This instance is read-only.") }
        do {
            try persist(next)
        } catch {
            // A failed durable write may have replaced the disk file. Never allow a later
            // write from stale in-memory history to erase that uncertain recovery intent.
            canWrite = false
            throw error
        }
    }

    private func persist(_ next: [OperationRecord]) throws {
        let encoded = try JSONEncoder().encode(Envelope(version: 1, uid: getuid(), records: next))
        do {
            try replaceFile(file, encoded)
        } catch DurableFile.Failure.directorySync {
            // The new history is already in place, so memory follows the file; its rename may not survive
            // power loss, so the caller still fails closed.
            records = next
            throw ControlError.message("Recovery directory could not be synchronized.")
        } catch {
            throw ControlError.message("Recovery history could not be saved to disk. \(error.localizedDescription)")
        }
        records = next
    }

    /// Export excludes paths, original setting values, free-form details, and inference content.
    public func redactedExport() throws -> Data {
        struct Entry: Encodable { let date: Date; let capability: String; let state: String }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(records.map { Entry(date: $0.created, capability: $0.capability, state: $0.state.rawValue) })
    }
}

public enum RestorationDecision: Equatable {
    case restore(Bool), alreadyRestored, conflict, unavailable
    public static func evaluate(original: Bool?, applied: Bool?, current: Bool?) -> Self {
        guard let original, let applied, let current else { return .unavailable }
        if current == original { return .alreadyRestored }
        if current == applied { return .restore(original) }
        return .conflict
    }
}
