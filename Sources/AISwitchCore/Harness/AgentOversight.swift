import Darwin
import Foundation

// Apps screen: catalogued commands and per-agent oversight
// (docs/superpowers/specs/2026-11-29-apps-integrations-oversight.md).
//
// Nothing here runs a program, sends a request or reads file contents. Commands are text for the pasteboard; the
// watcher opens catalogued state files for event notification only (`O_EVTONLY`), and the readings themselves still
// come from `RoutingSnapshot.read` and `AccountSnapshot.read`.

// MARK: - Catalogued commands

/// A command the person may run themselves. AI Switch only copies it to the pasteboard.
public struct AgentCommand: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// Typed in a terminal.
        case shell
        /// Typed inside the agent's own session (a slash command, for example).
        case inAgent
    }

    public let id: String
    public let label: String
    public let command: String
    public let kind: Kind
    /// One plain sentence: what the command is for, in the publisher's terms.
    public let purpose: String
    /// A `localServers` id the command needs running (for example `ollama`); nil when none.
    public let requiresServer: String?
    /// The publisher page that documents the command. Without an `https` source the command is never shown.
    public let sourceURL: String?
    /// When the source was read (`YYYY-MM-DD`), as recorded in docs/THIRD_PARTY_FACTS.md.
    public let sourceRead: String?

    public init(id: String, label: String, command: String, kind: Kind, purpose: String, requiresServer: String?,
                sourceURL: String?, sourceRead: String?) {
        self.id = id; self.label = label; self.command = command; self.kind = kind; self.purpose = purpose
        self.requiresServer = requiresServer; self.sourceURL = sourceURL; self.sourceRead = sourceRead
    }

    /// Shown only with an `https` source that names a host, and only as one non-empty line without control characters,
    /// so a pasted command can't carry a second, hidden line.
    public var isSourced: Bool {
        guard let text = sourceURL, let url = URL(string: text), url.scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        guard !command.trimmingCharacters(in: .whitespaces).isEmpty,
              !command.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return false }
        return true
    }

    /// The source's host, for the caption under a command.
    public var sourceHost: String? { sourceURL.flatMap { URL(string: $0)?.host } }
}

extension HarnessEntry {
    /// The commands the Apps screen shows, in catalogue order. Unsourced candidates stay hidden.
    public var sourcedCommands: [AgentCommand] { (commands ?? []).filter(\.isSourced) }
}

// MARK: - Oversight choices

/// Which agents the person oversees. Off by default; ids not in the catalogue are dropped when read.
public struct OversightChoices: Equatable, Sendable {
    public private(set) var overseen: Set<String>
    private let known: Set<String>

    public init(stored: [String]?, known: Set<String>) {
        self.known = known
        overseen = Set(stored ?? []).intersection(known)
    }

    public mutating func set(_ id: String, on: Bool) {
        guard known.contains(id) else { return }
        if on { overseen.insert(id) } else { overseen.remove(id) }
    }

    /// What app preferences keep: sorted catalogue ids.
    public var encoded: [String] { overseen.sorted() }
}

// MARK: - What is watched

public enum OversightWatchPlan {
    /// One agent's catalogued state files: its account cache, then its route settings files, `~` expanded. Never a
    /// credential file (the catalogue lists none here) and never an install or extension folder.
    public static func paths(for entry: HarnessEntry, home: URL) -> [String] {
        let raw = [entry.accountState?.path].compactMap { $0 } + (entry.routeSettings ?? []).map(\.path)
        var out: [String] = []
        for path in raw.map({ AccountSnapshot.expand($0, home: home) }) where !out.contains(path) { out.append(path) }
        return out
    }

    /// True when the file is also one of the agent's hooks/MCP or instruction baseline sources, so a change to it can
    /// change the integrity and baseline findings.
    public static func affectsIntegrity(path: String, entry: HarnessEntry, home: URL) -> Bool {
        entry.extensionSources.contains { source in
            (source.kind == .settingsHooksAndMCP || source.kind == .instructions)
                && AccountSnapshot.expand(source.path, home: home) == path
        }
    }
}

// MARK: - ~/.claude.json digest gate

/// Claude Code rewrites `~/.claude.json` while it runs (account state, history), and the same file holds its user-scope
/// MCP servers, so it stays an integrity source. A change to it counts only when its hooks and MCP entries
/// (`hooks`, `mcpServers`, `projects.*.mcpServers`, as the baseline keeps them, redacted) differ from the last
/// counted read. The first change after launch counts and sets that point; a file that can't be read, parsed or is over
/// the size limit always counts. Other sources count on any change (eng review R17/D28).
public struct IntegrityDigestGate: Sendable {
    private var last: [String: String] = [:]

    public init() {}

