import Foundation

/// A plugin whose version differs from the one reviewed. `key` is "plugin@marketplace"; nil versions read as unknown.
public struct PluginUpdate: Sendable, Hashable {
    public let key: String
    public let from: String?
    public let to: String?
    /// Reviewed items of this plugin that are gone and not paired with a moved item.
    public let removed: Int
    public init(key: String, from: String?, to: String?, removed: Int = 0) { self.key = key; self.from = from; self.to = to; self.removed = removed }
}

/// When a baseline item was first seen and when its text last changed.
public struct ItemDates: Sendable, Hashable {
    public let firstSeen: Date
    public let lastChanged: Date
    public init(firstSeen: Date, lastChanged: Date) { self.firstSeen = firstSeen; self.lastChanged = lastChanged }
}

public struct HarnessCheckResult: Sendable {
    public let verdicts: [CopyVerdict]
    public let baselineItems: [BaselineItem]
    public let baselineFindings: [BaselineFinding]
    public let flags: [BaselineFlag]
    public let peer: HarnessReport?
    public let checkedAt: Date
    public let problems: [String]
    /// Risk findings on items that are new or changed in this check (every risk on the first capture).
    public let newlyRisky: Int
    /// For each changed item, the copy it changed from, so its text can be compared. In memory only.
    public let changedFrom: [String: BaselineItem]
    /// Plugins whose current version differs from the reviewed one, sorted by key.
    public let pluginUpdates: [PluginUpdate]
    /// Which Claude Code plugins are turned on; `.unread` when settings could not be read.
    public let enablement: PluginEnablement
    /// First-seen and last-changed dates per item id, from the stored baseline plus this check. In memory only.
    public let itemDates: [String: ItemDates]
    /// Each item's flow entries, read once per check (`HarnessFlow.entriesByItem`) and shared by every view of it.
    public let flowEntries: [String: [FlowEntry]]

    public init(verdicts: [CopyVerdict], baselineItems: [BaselineItem], baselineFindings: [BaselineFinding], flags: [BaselineFlag],
                peer: HarnessReport?, checkedAt: Date, problems: [String], newlyRisky: Int, changedFrom: [String: BaselineItem] = [:],
                pluginUpdates: [PluginUpdate] = [], enablement: PluginEnablement = .unread, itemDates: [String: ItemDates] = [:]) {
        self.verdicts = verdicts; self.baselineItems = baselineItems; self.baselineFindings = baselineFindings; self.flags = flags
        self.peer = peer; self.checkedAt = checkedAt; self.problems = problems; self.newlyRisky = newlyRisky; self.changedFrom = changedFrom
        self.pluginUpdates = pluginUpdates; self.enablement = enablement
        self.itemDates = itemDates
        self.flowEntries = HarnessFlow.entriesByItem(baselineItems)
    }
}

