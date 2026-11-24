import AISwitchCore
import SwiftUI

/// What the Skills & agents map needs beyond `HarnessFlow`: the selected path with its folds, one harness's
/// entries with a plain status sentence each, and the List outline. Kept apart from the views so it can be tested.
extension HarnessPresentation {
    struct FlowPath: Equatable {
        /// Node ids on the path, including folded members and the fold nodes that hold a linked member.
        let nodes: Set<String>
        /// Linked nodes, not counting the selected one or any fold node.
        let linked: Int
    }

    /// `HarnessFlow.path(of:)` covers drawn nodes only. This adds folded members, so a member chosen from an
    /// expanded fold has a path, and draws a fold as on the path when any of its members is linked.
    /// A fold node itself expands rather than selects, so it has no path.
    static func flowPath(in flow: HarnessFlow, selected id: String) -> FlowPath {
        let drawn = FlowColumn.allCases.flatMap { flow.columns[$0] ?? [] }
        let members = drawn.flatMap(\.foldedNodes)
        guard let node = (drawn + members).first(where: { $0.id == id }), node.foldedNodes.isEmpty else { return FlowPath(nodes: [], linked: 0) }
        var ids: Set<String> = [id]
        for other in drawn + members where other.foldedNodes.isEmpty && !other.entryIDs.isDisjoint(with: node.entryIDs) { ids.insert(other.id) }
        let linked = ids.count - 1
        for fold in drawn where fold.foldedNodes.contains(where: { ids.contains($0.id) }) { ids.insert(fold.id) }
        return FlowPath(nodes: ids, linked: linked)
    }

    /// One harness's items and entries, with the same status rule `HarnessFlow` uses.
    struct FlowContext {
        let items: [String: BaselineItem]
        /// Entries in item order, then entry order.
        let entries: [FlowEntry]
        let findings: [String: [BaselineFinding]]
        let newIDs: Set<String>
        let touched: Set<String>
        let risky: Set<String>
        let enablement: PluginEnablement
        let impacts: [String: ItemImpact]

        init(_ result: HarnessCheckResult, harnessID: String) {
            let own = result.baselineItems.filter { $0.harnessID == harnessID }
            let current = Set(own.map(\.id))
            items = Dictionary(own.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            entries = own.flatMap { result.flowEntries[$0.id] ?? HarnessActivation.entries(for: $0) }
            var byItem: [String: [BaselineFinding]] = [:]
            for finding in result.baselineFindings {
                for id in Set(finding.itemIDs).intersection(current) { byItem[id, default: []].append(finding) }
            }
            findings = byItem
            newIDs = Set(result.baselineFindings.filter { $0.kind == .new }.flatMap(\.itemIDs)).intersection(current)
            touched = BaselineFindings.touchedItemIDs(result.baselineFindings).intersection(current)
            risky = Set(result.baselineFindings.filter { $0.kind == .looksRisky }.compactMap(\.itemIDs.first)).intersection(current)
            enablement = result.enablement
            impacts = result.impacts
        }

        /// One item's effects as chips, headline order. Empty when the item has no impact reading. With `entries`
        /// (the item's hooks or MCP servers being shown), Power and Reach are those entries' own.
        func chips(forItem itemID: String, entries: [FlowEntry] = []) -> [ImpactChip] {
            impacts[itemID]?.narrowed(to: entries).chips(harnessLabel: HarnessPresentation.harnessLabel) ?? []
        }

        /// The one effect a node shows: its item's headline, or the summary's headline over a group's items, each
        /// item narrowed to the entries the node covers. A fold node shows none.
        func headline(forNode node: FlowNode) -> ImpactChip? {
            guard node.foldedNodes.isEmpty else { return nil }
            var ids: [String] = [], seen = Set<String>(), covered: [String: [FlowEntry]] = [:]
            for entry in entries where node.entryIDs.contains(entry.id) {
                if seen.insert(entry.itemID).inserted { ids.append(entry.itemID) }
                covered[entry.itemID, default: []].append(entry)
            }
            let found = ids.compactMap { id in impacts[id]?.narrowed(to: covered[id] ?? []) }
            if found.count == 1 { return found[0].headline(harnessLabel: HarnessPresentation.harnessLabel) }
            return ImpactSummary.make(found).headline
        }

        /// Worth reading, then new or changed, then the plugin's turned-off or unknown state, then no pattern matched.
        func status(of itemID: String) -> FlowStatus {
            if risky.contains(itemID) { return .worthReading }
            if touched.contains(itemID) { return .newOrChanged }
            guard let origin = items[itemID]?.origin else { return .noPatternMatched }
            switch enablement.state(origin) {
            case .off: return .turnedOff
            case .unknown: return .unknown
            case .on: return .noPatternMatched
            }
        }

        /// An entry reads unknown when when-it-acts couldn't be read, as on the map.
        func status(of entry: FlowEntry) -> FlowStatus {
            entry.activation == .unknown ? min(status(of: entry.itemID), .unknown) : status(of: entry.itemID)
        }

        /// Plain sentences: what changed, whether a pattern matched, and the plugin's state. Never a verdict.
        func sentence(for itemID: String) -> String {
            var parts: [String] = []
            if touched.contains(itemID) { parts.append(newIDs.contains(itemID) ? "New since your last review." : "Changed since your last review.") }
            if risky.contains(itemID) { parts.append("A pattern matched, so it's worth reading.") }
            if parts.isEmpty { parts.append("No pattern matched.") }
            // The plugin's state is said whatever else was found: a finding doesn't make a turned-off plugin run.
            if let origin = items[itemID]?.origin {
                switch enablement.state(origin) {
                case .off: parts.append("Its plugin is turned off.")
                case .unknown: parts.append("Whether its plugin is turned on is unknown.")
                case .on: break
                }
            }
            return parts.joined(separator: " ")
        }

        func source(of entry: FlowEntry) -> String {
            guard let item = items[entry.itemID] else { return "Settings files" }
            return HarnessFlow.sourceTitle(of: item, role: entry.role)
        }

        /// The same match `HarnessFlow` uses.
        func matches(_ entry: FlowEntry, search: String) -> Bool {
            guard let item = items[entry.itemID] else { return true }
            return HarnessFlow.matches(item, entry: entry, query: search)
        }

        /// When the entry acts, with its hook events, worded as on the map.
        func whenText(_ entry: FlowEntry) -> String {
            let off = items[entry.itemID]?.origin.map { enablement.state($0) == .off } ?? false
            let text = HarnessFlow.whenText(entry.activation, pluginOff: off)
            let events = entry.activation.events
            return events.isEmpty ? text : "\(text) (\(events.joined(separator: ", ")))"
        }

        func kept(_ entry: FlowEntry, filter: FlowFilter) -> Bool {
            switch filter {
            case .all: return true
            case .needsAttention: return touched.contains(entry.itemID)
            case .worthReading: return risky.contains(entry.itemID)
            }
        }
    }