    public static func isGated(path: String, home: URL) -> Bool {
        path == home.appendingPathComponent(".claude.json").path
    }

    /// A digest of the redacted hooks and MCP entries; nil when the file can't be read or parsed. Reads through
    /// `BoundedFile`; the content never leaves this function. Call it off the main actor.
    public static func digest(path: String) -> String? {
        guard case .success(let data) = BoundedFile.read(path, cap: RouteReader.settingsCap),
              (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { return nil }
        return BaselineItem.digest(SettingsExtractor.extractJSON(data) ?? "")
    }

    /// Drops the comparison point, so the next readable content counts.
    public mutating func forget(path: String) { last[path] = nil }

    /// Whether this change counts; a counted digest becomes the comparison point.
    public mutating func counts(path: String, digest: String?) -> Bool {
        // An unreadable file forgets the comparison point, so the next readable content counts even if it matches.
        guard let digest else { last[path] = nil; return true }
        defer { last[path] = digest }
        return last[path] != digest
    }
}

// MARK: - Debounce

/// Coalesces bursts of file changes into one action: it fires after `quiet` seconds without a change, never later
/// than `maxDelay` after the first pending change (so a file rewritten constantly still refreshes), and never sooner
/// than `minInterval` after the previous firing. Pure: the caller supplies the clock.
public struct ChangeDebouncer: Sendable, Equatable {
    public let quiet: TimeInterval
    public let maxDelay: TimeInterval
    public let minInterval: TimeInterval
    private var firstPending: Date?
    private var lastEvent: Date?
    private var lastFired: Date?

    public init(quiet: TimeInterval, maxDelay: TimeInterval, minInterval: TimeInterval) {
        self.quiet = quiet; self.maxDelay = maxDelay; self.minInterval = minInterval
    }

    /// Readings: 2 s of quiet, at most 10 s late, at most once per 15 s. Conservative, not measured.
    public static let readings = ChangeDebouncer(quiet: 2, maxDelay: 10, minInterval: 15)
    /// Integrity re-check (a full harness check): at most once per 15 minutes.
    public static let integrity = ChangeDebouncer(quiet: 5, maxDelay: 60, minInterval: 15 * 60)

    public mutating func note(_ now: Date) {
        if firstPending == nil { firstPending = now }
        lastEvent = now
    }

    /// When the pending change should fire; nil when nothing is pending.
    public var dueDate: Date? {
        guard let firstPending, let lastEvent else { return nil }
        let settled = min(lastEvent.addingTimeInterval(quiet), firstPending.addingTimeInterval(maxDelay))
        guard let lastFired else { return settled }
        return max(settled, lastFired.addingTimeInterval(minInterval))
    }

    /// Fires (and clears the pending change) when due.
    public mutating func fireIfDue(_ now: Date) -> Bool {
        guard isDue(now) else { return false }
        markFired(now)
        return true
    }

    public func isDue(_ now: Date) -> Bool { dueDate.map { now >= $0 } ?? false }

    /// Clears the pending change and records the firing. A caller whose action didn't start leaves the change pending.
    public mutating func markFired(_ now: Date) { firstPending = nil; lastEvent = nil; lastFired = now }

    /// Drops a pending change; the last firing time is kept.
    public mutating func reset() { firstPending = nil; lastEvent = nil }
}

// MARK: - Watcher

public enum WatchState: Sendable, Equatable {
    /// The file is open for change events.
    case watching
    /// The file doesn't exist; its folder is watched (not recursively) until it appears.
    case waitingForFile
    /// A symbolic link, not a regular file, or a missing folder: not watched. Readings still come at each check.
    case notWatchable
}

/// Something that reports changes to a fixed list of files. The app injects a fake in tests.
public protocol StateWatching: AnyObject, Sendable {
    func start()
    func stop()
    /// Each watched path's state, for the card's caption.
    var states: [String: WatchState] { get }
}

/// Watches catalogued state files with kqueue vnode sources. Each file is opened `O_EVTONLY | O_NOFOLLOW` (event
/// notification only, never read; symlinks refused). After a delete or rename, such as an atomic rewrite, it re-arms
/// on whatever file then has the path. Bounded to `maxPaths` files.
public final class StateFileWatcher: StateWatching, @unchecked Sendable {
    public static let maxPaths = 16
    public let paths: [String]
    private let onChange: @Sendable (String) -> Void
    private let onStatesChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "ch.habitusnet.aiswitch.oversight-watcher")
    private let queueKey = DispatchSpecificKey<Bool>()
    private var sources: [String: DispatchSourceFileSystemObject] = [:]
    /// While a file is watched, its folder too: moving the folder aside sends the file itself no event.
    private var folderSources: [String: DispatchSourceFileSystemObject] = [:]
    private var currentStates: [String: WatchState] = [:]
    private var running = false
    /// A missing folder is watched through its nearest existing ancestor, never above this one.
    private let ceiling: String

