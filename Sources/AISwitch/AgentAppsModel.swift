import AISwitchCore
import AppKit
import Combine
import Foundation

/// Per-agent oversight for the Apps pane (docs/superpowers/specs/2026-11-29-apps-integrations-oversight.md).
///
/// While an agent is overseen and was found by the last check, its catalogued state files are watched; a change
/// re-reads the routing and account snapshots (debounced), and a change to a file that is also a hooks/MCP baseline
/// source runs a harness check at most once per 15 minutes. Off, nothing is watched. Choices live in app preferences;
/// readings stay ephemeral, as before.
@MainActor
final class OversightController: ObservableObject {
    /// Paths, a change callback, and a callback for when any path's watch state changes.
    typealias MakeWatcher = @Sendable ([String], @escaping @Sendable (String) -> Void, @escaping @Sendable () -> Void) -> any StateWatching

    static let defaultsKey = "harnessOversight"

    /// The live watcher. Tests inject a fake; an isolated model (`automaticMonitoring: false`) gets none.
    static let liveWatcher: MakeWatcher = { paths, onChange, onStates in
        StateFileWatcher(paths: paths, onChange: onChange, onStatesChange: onStates)
    }

    @Published private(set) var choices: OversightChoices
    /// When a watched file of each agent last changed, this run only.
    @Published private(set) var lastChange: [String: Date] = [:]
    @Published private(set) var found: Set<String> = []
    /// Bumped when a watcher's states change, so the card caption redraws (eng review R14).
    @Published private(set) var watchRevision = 0

    var readingsDebouncer = ChangeDebouncer.readings
    var integrityDebouncer = ChangeDebouncer.integrity
    /// Which agents each pending change came from. A drain fires only while its set isn't empty, so an agent turned off
    /// (or no longer found) drops its queued re-checks (eng review R4/D22).
    private var pendingReadings: Set<String> = []
    private var pendingIntegrity: Set<String> = []
    /// The drains whose action is running now (a harness check, say). Their pending set is empty while it runs, so
    /// ending empty drains must leave them alone, or turning Oversee on or off would cancel a check already started.
    private var firing: Set<PartialKeyPath<OversightController>> = []
    private var integrityGate = IntegrityDigestGate()
    /// The newest digest read started for each gated path; an older read finishing later is dropped.
    private var digestRequests: [String: Int] = [:]
    /// Reads the gated file's digest off the main actor. Tests inject a reader with controlled timing.
    var readDigest: @Sendable (String) async -> String? = { path in
        await Task.detached { IntegrityDigestGate.digest(path: path) }.value
    }
    var onReadingsDue: (() -> Void)?
    /// Runs the harness check; returns false when it didn't start (one is already running, or AI Switch is quitting).
    /// The change then stays pending and is retried after `integrityRetryDelay` (eng review R13/D27).
    var onIntegrityDue: (() async -> Bool)?
    var integrityRetryDelay: Duration = .seconds(2)

    private let defaults: UserDefaults
    private let catalogue: HarnessCatalogue
    private let home: URL
    private let makeWatcher: MakeWatcher?
    private let now: () -> Date
    private var watchers: [String: any StateWatching] = [:]
    private var readingsTask: Task<Void, Never>?
    private var integrityTask: Task<Void, Never>?
    private var subscription: AnyCancellable?
    /// Set by `stopAll` while AI Switch quits: late change callbacks, digest reads and check results start nothing
    /// until `resume` (a quit that didn't finish).
    private(set) var suspended = false

    init(defaults: UserDefaults, catalogue: HarnessCatalogue = HarnessPresentation.catalogue,
         home: URL = FileManager.default.homeDirectoryForCurrentUser, makeWatcher: MakeWatcher?, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults; self.catalogue = catalogue; self.home = home; self.makeWatcher = makeWatcher; self.now = now
        choices = OversightChoices(stored: defaults.stringArray(forKey: Self.defaultsKey), known: Set(catalogue.harnesses.map(\.id)))
    }

    /// False in an isolated model: toggles still persist, but no file is ever opened.
    var watchesFiles: Bool { makeWatcher != nil }

    func isOverseen(_ id: String) -> Bool { choices.overseen.contains(id) }
    /// Overseen and found by the last check: only then is anything watched.
    func isActive(_ id: String) -> Bool { isOverseen(id) && found.contains(id) }

    func watchStates(_ id: String) -> [String: WatchState] { watchers[id]?.states ?? [:] }

    func set(_ id: String, on: Bool) {
        choices.set(id, on: on)
        defaults.set(choices.encoded, forKey: Self.defaultsKey)
        reconcile()
        // Turning it on brings the readings up to date at once.
        if on, !suspended, isActive(id) { onReadingsDue?() }
    }

    /// Follows each harness check's installed copies.
    func follow(_ results: Published<HarnessCheckResult?>.Publisher) {
        subscription = results.sink { [weak self] result in
            guard let self else { return }
            self.updateFound(AgentAppsPresentation.installedIDs(result?.verdicts ?? []))
        }
    }