    struct OutlineRow: Identifiable {
        let id: String
        let title: String
        let icon: String?
        let status: FlowStatus
        let caption: String?
        let findings: [String]
        /// The item whose changes this row offers to show; set on the first row of a changed item only.
        var changesItemID: String? = nil
        var children: [OutlineRow]?
        /// Chip text per effect, all six on an entry row ("—" where the effect has no chip); empty on a group row.
        var impact: [ImpactEffect: ImpactChip] = [:]

        var accessibilityLabel: String {
            let cells = HarnessPresentation.effectOrder.compactMap { effect in impact[effect].map { "\(HarnessPresentation.effectName(effect)): \($0.text)" } }
            return ([title, status.word] + [caption].compactMap { $0 } + cells).joined(separator: ", ")
        }
    }

    /// Headline order.
    static let effectOrder: [ImpactEffect] = [.findings, .power, .change, .weight, .reach, .origin]

    static func effectName(_ effect: ImpactEffect) -> String {
        switch effect {
        case .findings: "Findings"
        case .power: "Power"
        case .change: "Change"
        case .weight: "Weight"
        case .reach: "Reach"
        case .origin: "Origin"
        }
    }

    /// The sort menu's words for a sort, e.g. "Sort: Weight, highest first".
    static func sortLabel(_ sort: ListSort) -> String {
        switch sort {
        case .grouped: "Sort: Grouped"
        case let .by(effect, ascending):
            "Sort: \(effectName(effect)), \(effect == .origin ? (ascending ? "A to Z" : "Z to A") : (ascending ? "lowest first" : "highest first"))"
        }
    }

    /// Picking the sorted effect again flips it; a new effect starts highest first, and Origin starts A to Z.
    static func sortAfterPicking(_ effect: ImpactEffect, from sort: ListSort) -> ListSort {
        if case let .by(current, ascending) = sort, current == effect { return .by(effect, ascending: !ascending) }
        return .by(effect, ascending: effect == .origin)
    }

