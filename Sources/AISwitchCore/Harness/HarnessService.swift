import Foundation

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

    public init(verdicts: [CopyVerdict], baselineItems: [BaselineItem], baselineFindings: [BaselineFinding], flags: [BaselineFlag],
                peer: HarnessReport?, checkedAt: Date, problems: [String], newlyRisky: Int, changedFrom: [String: BaselineItem] = [:]) {
        self.verdicts = verdicts; self.baselineItems = baselineItems; self.baselineFindings = baselineFindings; self.flags = flags
        self.peer = peer; self.checkedAt = checkedAt; self.problems = problems; self.newlyRisky = newlyRisky; self.changedFrom = changedFrom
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
        var since = "you last reviewed them"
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
            reference = baselineUsable ? previous.map { $0.items.mapValues { ReviewedEntry(sha256: $0.current.sha256, name: $0.current.name) } } : nil
        }
        let findings = BaselineFindings.compare(reference: reference, current: items, since: since)
        let touched = Set(findings.filter { $0.kind == .new || $0.kind == .changed }.flatMap(\.itemIDs))
        let risky = Set(findings.filter { $0.kind == .looksRisky }.compactMap(\.itemIDs.first).filter(touched.contains)).count
        if persist, baselineUsable {
            do { try store.save(items, at: now) } catch { problems.append("The skills baseline could not be saved.") }
        }

        if persist {
            let report = HarnessReport.make(producer: producer, at: now, verdicts: judged.verdicts, items: items, findings: findings)
            do { try HarnessReport.write(report, to: dataDirectory) } catch { problems.append("The shared report could not be written.") }
        }

        // The text a changed item had when reviewed, when the stored history still holds it; else the last capture.
        var changedFrom: [String: BaselineItem] = [:]
        for id in findings.filter({ $0.kind == .changed }).flatMap(\.itemIDs) {
            guard let stored = previous?.items[id] else { continue }
            let copies = [stored.current] + stored.history
            changedFrom[id] = copies.first { $0.sha256 == reference?[id]?.sha256 } ?? stored.current
        }
        return HarnessCheckResult(verdicts: judged.verdicts, baselineItems: items, baselineFindings: findings, flags: captured.flags,
                                  peer: HarnessReport.readPeer(at: peerURL), checkedAt: now, problems: problems, newlyRisky: risky,
                                  changedFrom: changedFrom)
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
