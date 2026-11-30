import Foundation

public struct JournalSnapshot: Sendable {
    public let revision: UInt64
    public let canWrite: Bool
    public let records: [OperationRecord]
}

/// Owns the process lock and all journal I/O on a serial executor, off the UI actor.
/// Methods don't suspend while persisting: intent, mutation results, and cleanup stay ordered.
public actor JournalService {
    private let directory: URL
    private let replaceFile: OperationJournal.ReplaceFile
    private var store: OperationJournal?
    private var revision: UInt64 = 0

    public init(directory: URL = OperationJournal.defaultDirectory, replaceFile: @escaping OperationJournal.ReplaceFile = OperationJournal.durableReplace) {
        self.directory = directory; self.replaceFile = replaceFile
    }

    public func open(now: Date = Date()) throws -> JournalSnapshot {
        guard store == nil else { return snapshot() }
        revision += 1
        store = try OperationJournal(directory: directory, replaceFile: replaceFile)
        if let store, store.canWrite {
            // Siri and route edits stay restorable across launches: their restore re-reads the current value first.
            for record in store.records where record.state.needsRecovery && record.capability != "siri.preference"
                && record.capability != RouteEditRecord.capability {
                try store.update(record.id, state: .failed,
                    detail: "Interrupted operation; its outcome was not recorded. The previous app process's power assertions and inference ended. Partial downloads may remain. No action was replayed.")
            }
            try store.prune(now: now)
        }
        return snapshot()
    }

    public func snapshot() -> JournalSnapshot {
        JournalSnapshot(revision: revision, canWrite: store?.canWrite == true, records: store?.records ?? [])
    }

    public func append(_ record: OperationRecord) throws -> JournalSnapshot {
        revision += 1
        try requireStore().append(record)
        return snapshot()
    }

    public func update(_ id: UUID, state: OperationRecord.State, detail: String) throws -> JournalSnapshot {
        revision += 1
        try requireStore().update(id, state: state, detail: detail)
        return snapshot()
    }

    public func prune(now: Date = Date(), clearResolved: Bool = false) throws -> JournalSnapshot {
        revision += 1
        try requireStore().prune(now: now, clearResolved: clearResolved)
        return snapshot()
    }

    public func redactedExport() throws -> Data { try requireStore().redactedExport() }

    private func requireStore() throws -> OperationJournal {
        guard let store else { throw ControlError.message("Recovery history is unavailable. No new changes are allowed.") }
        return store
    }
}

/// Cleanup of in-memory app-owned work doesn't depend on writable disk history.
public struct ActionAvailability: Equatable, Sendable {
    public let canWrite: Bool
    public let busy: Bool
    public let quitting: Bool
    public init(canWrite: Bool, busy: Bool, quitting: Bool) {
        self.canWrite = canWrite; self.busy = busy; self.quitting = quitting
    }
    public var canMutate: Bool { canWrite && !busy && !quitting }
    public var canRelease: Bool { !busy && !quitting }
}