    /// The map as an outline, source › plugin › entry, under the same filter and search.
    static func outline(_ result: HarnessCheckResult, harnessID: String, filter: FlowFilter, search: String,
                        sort: ListSort = .grouped, context given: FlowContext? = nil) -> [OutlineRow] {
        let context = given ?? FlowContext(result, harnessID: harnessID)
        let shown = context.entries.filter { context.kept($0, filter: filter) && context.matches($0, search: search) }
        func cells(_ entry: FlowEntry) -> [ImpactEffect: ImpactChip] {
            let chips = context.chips(forItem: entry.itemID, entries: [entry])
            return Dictionary(uniqueKeysWithValues: effectOrder.map { effect in
                (effect, chips.first { $0.effect == effect } ?? ImpactChip(effect: effect, symbol: ImpactChip.symbol(for: effect), text: "—"))
            })
        }
        func row(_ entry: FlowEntry, caption: String, changes: Bool) -> OutlineRow {
            OutlineRow(id: "entry:\(entry.id)", title: entry.label, icon: iconForRole[entry.role], status: context.status(of: entry),
                       caption: caption, findings: (context.findings[entry.itemID] ?? []).map(\.detail),
                       changesItemID: changes ? entry.itemID : nil, children: nil, impact: cells(entry))
        }
        if case let .by(effect, ascending) = sort {
            // One level: items ranked by the effect, each item's entries together in their original order.
            let byItem = Dictionary(grouping: shown, by: \.itemID)
            let ranked = ImpactSort.order(byItem.keys.compactMap { context.impacts[$0] }, by: effect, ascending: ascending,
                                          name: { context.items[$0]?.name ?? $0 }).map(\.itemID)
            let unranked = byItem.keys.filter { context.impacts[$0] == nil }.sorted()
            var offered = Set<String>()
            return (ranked + unranked).flatMap { byItem[$0] ?? [] }.map { entry in
                let place = context.items[entry.itemID]?.origin?.plugin ?? context.source(of: entry)
                let changes = result.changedFrom[entry.itemID] != nil && offered.insert(entry.itemID).inserted
                return row(entry, caption: "\(place) · \(context.whenText(entry))", changes: changes)
            }
        }
        let roleOrder: [EntryRole] = [.instructions, .skill, .agent, .command, .hook, .mcpServer, .settings]
        func sourceRank(_ entry: FlowEntry) -> [String] {
            if context.items[entry.itemID]?.origin != nil { return ["0", context.source(of: entry)] }
            return ["1", ["Your folders": "0", "Settings files": "1"][context.source(of: entry)] ?? "2"]
        }
        let bySource = Dictionary(grouping: shown, by: context.source(of:))
        let sources = bySource.keys.sorted { sourceRank(bySource[$0]![0]).lexicographicallyPrecedes(sourceRank(bySource[$1]![0])) }
        return sources.map { source in
            let byPlugin = Dictionary(grouping: bySource[source]!) { context.items[$0.itemID]?.origin?.plugin ?? "No plugin" }
            let plugins: [OutlineRow] = byPlugin.keys.sorted().map { plugin in
                let entries = byPlugin[plugin]!.sorted {
                    ((roleOrder.firstIndex(of: $0.role) ?? 99), $0.label, $0.id) < ((roleOrder.firstIndex(of: $1.role) ?? 99), $1.label, $1.id)
                }
                var offered = Set<String>()
                let rows = entries.map { entry in
                    let changes = result.changedFrom[entry.itemID] != nil && offered.insert(entry.itemID).inserted
                    return row(entry, caption: context.whenText(entry), changes: changes)
                }
                return OutlineRow(id: "plugin:\(source)|\(plugin)", title: plugin, icon: nil, status: rows.map(\.status).min() ?? .noPatternMatched,
                                  caption: nil, findings: [], children: rows)
            }
            return OutlineRow(id: "source:\(source)", title: source, icon: nil, status: plugins.map(\.status).min() ?? .noPatternMatched,
                              caption: nil, findings: [], children: plugins)
        }
    }
}

/// The panel under the map: for the selected node, each item's entries with when they act and what was found,
/// then the item's findings and "Show changes" for a changed item.
struct HarnessFlowDetail: View {
    let node: FlowNode
    let context: HarnessPresentation.FlowContext
    let result: HarnessCheckResult
    /// Three-column layout drops the Source column, so the panel names it.
    let sources: [String]?
    let showAllInList: () -> Void

    static let cap = 50

