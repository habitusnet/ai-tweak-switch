import AISwitchCore
import SwiftUI

/// Skills & agents: one coding agent's captured items as Source → Plugin → Gives → When it acts, with a detail
/// panel for the selected node and a List view. AI Switch only reads; it never edits, turns off, removes or runs an item.
struct HarnessFlowView: View {
    @ObservedObject var model: AppModel
    let result: HarnessCheckResult
    @State private var chosenHarness: String?
    @State private var filter: FlowFilter = .needsAttention
    @State private var search = ""
    @State private var showList = false
    @State private var sort: ListSort = .grouped
    @State private var selection: String?
    @State private var expanded: Set<String> = []
    @State private var width: CGFloat = 809
    @State private var cache = FlowCache()

    /// The last built flow, context and List outline, and the landing agent. A reference held in state, so filling
    /// it while drawing changes no state. Every build uses the entries the check read once (`flowEntries`).
    private final class FlowCache {
        struct Key: Equatable { let checkedAt: Date; let harnessID: String; let filter: FlowFilter; let search: String; let sort: ListSort }
        var key: Key?
        var flow: HarnessFlow?
        var context: HarnessPresentation.FlowContext?
        var contextKey: (Date, String)?
        var outline: [HarnessPresentation.OutlineRow]?
        var outlineKey: Key?
        var harnesses: (checkedAt: Date, ids: [String], landing: String?)?
    }

    /// Rebuilt only when the check, the agent, the filter or the search changes.
    private func flow(for id: String) -> HarnessFlow {
        let key = FlowCache.Key(checkedAt: result.checkedAt, harnessID: id, filter: filter, search: search, sort: .grouped)
        if cache.key == key, let flow = cache.flow { return flow }
        let flow = HarnessFlow.build(harnessID: id, items: result.baselineItems, findings: result.baselineFindings,
                                     enablement: result.enablement, updates: result.pluginUpdates, filter: filter, search: search,
                                     entries: result.flowEntries)
        cache.key = key; cache.flow = flow
        return flow
    }

    private func context(for id: String) -> HarnessPresentation.FlowContext {
        if let context = cache.context, let key = cache.contextKey, key == (result.checkedAt, id) { return context }
        let context = HarnessPresentation.FlowContext(result, harnessID: id)
        cache.context = context; cache.contextKey = (result.checkedAt, id)
        return context
    }

    private func outline(for id: String) -> [HarnessPresentation.OutlineRow] {
        let key = FlowCache.Key(checkedAt: result.checkedAt, harnessID: id, filter: filter, search: search, sort: sort)
        if cache.outlineKey == key, let outline = cache.outline { return outline }
        let outline = HarnessPresentation.outline(result, harnessID: id, filter: filter, search: search, sort: sort, context: context(for: id))
        cache.outlineKey = key; cache.outline = outline
        return outline
    }