    /// `onStatesChange` is called on the watcher's queue whenever a path's `WatchState` changes (eng review R14).
    public init(paths: [String], ceiling: String = NSHomeDirectory(), onChange: @escaping @Sendable (String) -> Void,
                onStatesChange: @escaping @Sendable () -> Void = {}) {
        var unique: [String] = []
        for path in paths where !unique.contains(path) { unique.append(path) }
        self.paths = Array(unique.prefix(Self.maxPaths))
        self.ceiling = (ceiling as NSString).standardizingPath
        self.onChange = onChange
        self.onStatesChange = onStatesChange
        queue.setSpecific(key: queueKey, value: true)
    }

    deinit {
        // Never `sync` onto our own queue: the last reference can drop inside an event handler.
        (Array(sources.values) + Array(folderSources.values)).forEach { $0.cancel() }
    }

    public var states: [String: WatchState] { onQueue { currentStates } }

    public func start() {
        onQueue {
            guard !running else { return }
            running = true
            for path in paths { arm(path) }
        }
    }

    public func stop() {
        onQueue {
            running = false
            (Array(sources.values) + Array(folderSources.values)).forEach { $0.cancel() }
            sources = [:]
            folderSources = [:]
        }
    }

    private func onQueue<T>(_ work: () -> T) -> T {
        DispatchQueue.getSpecific(key: queueKey) == true ? work() : queue.sync(execute: work)
    }

    /// On `queue`.
    private func setState(_ path: String, _ state: WatchState) {
        guard currentStates[path] != state else { return }
        currentStates[path] = state
        onStatesChange()
    }

    /// On `queue`.
    private func arm(_ path: String) {
        disarm(path)
        // O_NONBLOCK: opening a FIFO with no writer must not block the queue (the main actor reads `states` through it).
        let fd = open(path, O_EVTONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd >= 0 {
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                close(fd); setState(path, .notWatchable); return
            }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename], queue: queue)
            source.setEventHandler { [weak self, weak source] in
                guard let self, let source, self.running else { return }
                let events = source.data
                self.onChange(path)
                if events.contains(.delete) || events.contains(.rename) { self.rearmSoon(path) }
            }
            source.setCancelHandler { close(fd) }
            sources[path] = source
            watchFolder(of: path)
            setState(path, .watching)
            source.resume()
            return
        }
        guard errno == ENOENT else { setState(path, .notWatchable); return }
        // The file's folder, or while that is missing its nearest existing ancestor within the ceiling (eng review R10).
        var folder = (path as NSString).deletingLastPathComponent
        var dfd = open(folder, O_EVTONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        while dfd < 0, errno == ENOENT {
            let up = (folder as NSString).deletingLastPathComponent
            guard up != folder, up == ceiling || up.hasPrefix(ceiling + "/") else { break }
            folder = up
            dfd = open(folder, O_EVTONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        }
        guard dfd >= 0 else { setState(path, .notWatchable); return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: dfd, eventMask: [.write, .delete, .rename], queue: queue)
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source, self.running else { return }
            // The watched folder itself went away or moved: look again shortly from what is there then.
            if source.data.contains(.delete) || source.data.contains(.rename) { return self.rearmSoon(path) }
            self.arm(path)
            if self.currentStates[path] == .watching { self.onChange(path) }
        }
        source.setCancelHandler { close(dfd) }
        sources[path] = source
        setState(path, .waitingForFile)
        source.resume()
    }

    /// On `queue`.
    private func disarm(_ path: String) {
        sources.removeValue(forKey: path)?.cancel()
        folderSources.removeValue(forKey: path)?.cancel()
    }

    /// On `queue`. If the watched file's folder is renamed or removed, the file watch would stay on the old file, so
    /// look again from what is there then.
    private func watchFolder(of path: String) {
        let dfd = open((path as NSString).deletingLastPathComponent, O_EVTONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        guard dfd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: dfd, eventMask: [.delete, .rename], queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            // The file went away with its folder: a change, as when the file itself is removed.
            self.onChange(path)
            self.rearmSoon(path)
        }
        source.setCancelHandler { close(dfd) }
        folderSources[path] = source
        source.resume()
    }

    /// A writer that replaces the file may not have put the new one in place yet; look again shortly.
    private func rearmSoon(_ path: String) {
        disarm(path)
        setState(path, .waitingForFile)
        queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.running else { return }
            self.arm(path)
            // A file already back in place is reported, as when the folder watch sees it appear.
            if self.currentStates[path] == .watching { self.onChange(path) }
        }
    }
}
