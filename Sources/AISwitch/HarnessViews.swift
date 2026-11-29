import AISwitchCore
import SwiftUI

/// What the Harnesses section shows, kept apart from the views so it can be tested.
enum HarnessPresentation {
    static let catalogue: HarnessCatalogue = (try? HarnessCatalogue.bundled()) ?? HarnessCatalogue(version: 0, oneOffRunnerRoots: [], harnesses: [])

    struct Row: Identifiable {
        let verdict: CopyVerdict
        let peerLine: String?
        let fixSteps: [String]
        var id: String { "\(verdict.copy.harnessID)|\(verdict.copy.originalPath)" }
    }

    struct Group: Identifiable {
        let id: String
        let label: String
        let rows: [Row]
        let entry: HarnessEntry
    }

    /// Copies grouped by harness in catalogue order; within a harness, search-path order first, then copies found
    /// only in known places. A tool with routing or account readings but no copy found keeps its group (J1, DR10).
    static func groups(_ verdicts: [CopyVerdict], catalogue: HarnessCatalogue, peer: HarnessReport?,
                       routing: RoutingSnapshot = .empty, accounts: AccountSnapshot = .empty) -> [Group] {
        let byHarness = Dictionary(grouping: verdicts, by: \.copy.harnessID)
        let report = HarnessReport.make(producer: "AI Switch", at: Date(), verdicts: verdicts, items: [], findings: [])
        return catalogue.harnesses.compactMap { entry in
            let copies = byHarness[entry.id] ?? []
            guard !copies.isEmpty || hasReadings(entry.id, routing: routing, accounts: accounts) else { return nil }
            let sorted = copies.sorted { ($0.copy.pathRank ?? Int.max, $0.copy.placeLabel) < ($1.copy.pathRank ?? Int.max, $1.copy.placeLabel) }
            let rows = sorted.map { verdict in
                let own = report.copies.first { $0.harnessID == verdict.copy.harnessID && $0.placeLabel == verdict.copy.placeLabel }
                return Row(verdict: verdict, peerLine: own.flatMap { HarnessReport.peerLine(for: $0, peer: peer) },
                           fixSteps: HarnessEvidence.fixSteps(for: verdict, entry: entry))
            }
            return Group(id: entry.id, label: entry.label, rows: rows, entry: entry)
        }
    }

    /// Something was found for the tool: an endpoint set in a settings file, or its account cache. "None set" and
    /// a missing account file don't keep a group for a tool that isn't installed.
    static func hasReadings(_ id: String, routing: RoutingSnapshot, accounts: AccountSnapshot) -> Bool {
        if case .readings? = routing.harnessRoutes[id] { return true }
        switch accounts.harnesses[id] {
        case .read?, .unreadable?: return true
        default: return false
        }
    }

    static func onlineConfirmation(catalogue: HarnessCatalogue) -> String {
        "Online checks compare coding agents with their publishers' own release records. These hosts are contacted, and each sees only what is listed, never a path or file contents:\n\n"
            + OnlineVerifier.disclosure(for: catalogue).map { "• \($0)" }.joined(separator: "\n")
    }

    static func symbol(_ level: EvidenceLevel) -> String {
        switch level {
        case .verifiedByPublisher: return "checkmark.seal"
        case .unchangedSinceFirstSeen: return "equal.circle"
        case .unverified: return "questionmark.circle"
        case .failed: return "xmark.octagon"
        }
    }

    static func methodLabel(_ method: InstallMethod) -> String {
        switch method {
        case .homebrew: return "Homebrew"
        case .npmGlobal: return "npm"
        case .applications: return "Applications folder"
        case .nativeInstaller: return "Publisher's installer"
        case .versionManager: return "Version manager"
        case .agentOrchestrator: return "Agent Orchestrator"
        case .pythonTool: return "uv or pipx"
        case .oneOffRunner: return "One-off run cache"
        case .unknown: return "Unrecognized place"
        }
    }

    struct FoldedFindings { let title: String; let findings: [BaselineFinding] }

    /// What needs reading leads: new, changed and removed items, then pattern matches. Duplicates and name
    /// conflicts, which a plugin cache produces in bulk, fold into one collapsed line each.
    static func baselineSections(_ findings: [BaselineFinding]) -> (lead: [BaselineFinding], folded: [FoldedFindings]) {
        let leadOrder: [BaselineFindingKind] = [.new, .changed, .removed, .looksRisky]
        let lead = leadOrder.flatMap { kind in findings.filter { $0.kind == kind } }
        let folded = [(BaselineFindingKind.duplicate, "Installed in more than one place"), (.sameNameDifferentContent, "Same name, different content")]
            .compactMap { kind, title -> FoldedFindings? in
                let matching = findings.filter { $0.kind == kind }
                return matching.isEmpty ? nil : FoldedFindings(title: "\(title) (\(matching.count))", findings: matching)
            }
        return (lead, folded)
    }