    var body: some View {
        let entries = context.entries.filter { node.entryIDs.contains($0.id) }
        let itemIDs = entries.map(\.itemID).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        VStack(alignment: .leading, spacing: 10) {
            if let sources, !sources.isEmpty {
                Text("From: \(sources.joined(separator: ", "))").font(.callout).foregroundStyle(.secondary)
            }
            Label(node.title, systemImage: node.status.symbol).font(.headline).accessibilityAddTraits(.isHeader)
            Text(([node.status.word] + [node.detail].compactMap { $0 }).joined(separator: " · "))
                .font(.callout).foregroundStyle(.secondary)
            ForEach(itemIDs.prefix(Self.cap), id: \.self) { itemID in
                VStack(alignment: .leading, spacing: 4) {
                    HarnessImpactChips(chips: context.chips(forItem: itemID, entries: entries.filter { $0.itemID == itemID }))
                    ForEach(entries.filter { $0.itemID == itemID }) { entry in
                        Label("\(entry.label): \(context.whenText(entry)). \(context.sentence(for: itemID))",
                              systemImage: HarnessPresentation.iconForRole[entry.role] ?? "doc")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array((context.findings[itemID] ?? []).enumerated()), id: \.offset) { _, finding in
                        Text(finding.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let before = result.changedFrom[itemID], let after = context.items[itemID] {
                        DisclosureGroup("Show changes") { HarnessDiffView(before: before, after: after) }
                    }
                }
            }
            if itemIDs.count > Self.cap {
                HStack {
                    Text("\(itemIDs.count - Self.cap) more").foregroundStyle(.secondary)
                    Button("Show all in List", action: showAllInList)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How the List is ordered: grouped as source, plugin, entry, or one flat list ranked by an effect.
enum ListSort: Hashable {
    case grouped
    case by(ImpactEffect, ascending: Bool)
}

/// The List: the map as an outline. It is the keyboard and VoiceOver path and the narrow layout.
struct HarnessFlowList: View {
    let rows: [HarnessPresentation.OutlineRow]
    let context: HarnessPresentation.FlowContext
    let result: HarnessCheckResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            OutlineGroup(rows, children: \.children) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        if let icon = row.icon { Image(systemName: icon).accessibilityHidden(true) }
                        Text(row.title)
                        Spacer(minLength: 12)
                        Label(row.status.word, systemImage: row.status.symbol).font(.caption)
                    }
                    if let caption = row.caption { Text(caption).font(.caption).foregroundStyle(.secondary) }
                    if !row.impact.isEmpty { HarnessImpactCells(cells: row.impact) }
                    ForEach(Array(row.findings.enumerated()), id: \.offset) { _, finding in
                        Text(finding).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.accessibilityLabel + (row.findings.isEmpty ? "" : ", " + row.findings.joined(separator: ", ")))
                // Outside the combined row element, so keyboard and VoiceOver reach it as its own control.
                if let itemID = row.changesItemID, let before = result.changedFrom[itemID], let after = context.items[itemID] {
                    DisclosureGroup("Show changes") { HarnessDiffView(before: before, after: after) }
                        .accessibilityLabel("Show changes to \(after.name)")
                }
            }
        }
    }
}

extension HarnessPresentation {
    static func harnessLabel(_ id: String) -> String {
        catalogue.harnesses.first { $0.id == id }?.label ?? id
    }

    /// A notable value takes its effect's tint, from system colours that adapt to light and dark; a neutral one
    /// (Text only, Unchanged, Unknown, Your folder, nothing loaded every session) stays secondary. Always drawn
    /// beside the symbol and word.
    static func impactColor(_ chip: ImpactChip) -> Color {
        guard chip.notable else { return .secondary }
        switch chip.effect {
        case .findings: return .red
        case .power: return .orange
        case .change: return .blue
        case .weight, .reach, .origin: return .secondary
        }
    }
}

/// The six effects of one row as symbol and short text, in headline order. Words as well as colour.
/// One wrapping Text: each cell's spaces don't break, so a line breaks only between cells. (A custom wrapping
/// layout here widened the whole window when the List was sorted.)
struct HarnessImpactCells: View {
    let cells: [ImpactEffect: ImpactChip]

    var body: some View {
        HarnessPresentation.effectOrder.compactMap { effect in cells[effect] }.enumerated().reduce(Text("")) { line, entry in
            let (index, cell) = entry
            let color = cell.text == "—" ? Color.secondary.opacity(0.6) : HarnessPresentation.impactColor(cell)
            let word = cell.text.replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "-", with: "\u{2011}")
            let piece = Text("\(Image(systemName: cell.symbol))\u{00A0}\(word)").foregroundStyle(color)
            return index == 0 ? piece : line + Text("    ") + piece
        }
        .font(.caption2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An item's chips in a wrapping row. Each is a symbol and words on a tinted background.
struct HarnessImpactChips: View {
    let chips: [ImpactChip]

    var body: some View {
        if !chips.isEmpty {
            HarnessChipFlow(spacing: 6) {
                ForEach(chips, id: \.self) { chip in
                    let tint = HarnessPresentation.impactColor(chip)
                    Label(chip.text, systemImage: chip.symbol)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(tint.opacity(0.15)))
                        .overlay(Capsule().strokeBorder(tint.opacity(0.5), lineWidth: 1))
                }
            }
        }
    }
}

/// Lays children left to right, wrapping to the next line when a row is full.
struct HarnessChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let laid = arrange(bounds.width, subviews)
        for (subview, origin) in zip(subviews, laid.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + rowHeight), origins)
    }
}