    /// Agents with items or removed items, and the one to open on: computed once per check.
    private var agents: (ids: [String], landing: String?) {
        if let cached = cache.harnesses, cached.checkedAt == result.checkedAt { return (cached.ids, cached.landing) }
        let ids = HarnessPresentation.flowHarnesses(result), landing = HarnessPresentation.landingHarness(result)
        cache.harnesses = (result.checkedAt, ids, landing)
        return (ids, landing)
    }
    private var harnesses: [String] { agents.ids }
    /// The agent chosen this session, else the first with something to look at, else the first.
    private var harnessID: String? { chosenHarness.flatMap { harnesses.contains($0) ? $0 : nil } ?? agents.landing }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            summary
            if let id = harnessID {
                let flow = flow(for: id)
                let context = context(for: id)
                let layout = HarnessPresentation.layout(forContentWidth: width)
                controls(flow, layout: layout)
                if let summary = model.harnessImpactSummaries[id] {
                    Text(summary.line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !result.enablement.readable, result.baselineItems.contains(where: { $0.harnessID == id && $0.origin != nil }) {
                    Text("Whether each plugin is turned on couldn't be read.").font(.caption).foregroundStyle(.secondary)
                }
                emptyState(flow)
                if showList || layout == .list {
                    HarnessFlowList(rows: outline(for: id), context: context, result: result)
                } else {
                    map(flow, layout: layout, harnessID: id)
                    detail(flow, context: context, layout: layout)
                }
                underMap(flow, harnessID: id)
            } else {
                // No agent has items, but sources that couldn't be read still need saying.
                notRead
            }
            Text("A \"worth reading\" flag means a pattern matched, not that the item is harmful. AI Switch never edits, disables or removes a skill or agent.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // A selection or an open fold from another filter or search would point at nodes no longer drawn.
        .onChange(of: filter) { clearSelection() }
        .onChange(of: search) { clearSelection() }
        .onChange(of: sort) { clearSelection() }
        .onAppear(perform: applyFocus)
        .onChange(of: model.harnessFocus) { applyFocus() }
    }

    private func applyFocus() {
        guard let focus = model.harnessFocus else { return }
        chosenHarness = focus; clearSelection()
        model.harnessFocus = nil
    }

    private func clearSelection() { selection = nil; expanded = [] }

    // MARK: Summary and controls

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(HarnessPresentation.summaryLine(result)).fixedSize(horizontal: false, vertical: true)
            if result.baselineFindings.contains(where: { [.new, .changed, .removed].contains($0.kind) }) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("New, changed and removed items stay listed until you mark them as reviewed.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button("Mark as Reviewed") { Task { await model.markHarnessesReviewed() } }
                        .disabled(because: model.canWrite ? (model.harnessChecking ? "A check is already running." : nil)
                                                          : "Recovery storage isn't writable, so the review can't be saved.")
                }
            }
        }
    }

    private func controls(_ flow: HarnessFlow, layout: HarnessPresentation.FlowLayout) -> some View {
        let harnessPicker = Picker("Coding agent", selection: Binding(get: { harnessID ?? "" }, set: { id in
            chosenHarness = id; clearSelection()
        })) {
            ForEach(harnesses, id: \.self) { Text(HarnessPresentation.harnessLabel($0)).tag($0) }
        }
        .labelsHidden().fixedSize()
        let filterPicker = Picker("Show", selection: $filter) {
            Text("Needs attention · \(flow.attentionCount)").tag(FlowFilter.needsAttention)
            Text("Worth reading · \(flow.worthReadingCount)").tag(FlowFilter.worthReading)
            Text("All · \(flow.itemCount)").tag(FlowFilter.all)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        let searchField = TextField("Search items", text: $search)
            .textFieldStyle(.roundedBorder).frame(minWidth: 120, maxWidth: 220)
        let viewPicker = Picker("View as", selection: Binding(get: { showList || layout == .list }, set: { showList = $0 })) {
            Text("Map").tag(false)
            Text("List").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        .disabled(because: layout == .list ? "The window is too narrow for the map, so the List shows." : nil)
        let listing = showList || layout == .list
        let sortMenu = Menu(HarnessPresentation.sortLabel(sort)) {
            Button("Grouped") { sort = .grouped }
            ForEach(HarnessPresentation.effectOrder, id: \.self) { effect in
                Button(HarnessPresentation.effectName(effect)) { sort = HarnessPresentation.sortAfterPicking(effect, from: sort) }
            }
        }
        .fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { harnessPicker; filterPicker; searchField; Spacer(minLength: 0); if listing { sortMenu }; viewPicker }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) { harnessPicker; filterPicker }
                HStack(spacing: 12) { searchField; if listing { sortMenu }; viewPicker }
            }
        }
    }

    /// Search with no match, or a filter with nothing to keep. The second keeps the count nodes on the map.
    @ViewBuilder private func emptyState(_ flow: HarnessFlow) -> some View {
        let drawn = FlowColumn.allCases.flatMap { flow.columns[$0] ?? [] }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if drawn.isEmpty, !query.isEmpty {
            Text("No item matches “\(query)”.").foregroundStyle(.secondary)
        } else if filter != .all, !drawn.isEmpty, drawn.allSatisfy({ !$0.foldedNodes.isEmpty }) {
            Text(nothingKept(flow)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The full sentence only when it is true for this agent; otherwise the part the filter is about.
    private func nothingKept(_ flow: HarnessFlow) -> String {
        let prefix = flow.harnessID + "|"
        if !result.baselineFindings.contains(where: { $0.itemIDs.contains { $0.hasPrefix(prefix) } }) {
            return "Nothing changed, nothing is duplicated, and no pattern rule matched."
        }
        return filter == .worthReading ? "No pattern rule matched." : "Nothing changed since your last review."
    }

    // MARK: Map

    private func columns(for layout: HarnessPresentation.FlowLayout) -> [FlowColumn] {
        layout == .fourColumns ? FlowColumn.allCases : [.plugin, .gives, .when]
    }

    private func heading(_ column: FlowColumn, harnessID: String) -> String {
        switch column {
        case .source: return "Source"
        case .plugin: return "Plugin"
        case .gives: return "Gives \(HarnessPresentation.harnessLabel(harnessID))"
        case .when: return "When it acts"
        }
    }

    private func path(_ flow: HarnessFlow) -> HarnessPresentation.FlowPath? {
        guard let selection else { return nil }
        let path = HarnessPresentation.flowPath(in: flow, selected: selection)
        return path.nodes.isEmpty ? nil : path
    }

    @ViewBuilder private func map(_ flow: HarnessFlow, layout: HarnessPresentation.FlowLayout, harnessID: String) -> some View {
        let shown = columns(for: layout)
        let path = path(flow)
        if !shown.allSatisfy({ (flow.columns[$0] ?? []).isEmpty }) {
            Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array(shown.enumerated()), id: \.element) { index, column in
                        if index > 0 { arrow }
                        Text(heading(column, harnessID: harnessID)).font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                GridRow {
                    ForEach(Array(shown.enumerated()), id: \.element) { index, column in
                        if index > 0 { arrow.padding(.top, 8) }
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(flow.columns[column] ?? []) { node in nodeStack(node, flow: flow, path: path) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
        }
    }

    private var arrow: some View {
        Text("→").foregroundStyle(.secondary).gridColumnAlignment(.center).accessibilityHidden(true)
    }

    /// A node, and for an expanded fold its members (at most 50) and "Show all in List".
    @ViewBuilder private func nodeStack(_ node: FlowNode, flow: HarnessFlow, path: HarnessPresentation.FlowPath?) -> some View {
        nodeButton(node, flow: flow, path: path)
        if !node.foldedNodes.isEmpty, expanded.contains(node.id) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(node.foldedNodes.prefix(HarnessFlowDetail.cap)) { member in nodeButton(member, flow: flow, path: path) }
                if node.foldedNodes.count > HarnessFlowDetail.cap {
                    Button("Show all in List") { showAllInList() }
                }
            }
            .padding(.leading, 12)
        }
    }

    private func nodeButton(_ node: FlowNode, flow: HarnessFlow, path: HarnessPresentation.FlowPath?) -> some View {
        let headline = context(for: flow.harnessID).headline(forNode: node)
        let isFold = !node.foldedNodes.isEmpty
        let onPath = path?.nodes.contains(node.id) ?? false
        let selected = selection == node.id
        return Button { tap(node, flow: flow) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(node.title, systemImage: node.status.symbol).font(.callout)
                Text(([node.status.word] + [node.detail].compactMap { $0 }).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let headline {
                    Label(headline.text, systemImage: headline.symbol).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .foregroundStyle(path != nil && !onPath ? .secondary : .primary)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(onPath ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: onPath ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(node.accessibilityLabel + (headline.map { ", \($0.text)" } ?? ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(isFold ? (expanded.contains(node.id) ? "Hides the folded items." : "Shows the folded items.") : "Shows what is linked to it.")
    }

    private func tap(_ node: FlowNode, flow: HarnessFlow) {
        if !node.foldedNodes.isEmpty {
            if expanded.contains(node.id) { expanded.remove(node.id) } else { expanded.insert(node.id) }
            return
        }
        guard selection != node.id else { selection = nil; return }
        let id = node.id
        selection = id
        let path = HarnessPresentation.flowPath(in: flow, selected: id)
        // Read only if the node is still selected when the pause ends, so a quick deselect says nothing.
        model.announce("\(path.linked) linked") { selection == id }
    }

    private func showAllInList() {
        filter = .all
        showList = true
    }

    // MARK: Detail and below the map

    @ViewBuilder private func detail(_ flow: HarnessFlow, context: HarnessPresentation.FlowContext, layout: HarnessPresentation.FlowLayout) -> some View {
        let drawn = FlowColumn.allCases.flatMap { flow.columns[$0] ?? [] }
        let all = drawn + drawn.flatMap(\.foldedNodes)
        if let path = path(flow), let node = all.first(where: { $0.id == selection }) {
            let sources = layout == .threeColumns
                ? all.filter { $0.column == .source && $0.foldedNodes.isEmpty && path.nodes.contains($0.id) }.map(\.title) : nil
            Divider()
            HarnessFlowDetail(node: node, context: context, result: result, sources: sources, showAllInList: showAllInList)
        }
    }

    @ViewBuilder private func underMap(_ flow: HarnessFlow, harnessID: String) -> some View {
        let prefix = harnessID + "|"
        let own = result.baselineFindings.filter { $0.itemIDs.contains { $0.hasPrefix(prefix) } }
        let items = Dictionary(result.baselineItems.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 8) {
            if !flow.removed.isEmpty {
                DisclosureGroup("Removed since your last review (\(flow.removed.count))") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(flow.removed.enumerated()), id: \.offset) { _, finding in
                            Label(finding.detail, systemImage: FlowStatus.removed.symbol).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            ForEach(HarnessPresentation.baselineSections(own).folded, id: \.title) { group in
                DisclosureGroup(group.title) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(group.findings.enumerated()), id: \.offset) { _, finding in
                            HarnessFindingRow(finding: finding, items: items, result: result)
                        }
                    }
                }
            }
            notRead
        }
    }

    @ViewBuilder private var notRead: some View {
        if !result.flags.isEmpty {
            DisclosureGroup("Not read (\(result.flags.count))") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(result.flags.enumerated()), id: \.offset) { _, flag in
                        Text("\(flag.placeLabel): \(flag.reason)").font(.caption).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