    // MARK: Copies | Skills & agents

    /// Copies that need a look: failed, or shadowed by a less-proven copy.
    static func copiesAttention(_ result: HarnessCheckResult?) -> Int {
        result?.verdicts.filter { $0.level == .failed || $0.findings.contains { $0.kind == .shadowing } }.count ?? 0
    }

    /// Items new, changed or removed since the last review, summed over the coding agents' flow maps.
    static func skillsAttention(_ result: HarnessCheckResult?) -> Int {
        guard let result else { return 0 }
        return flowHarnesses(result).reduce(0) { $0 + attentionCount(result, harnessID: $1) }
    }

    /// The agents the picker offers: those with items, and those whose items were all removed since the review.
    static func flowHarnesses(_ result: HarnessCheckResult) -> [String] {
        HarnessFlow.harnesses(in: result.baselineItems, findings: result.baselineFindings)
    }

    /// One agent's `HarnessFlow.attentionCount`, without building its map.
    static func attentionCount(_ result: HarnessCheckResult, harnessID: String) -> Int {
        HarnessFlow.attentionIDs(harnessID: harnessID, items: result.baselineItems, findings: result.baselineFindings).count
    }

    /// The agent the map opens on before one is chosen: the first with something to look at, else the first.
    static func landingHarness(_ result: HarnessCheckResult) -> String? {
        let ids = flowHarnesses(result)
        return ids.first { attentionCount(result, harnessID: $0) > 0 } ?? ids.first
    }

    /// A finding's symbol, shown with its sentence. Duplicates and name conflicts aren't changes, so they get their own.
    static func findingSymbol(_ kind: BaselineFindingKind) -> String {
        switch kind {
        case .looksRisky: return FlowStatus.worthReading.symbol
        case .new, .changed: return FlowStatus.newOrChanged.symbol
        case .removed: return FlowStatus.removed.symbol
        case .duplicate: return "doc.on.doc"
        case .sameNameDifferentContent: return "tag"
        }
    }

    /// The counts behind `skillsAttention`: a moved item's reviewed id is the same item, so only current ids count
    /// as new or changed; removed ids are counted as listed.
    static func summaryLine(_ result: HarnessCheckResult) -> String {
        let current = Set(result.baselineItems.map(\.id))
        func ids(_ kind: BaselineFindingKind) -> Set<String> {
            Set(result.baselineFindings.filter { $0.kind == kind }.flatMap(\.itemIDs))
        }
        let new = ids(.new).intersection(current)
        let changed = ids(.changed).intersection(current).subtracting(new)
        let line = summaryLine(items: result.baselineItems.count, harnesses: HarnessFlow.harnesses(in: result.baselineItems).count,
                               new: new.count, changed: changed.count, removed: ids(.removed).count)
        // With nothing captured, "Nothing needs a look" would hide sources that couldn't be read.
        guard result.baselineItems.isEmpty, !result.flags.isEmpty else { return line }
        return line.replacingOccurrences(of: " Nothing needs a look.", with: "") + " Some places couldn't be read; they're listed under Not read."
    }