    func updateFound(_ ids: Set<String>) {
        guard ids != found else { return }
        found = ids
        reconcile()
    }

    /// Stops every watcher, drops every pending change, and keeps it that way until `resume`. Called when AI Switch quits.
    func stopAll() {
        suspended = true
        for id in watchers.keys { forgetDigests(of: id) }
        watchers.values.forEach { $0.stop() }
        watchers = [:]
        pendingReadings = []; pendingIntegrity = []
        cancelEmptyDrains(evenWhileFiring: true)
    }

    /// Watches again after `stopAll`, for a quit that didn't finish.
    func resume() {
        guard suspended else { return }
        suspended = false
        reconcile()
    }

    /// True while a reading or integrity re-check is waiting to fire.
    var isDraining: Bool { readingsTask != nil || integrityTask != nil }

    /// Ends a drain whose pending set is empty and drops its timing, keeping the last firing time. A drain whose action
    /// is running ends by itself when the action returns with nothing pending; only quitting cancels it.
    private func cancelEmptyDrains(evenWhileFiring: Bool = false) {
        if pendingReadings.isEmpty, evenWhileFiring || !firing.contains(\OversightController.pendingReadings) {
            readingsTask?.cancel(); readingsTask = nil; readingsDebouncer.reset()
        }
        if pendingIntegrity.isEmpty, evenWhileFiring || !firing.contains(\OversightController.pendingIntegrity) {
            integrityTask?.cancel(); integrityTask = nil; integrityDebouncer.reset()
        }
    }

    private func reconcile() {
        let wanted = choices.overseen.intersection(found)
        for (id, watcher) in watchers where !wanted.contains(id) {
            forgetDigests(of: id)
            watcher.stop()
            watchers[id] = nil
        }
        pendingReadings.formIntersection(wanted); pendingIntegrity.formIntersection(wanted)
        cancelEmptyDrains()
        guard !suspended, let makeWatcher else { return }
        for entry in catalogue.harnesses where wanted.contains(entry.id) && watchers[entry.id] == nil {
            let paths = OversightWatchPlan.paths(for: entry, home: home)
            guard !paths.isEmpty else { continue }
            let id = entry.id
            let watcher = makeWatcher(paths, { [weak self] path in
                Task { @MainActor in self?.changed(harnessID: id, path: path) }
            }, { [weak self] in
                Task { @MainActor in self?.watchRevision += 1 }
            })
            watchers[id] = watcher
            watcher.start()
        }
    }

    /// A watcher that stops may have dropped a queued check, so its gated files start over: the next read counts, and
    /// a read still in flight is superseded.
    private func forgetDigests(of id: String) {
        guard let entry = catalogue.harnesses.first(where: { $0.id == id }) else { return }
        for path in OversightWatchPlan.paths(for: entry, home: home) where IntegrityDigestGate.isGated(path: path, home: home) {
            integrityGate.forget(path: path)
            digestRequests[path, default: 0] += 1
        }
    }

    func changed(harnessID: String, path: String) {
        guard !suspended, isActive(harnessID), let entry = catalogue.harnesses.first(where: { $0.id == harnessID }) else { return }
        let time = now()
        lastChange[harnessID] = time
        readingsDebouncer.note(time); pendingReadings.insert(harnessID)
        if readingsTask == nil {
            readingsTask = Task { [weak self] in
                await self?.drain(\.readingsDebouncer, pending: \.pendingReadings) { $0.onReadingsDue?(); return true }
                if !Task.isCancelled { self?.readingsTask = nil }
            }
        }
        guard OversightWatchPlan.affectsIntegrity(path: path, entry: entry, home: home) else { return }
        guard IntegrityDigestGate.isGated(path: path, home: home) else { return noteIntegrity(harnessID) }
        let request = (digestRequests[path] ?? 0) + 1
        digestRequests[path] = request
        let readDigest = readDigest
        Task { [weak self] in
            let digest = await readDigest(path)
            // A newer read of the same file supersedes this one, whichever finishes first.
            guard let self, self.digestRequests[path] == request, !self.suspended, self.isActive(harnessID),
                  self.integrityGate.counts(path: path, digest: digest) else { return }
            self.noteIntegrity(harnessID)
        }
    }

    private func noteIntegrity(_ harnessID: String) {
        integrityDebouncer.note(now()); pendingIntegrity.insert(harnessID)
        if integrityTask == nil {
            integrityTask = Task { [weak self] in
                await self?.drain(\.integrityDebouncer, pending: \.pendingIntegrity) { await $0.onIntegrityDue?() ?? true }
                if !Task.isCancelled { self?.integrityTask = nil }
            }
        }
    }