/// One harness check: find copies, judge them, capture the baseline, write the shared report. It changes nothing
/// outside AI Switch's own data folder and creates no operation record. Unreadable app data is reported and
/// left in place, never overwritten.
public actor HarnessService {
    let catalogue: HarnessCatalogue
    let home: URL
    let path: String
    let dataDirectory: URL
    let signatures: SignatureReader
    let systemRoot: String
    let peerURL: URL
    let producer: String

    public init(catalogue: HarnessCatalogue, home: URL, path: String, dataDirectory: URL, signatures: SignatureReader,
                systemRoot: String = "/", peerURL: URL = HarnessReport.sonoyaReportURL, producer: String = "AI Switch") {
        self.catalogue = catalogue; self.home = home; self.path = path; self.dataDirectory = dataDirectory
        self.signatures = signatures; self.systemRoot = systemRoot; self.peerURL = peerURL; self.producer = producer
    }

    /// Bin folders a person's shell commonly adds, searched after the app's own PATH, which for an app opened
    /// from the Finder is only the system folders.
    public static func searchPath(processPath: String, home: URL) -> String {
        let extras = [".local/bin", "bin", ".bun/bin", ".cargo/bin", ".grok/bin", ".opencode/bin", ".npm-global/bin"]
            .map { home.appendingPathComponent($0).path } + ["/opt/homebrew/bin", "/usr/local/bin"]
        var seen = Set<String>()
        return (processPath.split(separator: ":").map(String.init) + extras).filter { seen.insert($0).inserted }.joined(separator: ":")
    }

    public func check(online: OnlineVerifier?, persist: Bool, now: Date = Date()) async -> HarnessCheckResult {
        var problems: [String] = []
        let copies = HarnessCopyFinder(catalogue: catalogue, home: home, path: path, systemRoot: systemRoot).find()

        var records: HarnessRecords?
        var recordsUsable = true
        do { records = try HarnessRecords.load(from: dataDirectory) } catch {
            recordsUsable = false
            problems.append("The saved harness records could not be read, so \"unchanged since first seen\" is unavailable. They were left as they are.")
        }

        var onlineResults: [String: OnlineResult] = [:]
        if let online {
            let entries = Dictionary(uniqueKeysWithValues: catalogue.harnesses.map { ($0.id, $0) })
            for copy in copies {
                guard let entry = entries[copy.harnessID], let source = Self.onlineSource(for: copy, entry: entry) else { continue }
                onlineResults[copy.resolvedPath] = await online.verify(copy, source: source)
            }
        }

        let judged = HarnessEvidence.judge(copies: copies, catalogue: catalogue, signatures: signatures, records: records,
                                           online: onlineResults, now: now)
        if persist, recordsUsable, judged.records != (records ?? HarnessRecords()) {
            do { try judged.records.save(to: dataDirectory) } catch { problems.append("The harness records could not be saved.") }
        }

        let captured = BaselineCapture(catalogue: catalogue, home: home).capture()
        let store = BaselineStore(directory: dataDirectory.appendingPathComponent(BaselineStore.folderName))
        var previous: StoredBaseline?
        var baselineUsable = true
        do { previous = try store.load() } catch {
            baselineUsable = false
            problems.append("The saved skills baseline could not be read, so changes can't be listed. It was left as it is.")
        }
        // A folder that couldn't be read keeps its earlier items: unreadable is not the same as removed.
        var items = captured.items
        if let previous, !captured.unreadable.isEmpty {
            let present = Set(items.map(\.id))
            for (id, stored) in previous.items.sorted(by: { $0.key < $1.key }) where !present.contains(id)
                && captured.unreadable.contains(where: { stored.current.placeLabel == $0 || stored.current.placeLabel.hasPrefix($0 + "/") }) {
                items.append(stored.current)
            }
        }

        // Changes are listed against the reviewed baseline, so they stay listed until the person reviews them.
        var reference: [String: ReviewedEntry]?
        var since = "your last review"
        do {
            if let reviewed = try ReviewedBaseline.load(from: dataDirectory) {
                reference = reviewed.items
            } else if baselineUsable {
                let initial = previous.map { ReviewedBaseline(reviewedAt: now, of: $0.items.values.map(\.current)) } ?? ReviewedBaseline(reviewedAt: now, of: items)
                reference = initial.items
                if persist {
                    do { try initial.save(to: dataDirectory) } catch { problems.append("The reviewed skills state could not be saved.") }
                }
            }
        } catch {
            problems.append("The reviewed skills state could not be read, so changes are listed against the last check. It was left as it is.")
            since = "the last check"
            reference = baselineUsable ? previous.map { $0.items.mapValues {
                ReviewedEntry(sha256: $0.current.sha256, name: $0.current.name, origin: $0.current.origin)
            } } : nil
        }
        let findings = BaselineFindings.compare(reference: reference, current: items, since: since)
        let risky = BaselineFindings.newlyRiskyItemIDs(findings).count
        var itemDates = Self.itemDates(previous: previous, current: items, now: now)
        if persist, baselineUsable {
            do {
                try store.save(items, at: now)
                if let saved = try? store.load() {
                    itemDates = Dictionary(uniqueKeysWithValues: items.compactMap { item in
                        saved.items[item.id].map { (item.id, ItemDates(firstSeen: $0.firstSeen, lastChanged: $0.lastChanged)) }
                    })
                }
            } catch { problems.append("The skills baseline could not be saved.") }
        }

        if persist {
            let report = HarnessReport.make(producer: producer, at: now, verdicts: judged.verdicts, items: items, findings: findings)
            do { try HarnessReport.write(report, to: dataDirectory) } catch { problems.append("The shared report could not be written.") }
        }

        return HarnessCheckResult(verdicts: judged.verdicts, baselineItems: items, baselineFindings: findings, flags: captured.flags,
                                  peer: HarnessReport.readPeer(at: peerURL), checkedAt: now, problems: problems, newlyRisky: risky,
                                  changedFrom: Self.changedFrom(findings: findings, reference: reference, previous: previous, current: items),
                                  pluginUpdates: Self.pluginUpdates(reference: reference, current: items, findings: findings),
                                  enablement: PluginEnablement.read(home: home), itemDates: itemDates)
    }

    /// Dates as `BaselineStore.save` would set them, without saving: an item keeps the first-seen date of the stored
    /// item with its id, or of the one it moved from (move keys claimed one to one in sorted id order); its last-changed
    /// date becomes `now` when its text differs from the stored copy.
    static func itemDates(previous: StoredBaseline?, current items: [BaselineItem], now: Date) -> [String: ItemDates] {
        let stored = previous?.items ?? [:]
        let currentIDs = Set(items.map(\.id))
        var movedFrom: [String: [String]] = [:]
        for (id, old) in stored.sorted(by: { $0.key < $1.key }) where !currentIDs.contains(id) {
            if let key = old.current.moveKey { movedFrom[key, default: []].append(id) }
        }
        var dates: [String: ItemDates] = [:]
        for item in items.sorted(by: { $0.id < $1.id }) {
            var match = stored[item.id]
            if match == nil, let key = item.moveKey, let oldID = movedFrom[key]?.first, let old = stored[oldID] {
                movedFrom[key]?.removeFirst()
                match = old
            }
            if let match {
                dates[item.id] = ItemDates(firstSeen: match.firstSeen, lastChanged: match.current.sha256 == item.sha256 ? match.lastChanged : now)
            } else {
                dates[item.id] = ItemDates(firstSeen: now, lastChanged: now)
            }
        }
        return dates
    }

    /// For each changed item, the text it had when reviewed, when the stored history still holds it; else the last
    /// capture. A moved item's finding lists its current id first and its reviewed id last. Before the first save
    /// after the move, the store holds the reviewed id, or, after more than one move since the review, the id of
    /// the last check's version, found by move key; that stored item's history holds the reviewed copy. Move-key
    /// candidates are claimed one to one in sorted id order, as `BaselineStore.save` pairs them.
    static func changedFrom(findings: [BaselineFinding], reference: [String: ReviewedEntry]?, previous: StoredBaseline?,
                            current items: [BaselineItem]) -> [String: BaselineItem] {
        let currentIDs = Set(items.map(\.id))
        var candidates: [String: [StoredItem]] = [:]
        for (id, stored) in (previous?.items ?? [:]).sorted(by: { $0.key < $1.key }) where !currentIDs.contains(id) {
            if let key = stored.current.moveKey { candidates[key, default: []].append(stored) }
        }
        // Claim candidates for every moved item in sorted id order, changed or not, as `BaselineStore.save` does, so an
        // unchanged move never leaves its stored copy for the next item with the same move key.
        var claimed: [String: StoredItem] = [:]
        for item in items.sorted(by: { $0.id < $1.id }) where previous?.items[item.id] == nil {
            guard let key = item.moveKey, let first = candidates[key]?.first else { continue }
            candidates[key]?.removeFirst()
            claimed[item.id] = first
        }
        var changedFrom: [String: BaselineItem] = [:]
        let changed = findings.filter { $0.kind == .changed && !$0.itemIDs.isEmpty }.sorted { $0.itemIDs[0] < $1.itemIDs[0] }
        for finding in changed {
            let id = finding.itemIDs[0], reviewedID = finding.itemIDs[finding.itemIDs.count - 1]
            guard let stored = previous?.items[id] ?? previous?.items[reviewedID] ?? claimed[id] else { continue }
            let copies = [stored.current] + stored.history
            changedFrom[id] = copies.first { $0.sha256 == reference?[reviewedID]?.sha256 } ?? stored.current
        }
        return changedFrom
    }

    /// Plugins present both in the reference and now whose version differs, sorted by key. A reference without
    /// origins (a build 16 reviewed file) lists none.
    static func pluginUpdates(reference: [String: ReviewedEntry]?, current: [BaselineItem], findings: [BaselineFinding] = []) -> [PluginUpdate] {
        guard let reference else { return [] }
        var removed: [String: Int] = [:]
        for finding in findings where finding.kind == .removed {
            for id in finding.itemIDs { if let key = reference[id]?.origin?.key { removed[key, default: 0] += 1 } }
        }
        var before: [String: String?] = [:]
        for (_, entry) in reference.sorted(by: { $0.key < $1.key }) {
            if let origin = entry.origin, before[origin.key] == nil { before[origin.key] = .some(origin.version) }
        }
        var after: [String: String?] = [:]
        for item in current.sorted(by: { $0.id < $1.id }) {
            if let origin = item.origin, after[origin.key] == nil { after[origin.key] = .some(origin.version) }
        }
        return after.keys.sorted().compactMap { key in
            guard let from = before[key], let to = after[key], from != to else { return nil }
            return PluginUpdate(key: key, from: from, to: to, removed: removed[key] ?? 0)
        }
    }

    /// The official source an online check compares a copy with: the one for its install method, else npm or a release.
    static func onlineSource(for copy: HarnessCopy, entry: HarnessEntry) -> OfficialSource? {
        let method = copy.method == .oneOffRunner ? InstallMethod.npmGlobal : copy.method
        return entry.officialSources.first { $0.method == method && [.npm, .githubRelease].contains($0.kind) }
            ?? entry.officialSources.first { $0.kind == .githubRelease && method == .nativeInstaller }
    }

    public static let reviewedFileName = ReviewedBaseline.fileName

    /// Marks the saved baseline as reviewed: its changes stop being listed as new or changed.
    public func markReviewed(now: Date = Date()) throws {
        let store = BaselineStore(directory: dataDirectory.appendingPathComponent(BaselineStore.folderName))
        let items = try store.load()?.items.values.map(\.current) ?? []
        try ReviewedBaseline(reviewedAt: now, of: items).save(to: dataDirectory)
    }

    /// Clears the first-seen records; the next check starts them again.
    public func resetRecords() throws {
        let url = dataDirectory.appendingPathComponent(HarnessRecords.fileName)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
