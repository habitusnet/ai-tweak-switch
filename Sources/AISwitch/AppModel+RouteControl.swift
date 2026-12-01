import AISwitchCore
import Darwin
import Foundation

/// Where routing control reads and writes. The live one uses the real home folder, the bundled catalogue and libproc;
/// tests inject a temporary home and fake sockets.
struct RouteControlEnvironment: Sendable {
    let home: URL
    let catalogue: HarnessCatalogue
    let sockets: any SocketSource
    let uid: uid_t

    static var live: RouteControlEnvironment {
        RouteControlEnvironment(home: FileManager.default.homeDirectoryForCurrentUser, catalogue: HarnessPresentation.catalogue,
                                sockets: LibprocSocketSource(), uid: getuid())
    }
}

/// Routing control R3 (docs/superpowers/specs/2026-11-29-routing-control-and-servers.md): point one harness's catalogued
/// user-scope base-URL key at an observed local server, as a journaled, restorable edit of that one key.
extension AppModel {
    /// The one setting routing control may edit: user scope, with a catalogued API.
    static func editableRouteSetting(_ entry: HarnessEntry) -> RouteSetting? {
        entry.routeSettings?.first { $0.scope == .user && $0.api != nil }
    }

    /// Route edits still awaiting restore or dismissal.
    var routeRecords: [OperationRecord] {
        records.filter { $0.capability == RouteEditRecord.capability && $0.routeEdit != nil && $0.state.needsRecovery }
    }

    func pendingRouteRecord(for harnessID: String) -> OperationRecord? {
        routeRecords.last { $0.routeEdit?.harnessID == harnessID }
    }

    /// Observed servers this harness could be pointed at, from the last routing snapshot.
    func routeTargets(for entry: HarnessEntry) -> [RouteTarget] {
        guard let setting = Self.editableRouteSetting(entry) else { return [] }
        let servers = routeControl?.catalogue.localServers ?? HarnessPresentation.catalogue.localServers ?? []
        return RouteTarget.targets(for: setting, servers: servers, scan: routing.servers)
    }

    /// True when a managed settings file sets (or might set) the endpoint: it takes precedence over the user file.
    func managedSetsEndpoint(_ entry: HarnessEntry) -> Bool {
        guard case .readings(let readings)? = routing.harnessRoutes[entry.id] else { return false }
        return readings.contains { $0.scope == .managed }
    }

    /// The refusals the file check can't see, read now: a pending change for this tool, then the managed files (off the
    /// main actor). Shared by Use Local Server and a plan's endpoint step, before any record (eng review R3/D21).
    func liveRouteBlockedReason(_ entry: HarnessEntry) async -> String? {
        if pendingRouteRecord(for: entry.id) != nil { return "Restore or dismiss the recorded endpoint change first." }
        guard let environment = routeControl else { return "AI Switch can't change this tool's endpoint." }
        let settings = entry.routeSettings ?? [], home = environment.home
        if await Task.detached(operation: { RouteEditor.managedSetsEndpoint(settings, home: home) }).value {
            return "Managed settings set the endpoint, so a change to your settings wouldn't apply."
        }
        return nil
    }

    func routeControlDisabledReason(for entry: HarnessEntry) -> String? {
        if let reason = mutationDisabledReason { return reason }
        guard routeControl != nil, Self.editableRouteSetting(entry) != nil else { return "AI Switch can't change this tool's endpoint." }
        guard routing.takenAt != .distantPast else { return "Local model servers haven't been checked yet." }
        if pendingRouteRecord(for: entry.id) != nil { return "Restore or dismiss the recorded endpoint change first." }
        if managedSetsEndpoint(entry) { return "Managed settings set the endpoint, so a change to your settings wouldn't apply." }
        if routeTargets(for: entry).isEmpty { return "No recognized local server with a compatible API is listening." }
        return nil
    }

    func useLocalServer(_ target: RouteTarget, for entry: HarnessEntry) {
        guard routeControlDisabledReason(for: entry) == nil, let environment = routeControl,
              let setting = Self.editableRouteSetting(entry), routeTargets(for: entry).contains(target) else { return }
        let path = RouteEditor.expandedPath(setting, home: environment.home)
        let servers = environment.catalogue.localServers ?? []
        let settings = entry.routeSettings ?? []
        let label = entry.label
        message = "Checking and recording \(label)'s current endpoint…"
        runMutation { [self] in
            if let reason = await liveRouteBlockedReason(entry) {
                pendingSeverity = .warning; message = "\(label)'s endpoint wasn't changed. \(reason)"; return
            }
            let checked = await Task.detached { () -> Result<RouteInspection, RouteEditError> in
                guard target.stillListening(servers: servers, sockets: environment.sockets) else { return .failure(.targetNotListening) }
                return RouteEditor.inspect(path: path, keyPath: setting.keyPath, uid: environment.uid)
            }.value
            let inspection: RouteInspection
            switch checked {
            case .failure(let error):
                pendingSeverity = .warning; message = "\(label)'s endpoint wasn't changed. \(error.message)"; return
            case .success(let value): inspection = value
            }
            guard inspection.current != target.url else { message = "\(label)'s endpoint already points at \(target.serverName)."; return }

            var record = OperationRecord(capability: RouteEditRecord.capability, title: "\(label) endpoint: \(target.serverName)")
            record.routeEdit = RouteEditRecord(harnessID: entry.id, file: setting.path, keyPath: setting.keyPath,
                                               original: inspection.current, applied: target.url, createdDepth: inspection.createdDepth)
            do { try await begin(record) } catch { pendingSeverity = .failure; message = error.localizedDescription; return }

            let outcome = await Task.detached {
                RouteEditor.write(path: path, keyPath: setting.keyPath, expected: inspection.current, value: target.url,
                                  expectedCreatedDepth: .some(inspection.createdDepth), uid: environment.uid,
                                  stillAllowed: { target.stillAllowed(servers: servers, sockets: environment.sockets) {
                                      RouteEditor.managedSetsEndpoint(settings, home: environment.home) } })
            }.value
            switch outcome {
            case .written:
                pendingSeverity = .success
                message = "\(label)'s endpoint now reads \(target.url) (readback verified). Whether \(label) works with \(target.serverName), and when running sessions pick this up, isn't verified. Restore Original is available in History."
                await finish(record, state: .applied, detail: message)
            case .refused(let error):
                pendingSeverity = .warning; message = "No change was made. \(error.message)"
                await finish(record, state: .failed, detail: message)
            case .uncertain(let error):
                pendingSeverity = .failure; message = "The settings file was replaced, but \(error.message.lowercasedFirst) Review \(setting.path)."
                await finish(record, state: .needsReview, detail: message)
            }
            requestRoutingSnapshot()
        }
    }