    /// Sleeps until the debouncer is due, fires once for every agent pending, and ends when nothing is pending. When
    /// `fire` reports that nothing started, the change stays pending and is tried again after `integrityRetryDelay`.
    private func drain(_ debouncer: ReferenceWritableKeyPath<OversightController, ChangeDebouncer>,
                       pending: ReferenceWritableKeyPath<OversightController, Set<String>>,
                       fire: (OversightController) async -> Bool) async {
        while !Task.isCancelled, !self[keyPath: pending].isEmpty, let due = self[keyPath: debouncer].dueDate {
            let wait = due.timeIntervalSince(now())
            if wait > 0 {
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            }
            guard !Task.isCancelled, !self[keyPath: pending].isEmpty, self[keyPath: debouncer].isDue(now()) else { continue }
            // Cleared before firing: a change noted while the action runs stays pending for the next round.
            let served = self[keyPath: pending], time = now()
            self[keyPath: pending] = []
            let before = self[keyPath: debouncer]
            self[keyPath: debouncer].markFired(time)
            firing.insert(pending)
            let started = await fire(self)
            firing.remove(pending)
            if started { continue }
            // Nothing started. A refusal returns before its first suspension, so nothing was noted meanwhile: undo the
            // firing (the minimum interval must not count it), keep the agents still overseen, and retry after a pause.
            guard !Task.isCancelled else { return }
            self[keyPath: debouncer] = before
            self[keyPath: pending] = served.intersection(choices.overseen.intersection(found))
            cancelEmptyDrains()
            do { try await Task.sleep(for: integrityRetryDelay) } catch { return }
        }
    }
}

/// What the Apps pane shows, kept apart from the view so it can be tested.
enum AgentAppsPresentation {
    struct Card: Identifiable {
        let entry: HarnessEntry
        /// Why a not-found card is dimmed; nil for a found agent.
        let note: String?
        let integrity: Integrity?
        var id: String { entry.id }
    }

    struct Integrity: Equatable {
        let text: String
        let symbol: String
        let failed: Bool
    }

    /// Harnesses with an installed copy; a one-off runner trace is evidence of a past run, not an installation.
    static func installedIDs(_ verdicts: [CopyVerdict]) -> Set<String> {
        Set(verdicts.filter { !$0.copy.oneOffTrace }.map(\.copy.harnessID))
    }

    /// Catalogue order. Before the first check nothing is listed as found or missing.
    static func cards(_ result: HarnessCheckResult?, catalogue: HarnessCatalogue) -> (found: [Card], notFound: [Card]) {
        guard let result else { return ([], []) }
        let installed = installedIDs(result.verdicts)
        let traced = Set(result.verdicts.filter(\.copy.oneOffTrace).map(\.copy.harnessID))
        var found: [Card] = [], notFound: [Card] = []
        for entry in catalogue.harnesses {
            if installed.contains(entry.id) {
                let copies = result.verdicts.filter { $0.copy.harnessID == entry.id && !$0.copy.oneOffTrace }
                found.append(Card(entry: entry, note: nil, integrity: integrity(copies)))
            } else {
                notFound.append(Card(entry: entry, note: traced.contains(entry.id) ? "Only a one-off run trace was found"
                                                                                  : "Not found in the places AI Switch looks", integrity: nil))
            }
        }
        return (found, notFound)
    }

    /// The weakest evidence level among the agent's copies ("Failed" outranks everything), with the copy count.
    static func integrity(_ copies: [CopyVerdict]) -> Integrity? {
        guard let weakest = copies.map(\.level).min() else { return nil }
        let count = copies.count > 1 ? " · \(copies.count) copies" : ""
        return Integrity(text: HarnessEvidence.label(weakest) + count, symbol: HarnessPresentation.symbol(weakest), failed: weakest == .failed)
    }

    static func serverNote(_ command: AgentCommand, catalogue: HarnessCatalogue) -> String? {
        guard let id = command.requiresServer else { return nil }
        return "Needs " + ((catalogue.localServers ?? []).first { $0.id == id }?.label ?? id)
    }

    static func sourceCaption(_ command: AgentCommand) -> String {
        let read = command.sourceRead.map { ", read \($0)" } ?? ""
        return "Source: \(command.sourceHost ?? "unknown")\(read). AI Switch doesn't run it."
    }

    static func kindLabel(_ command: AgentCommand) -> String {
        command.kind == .shell ? "In Terminal" : "Inside the agent"
    }

    /// The only action: put the command on the pasteboard. An unsourced command is never copied.
    @discardableResult
    static func copy(_ command: AgentCommand, to pasteboard: NSPasteboard = .general) -> Bool {
        guard command.isSourced else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(command.command, forType: .string)
    }

    /// "Watching 2 files" plus any that can't be watched, for an active card.
    static func watchCaption(_ states: [String: WatchState]) -> String? {
        guard !states.isEmpty else { return nil }
        let watching = states.values.filter { $0 == .watching }.count
        let waiting = states.values.filter { $0 == .waitingForFile }.count
        let notWatched = states.values.filter { $0 == .notWatchable }.count
        var parts = ["Watching \(watching) \(watching == 1 ? "file" : "files") for changes"]
        if waiting > 0 { parts.append("\(waiting) not there yet") }
        if notWatched > 0 { parts.append("\(notWatched) can't be watched and \(notWatched == 1 ? "is" : "are") read at each check") }
        return parts.joined(separator: " · ")
    }
}
