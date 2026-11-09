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
        let findings = BaselineFindings.compare(previous: baselineUsable ? previous : nil, current: captured.items)
        let touched = Set(findings.filter { $0.kind == .new || $0.kind == .changed }.flatMap(\.itemIDs))
        let risky = findings.filter { $0.kind == .looksRisky && (previous == nil || touched.contains($0.itemIDs.first ?? "")) }.count
        if persist, baselineUsable {
            do { try store.save(captured.items, at: now) } catch { problems.append("The skills baseline could not be saved.") }
        }

        if persist {
            let report = HarnessReport.make(producer: producer, at: now, verdicts: judged.verdicts, items: captured.items, findings: findings)
            do { try HarnessReport.write(report, to: dataDirectory) } catch { problems.append("The shared report could not be written.") }
        }

        var changedFrom: [String: BaselineItem] = [:]
        for id in findings.filter({ $0.kind == .changed }).flatMap(\.itemIDs) { changedFrom[id] = previous?.items[id]?.current }
        return HarnessCheckResult(verdicts: judged.verdicts, baselineItems: captured.items, baselineFindings: findings, flags: captured.flags,
                                  peer: HarnessReport.readPeer(at: peerURL), checkedAt: now, problems: problems, newlyRisky: risky,
                                  changedFrom: changedFrom)
    }

    /// The official source an online check compares a copy with: the one for its install method, else npm or a release.
    static func onlineSource(for copy: HarnessCopy, entry: HarnessEntry) -> OfficialSource? {
        let method = copy.method == .oneOffRunner ? InstallMethod.npmGlobal : copy.method
        return entry.officialSources.first { $0.method == method && [.npm, .githubRelease].contains($0.kind) }
            ?? entry.officialSources.first { $0.kind == .githubRelease && method == .nativeInstaller }
    }

    /// Clears the first-seen records; the next check starts them again.
    public func resetRecords() throws {
        let url = dataDirectory.appendingPathComponent(HarnessRecords.fileName)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