    static func summaryLine(items: Int, harnesses: Int, new: Int, changed: Int, removed: Int) -> String {
        let head = "\(items) \(items == 1 ? "item" : "items") in \(harnesses) coding \(harnesses == 1 ? "agent" : "agents")."
        let n = new + changed + removed
        guard n > 0 else { return head + " Nothing needs a look." }
        let parts = [(new, "new"), (changed, "changed"), (removed, "removed")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return head + " \(n) \(n == 1 ? "needs" : "need") a look: \(parts.joined(separator: ", "))."
    }

    enum FlowLayout: Equatable { case fourColumns, threeColumns, list }

    /// Four columns from 760 points of content, three (Source named in the panel) from 560, the List below.
    static func layout(forContentWidth width: CGFloat) -> FlowLayout {
        width >= 760 ? .fourColumns : width >= 560 ? .threeColumns : .list
    }

    static let iconForRole: [EntryRole: String] = [
        .instructions: "doc.text", .skill: "sparkles", .agent: "person.crop.circle", .command: "command",
        .hook: "bolt", .mcpServer: "server.rack", .settings: "gearshape",
    ]

    static func kindLabel(_ kind: ExtensionKind) -> String {
        switch kind {
        case .skill: return "Skill"
        case .agent: return "Agent"
        case .command: return "Command"
        case .plugin: return "Plugin"
        case .settingsHooksAndMCP: return "Hooks and MCP servers"
        case .instructions: return "Instructions"
        }
    }
}

/// The Harnesses section (Advanced): a Copies | Skills & agents switch. Copies shows the copies found and when checks
/// run; Skills & agents shows the flow map (`HarnessFlowView`).
struct HarnessesView: View {
    @ObservedObject var model: AppModel
    @State private var confirmingReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            top
            switch model.harnessPane {
            case .copies:
                if let result = model.harness {
                    copies(result)
                    Divider()
                } else {
                    notChecked
                    // Readings show from the on-appear snapshot before the first full check (DR10, J1).
                    if !groups(nil).isEmpty {
                        copies(nil)
                        Divider()
                    }
                }
                status
            case .skills:
                if let result = model.harness { HarnessFlowView(model: model, result: result) } else { notChecked }
            case .apps:
                if model.harness != nil { AgentAppsView(model: model, oversight: model.oversight) } else { notChecked }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { model.sectionAppeared(.harnesses) }
        .confirmationDialog("Clear the first-seen records?", isPresented: $confirmingReset) {
            Button("Clear Records", role: .destructive) { model.resetHarnessRecords() }
        } message: {
            Text("Copies without publisher proof read as Unverified again until the next check records them. Nothing else changes.")
        }
    }

    private var notChecked: some View {
        ContentUnavailableView {
            Label(model.harnessChecking ? "Checking coding agents…" : "Not checked yet", systemImage: "checkmark.shield")
        } description: {
            Text("A check looks for coding agents on this Mac and compares each with its publisher's proof. Nothing is run or changed.")
        }
    }

    // MARK: Top