    /// Writes the original back only while the key still holds what AI Switch wrote (`RouteRestoration`). The file is
    /// found through the catalogue, never from the record's text alone.
    func restoreRoute(_ stale: OperationRecord) {
        guard canAct, let record = routeRecords.first(where: { $0.id == stale.id }), let edit = record.routeEdit else { return }
        guard let environment = routeControl,
              let setting = environment.catalogue.harnesses.first(where: { $0.id == edit.harnessID })?.routeSettings?
                .first(where: { $0.scope == .user && $0.path == edit.file && $0.keyPath == edit.keyPath }) else {
            pendingSeverity = .warning
            message = "This endpoint change can no longer be restored automatically, because AI Switch no longer recognizes that setting. Review \(edit.file) yourself; nothing was changed."
            return
        }
        let path = RouteEditor.expandedPath(setting, home: environment.home)
        message = "Checking the current endpoint before restoring…"
        runMutation { [self] in
            let (decision, outcome) = await Task.detached { () -> (RouteRestoration, RouteWriteOutcome?) in
                let decision = RouteRestoration.evaluate(original: edit.original, applied: edit.applied,
                                                         current: RouteEditor.readCurrent(path: path, keyPath: edit.keyPath, uid: environment.uid))
                guard decision == .restore else { return (decision, nil) }
                return (decision, RouteEditor.write(path: path, keyPath: edit.keyPath, expected: edit.applied, value: edit.original,
                                                    removeCreatedFrom: edit.createdDepth, uid: environment.uid))
            }.value
            switch (decision, outcome) {
            case (.alreadyRestored, _):
                pendingSeverity = .success; message = "The endpoint already reads its original value. Nothing was written."
                await finish(record, state: .restored, detail: message)
            case (.restore, .written?):
                pendingSeverity = .success; message = "Original endpoint restored and read back."
                await finish(record, state: .restored, detail: message)
            case (.restore, .uncertain(let error)?):
                pendingSeverity = .failure; message = "The settings file was replaced, but \(error.message.lowercasedFirst) Review \(edit.file)."
                await finish(record, state: .needsReview, detail: message)
            case (.restore, .refused(let error)?):
                pendingSeverity = .warning; message = "Cannot safely restore the endpoint. Nothing was changed. \(error.message)"
                await finish(record, state: .conflict, detail: message)
            case (.unavailable(let error), _):
                pendingSeverity = .warning
                message = "Cannot read the endpoint to restore it. Nothing was changed. \(error.message) Review \(edit.file)."
                await finish(record, state: .conflict, detail: message)
            default:
                pendingSeverity = .warning
                message = "The endpoint no longer reads what AI Switch wrote. Nothing was changed. Review \(edit.file)."
                await finish(record, state: .conflict, detail: message)
            }
            requestRoutingSnapshot()
        }
    }

    /// Dismisses a recorded route edit without touching the file.
    func keepCurrentRoute(_ stale: OperationRecord) {
        guard canAct, let record = routeRecords.first(where: { $0.id == stale.id }) else { return }
        runMutation { [self] in
            pendingSeverity = .success; message = "Kept the current endpoint. No setting was changed."
            await finish(record, state: .completed, detail: "User kept the current endpoint and dismissed restoration. No setting was changed.")
        }
    }
}

/// Wording for routing control, kept apart from the views so it can be tested.
enum RouteControlPresentation {
    static let documentationNote = "from documentation, not yet checked on this Mac"

    static func targetTitle(_ target: RouteTarget) -> String {
        "\(target.serverName) · \(target.url)" + (target.documentationOnly ? " (\(documentationNote))" : "")
    }

    /// "~/.claude/settings.json · env.ANTHROPIC_BASE_URL: not set → http://127.0.0.1:1234"
    static func change(_ edit: RouteEditRecord) -> String {
        "\(edit.file) · \(edit.keyPath): \(edit.original ?? "not set") → \(edit.applied)"
    }

    static func confirmation(_ target: RouteTarget, setting: RouteSetting, harness: String) -> String {
        var text = "AI Switch records the current value, then sets \(setting.keyPath) in \(setting.path) to \(target.url). "
            + "No other setting changes. Readback verifies the file, not \(harness)'s behavior, and AI Switch doesn't check that "
            + "\(target.serverName) can serve \(harness). Restore Original is available here and in History."
        if target.documentationOnly { text += " \(target.serverName) is recognized \(documentationNote)." }
        return text
    }

    static let caption = "Changes one setting, recorded so it can be restored. AI Switch never starts the tool or a model server."
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