    /// The pane switch, with the last check and Check Now on the same line; they stack when the line is too narrow.
    private var top: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                paneSwitch.fixedSize()
                Spacer(minLength: 12)
                checkControls
            }
            VStack(alignment: .leading, spacing: 12) {
                paneSwitch.fixedSize()
                HStack(spacing: 12) { checkControls }
            }
        }
    }

    private var paneSwitch: some View {
        Picker("Harnesses pane", selection: $model.harnessPane) {
            ForEach(HarnessPane.allCases) { pane in
                let n = pane == .copies ? HarnessPresentation.copiesAttention(model.harness)
                    : pane == .skills ? model.harnessSkillsAttention : 0
                Text(n > 0 ? "\(pane.rawValue) (\(n))" : pane.rawValue).tag(pane)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder private var checkControls: some View {
        Text(model.harness.map { "Last check " + $0.checkedAt.formatted(date: .abbreviated, time: .shortened) } ?? "Not checked yet")
            .font(.caption).foregroundStyle(.secondary)
        Button(model.harnessChecking ? "Checking…" : "Check Now") { Task { await model.checkHarnesses() } }
            .disabled(because: model.harnessChecking ? "A check is already running." : nil)
            .help(model.harnessChecking ? "A check is already running." : ReadingPresentation.checkNowHelp)
    }

    // MARK: Copies

    private func groups(_ result: HarnessCheckResult?) -> [HarnessPresentation.Group] {
        HarnessPresentation.groups(result?.verdicts ?? [], catalogue: HarnessPresentation.catalogue, peer: result?.peer,
                                   routing: model.routing, accounts: model.accounts)
    }

    @ViewBuilder private func copies(_ result: HarnessCheckResult?) -> some View {
        // Redraws once a minute so ages and passed resets update without rereading (accounts D13).
        TimelineView(.periodic(from: .now, by: 60)) { context in
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Copies").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if model.routingReading || model.accountsReading { ProgressView().controlSize(.small) }
                Text(model.routingReading || model.accountsReading ? "Checking…"
                     : ReadingPresentation.checkedCaption(model.harnessReadingsCheckedAt, now: context.date))
                    .font(.caption).foregroundStyle(.secondary)
            }
            let groups = groups(result)
            if groups.isEmpty {
                Text("No catalogued coding agent was found in the places AI Switch looks.").foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.label).font(.headline).accessibilityAddTraits(.isHeader)
                    if let summary = model.harnessImpactSummaries[group.entry.id] {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(summary.line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button("Skills & agents") { model.showSkills(for: group.entry.id) }
                                .buttonStyle(.link).font(.caption)
                                .accessibilityHint("Opens Skills & agents on \(group.label)")
                        }
                    }
                    ToolSummaryView(model: model, entry: group.entry, now: context.date)
                    if result == nil {
                        Text("Copies not checked yet").font(.callout).foregroundStyle(.secondary)
                    } else if group.rows.isEmpty {
                        Text("No installed copy found").font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(group.rows) { row in copyRow(row) }
                }
            }
            Text("\"First on the search path\" means first in the folders AI Switch searches; your shell's aliases and project settings can differ.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        }
    }

    private func copyRow(_ row: HarnessPresentation.Row) -> some View {
        let verdict = row.verdict
        let copy = verdict.copy
        let facts = [copy.version.map { "Version \($0)" } ?? "Version unknown",
                     HarnessPresentation.methodLabel(copy.method) + (copy.method == .unknown ? "" : " (inferred from its place)"),
                     copy.pathRank == 0 ? "first on the search path" : nil].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(copy.placeLabel).font(.body.monospaced()).textSelection(.enabled)
                Spacer(minLength: 12)
                Label(HarnessEvidence.label(verdict.level), systemImage: HarnessPresentation.symbol(verdict.level))
                    .foregroundStyle(verdict.level == .failed ? Color.red : verdict.level == .verifiedByPublisher ? Color.primary : Color.secondary)
            }
            Text(facts.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
            ForEach(verdict.evidence, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            if let peer = row.peerLine { Text(peer).font(.caption).foregroundStyle(.secondary) }
            ForEach(verdict.findings, id: \.self) { finding in
                Label(finding.detail, systemImage: "exclamationmark.triangle").font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if !row.fixSteps.isEmpty {
                DisclosureGroup("How to fix") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(row.fixSteps.enumerated()), id: \.offset) { index, step in
                            Text("\(index + 1). \(step)").fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }.padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    // MARK: Status

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            EvidenceValue(label: "Online checks", value: model.harnessOnlineChecks ? "On" : "Off (change in Settings)")
            Text("Checks run when AI Switch opens and every six hours while it stays open. A copy that runs once between checks can go unseen.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(model.harness?.problems ?? [], id: \.self) { Label($0, systemImage: "exclamationmark.circle").font(.callout) }
            Button("Clear Records…") { confirmingReset = true }
                .disabled(because: model.canWrite ? nil : "Recovery storage isn't writable, so records can't be changed.")
        }
    }
}

/// One baseline finding with its kind and place, and "Show changes" for a changed item.
struct HarnessFindingRow: View {
    let finding: BaselineFinding
    let items: [String: BaselineItem]
    let result: HarnessCheckResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(finding.detail, systemImage: HarnessPresentation.findingSymbol(finding.kind))
                .fixedSize(horizontal: false, vertical: true)
            if let item = finding.itemIDs.first.flatMap({ items[$0] }) {
                Text("\(HarnessPresentation.kindLabel(item.kind)) · \(item.placeLabel)\(item.linkTargetLabel.map { " → \($0)" } ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                if finding.kind == .changed, let before = result.changedFrom[item.id] {
                    DisclosureGroup("Show changes") { HarnessDiffView(before: before, after: item) }
                }
            }
        }
    }
}

/// A line diff of an item against the copy it changed from.
struct HarnessDiffView: View {
    let before: BaselineItem
    let after: BaselineItem

    var body: some View {
        let paths = Set(before.files.map(\.relativePath) + after.files.map(\.relativePath)).sorted()
        VStack(alignment: .leading, spacing: 8) {
            ForEach(paths, id: \.self) { path in
                let old = before.files.first { $0.relativePath == path }?.text ?? ""
                let new = after.files.first { $0.relativePath == path }?.text ?? ""
                if old != new {
                    Text(path).font(.caption.weight(.semibold))
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(BaselineFindings.diff(old, new).enumerated()), id: \.offset) { _, line in
                            switch line {
                            case .same(let text): Text("  " + text).foregroundStyle(.secondary)
                            case .added(let text): Text("+ " + text).foregroundStyle(.green)
                            case .removed(let text): Text("− " + text).foregroundStyle(.red)
                            }
                        }
                    }
                    .font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }.padding(.top, 4)
    }
}

/// Settings: the one owner of the online-checks choice, which names its hosts before it turns on.
struct HarnessOnlinePreferences: View {
    @ObservedObject var model: AppModel
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Check coding agents against publisher records online", isOn: Binding(
                get: { model.harnessOnlineChecks },
                set: { on in if on { confirming = true } else { model.harnessOnlineChecks = false } }))
            Text("Off by default. Without it, checks use Apple code signatures and AI Switch's own records, and nothing leaves this Mac.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .alert("Turn on online checks?", isPresented: $confirming) {
            Button("Turn On") { model.harnessOnlineChecks = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(HarnessPresentation.onlineConfirmation(catalogue: HarnessPresentation.catalogue))
        }
    }
}
