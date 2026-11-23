import Foundation

/// The four columns of the flow map, left to right.
public enum FlowColumn: Int, CaseIterable, Sendable { case source, plugin, gives, when }

/// A node's state; lower is more pressing. Never a verdict: the neutral state reads "No pattern matched".
public enum FlowStatus: Int, Comparable, Sendable {
    case worthReading, newOrChanged, removed, turnedOff, unknown, noPatternMatched

    public static func < (lhs: FlowStatus, rhs: FlowStatus) -> Bool { lhs.rawValue < rhs.rawValue }

    public var word: String {
        switch self {
        case .worthReading: "Worth reading"
        case .newOrChanged: "New or changed"
        case .removed: "Removed"
        case .turnedOff: "Turned off"
        case .unknown: "Unknown"
        case .noPatternMatched: "No pattern matched"
        }
    }

    public var symbol: String {
        switch self {
        case .worthReading: "exclamationmark.triangle"
        case .newOrChanged: "plus.circle"
        case .removed: "minus.circle"
        case .turnedOff: "nosign"
        case .unknown: "questionmark.circle"
        case .noPatternMatched: "circle"
        }
    }
}

public enum FlowFilter: Sendable { case needsAttention, worthReading, all }

public struct FlowNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let column: FlowColumn
    public let title: String
    public let detail: String?
    public let status: FlowStatus
    /// The `FlowEntry` ids this node covers; empty for a fold node.
    public let entryIDs: Set<String>
    /// Non-empty only for a fold node ("46 unchanged").
    public let foldedNodes: [FlowNode]

    public init(id: String, column: FlowColumn, title: String, detail: String?, status: FlowStatus,
                entryIDs: Set<String>, foldedNodes: [FlowNode] = []) {
        self.id = id; self.column = column; self.title = title; self.detail = detail; self.status = status
        self.entryIDs = entryIDs; self.foldedNodes = foldedNodes
    }

    public var accessibilityLabel: String {
        "\(title), \(status.word)" + (detail.map { ", \($0)" } ?? "")
    }
}

/// One harness's captured items as Source → Plugin → Gives → When it acts. Pure: built from the check's
/// items, findings, enablement and plugin updates; nothing is read and nothing is stored.
public struct HarnessFlow: Sendable {
    public let harnessID: String
    public let columns: [FlowColumn: [FlowNode]]
    /// Distinct current item ids in new or changed findings, plus removed ids, for this harness.
    public let attentionCount: Int
    /// Distinct item ids with a pattern match, reviewed or not.
    public let worthReadingCount: Int
    public let itemCount: Int
    /// Shown under the map, not in it.
    public let removed: [BaselineFinding]
    /// The ids `attentionCount` counts: `BaselineFindings.touchedItemIDs` (Overview's set) narrowed to this
    /// harness's current items, plus removed ids. A move's reviewed id is the same item, so it is not counted again.
    public let attentionItemIDs: Set<String>

    /// Ids of the drawn nodes sharing any entry with the node, including the node; empty for an unknown id.
    public func path(of nodeID: String) -> Set<String> {
        let drawn = columns.values.joined()
        guard let node = drawn.first(where: { $0.id == nodeID }) else { return [] }
        var ids: Set<String> = [node.id]
        for other in drawn where !other.entryIDs.isDisjoint(with: node.entryIDs) { ids.insert(other.id) }
        return ids
    }

    // MARK: - Building

    private static let yourFolders = "Your folders", settingsFiles = "Settings files", instructionFiles = "Instruction files"
    private static let activationOrder: [String] = [Activation.alwaysInContext, .onEvents([]), .onEventsOnceTrusted([]), .atAgentStart,
                                                    .atAgentStartInProject, .modelPicks, .youCall, .youOrModelCall, .modelStarts,
                                                    .unknown].map(\.title)

    /// Where an item comes from on the map: its marketplace, else the kind of place it sits in.
    public static func sourceTitle(of item: BaselineItem, role: EntryRole) -> String {
        if let origin = item.origin { return origin.marketplace }
        switch role {
        case .instructions: return instructionFiles
        case .skill, .agent, .command: return yourFolders
        case .hook, .mcpServer, .settings: return settingsFiles
        }
    }

    /// The search the map and the List share: what each shows (entry name and source) plus the item and its plugin.
    public static func matches(_ item: BaselineItem, entry: FlowEntry, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return ([item.name, entry.label, sourceTitle(of: item, role: entry.role)] + [item.origin?.plugin, item.origin?.marketplace].compactMap { $0 })
            .contains { $0.range(of: query, options: [.caseInsensitive]) != nil }
    }

    /// When an entry acts, as the map and the List word it. A turned-off plugin's entries act only once it is
    /// turned on, so the trigger is kept with that condition rather than shown as if it applies now.
    public static func whenText(_ activation: Activation, pluginOff: Bool) -> String {
        guard pluginOff, activation != .unknown else { return activation.title }
        return "If turned on: " + activation.title.prefix(1).lowercased() + activation.title.dropFirst()
    }
    private static let roleOrder: [EntryRole] = [.instructions, .skill, .agent, .command, .hook, .mcpServer, .settings]

    /// A node while it is being built; `sortKey` compares lexicographically.
    private struct Draft {
        let id: String, column: FlowColumn, title: String, sortKey: [String]
        var status: FlowStatus = .noPatternMatched
        var entryIDs: Set<String> = []
        var keep = false
        var events: Set<String> = []
        var labels: [String] = []
        var role: EntryRole?
    }

    /// Each item's entries, read once. A check result holds this so no redraw reads captured text again.
    public static func entriesByItem(_ items: [BaselineItem]) -> [String: [FlowEntry]] {
        var entries: [String: [FlowEntry]] = [:]
        for item in items where entries[item.id] == nil { entries[item.id] = HarnessActivation.entries(for: item) }
        return entries
    }

    /// The ids `attentionCount` counts, without building the map: touched current items plus removed ids.
    public static func attentionIDs(harnessID: String, items: [BaselineItem], findings: [BaselineFinding]) -> Set<String> {
        attentionParts(harnessID: harnessID, items: items, findings: findings).ids
    }

    private static func attentionParts(harnessID: String, items: [BaselineItem], findings: [BaselineFinding])
        -> (own: [BaselineFinding], current: Set<String>, touched: Set<String>, removed: [BaselineFinding], ids: Set<String>) {
        let prefix = harnessID + "|"
        let own = findings.filter { $0.itemIDs.contains { $0.hasPrefix(prefix) } }
        let currentIDs = Set(items.lazy.filter { $0.harnessID == harnessID }.map(\.id))
        let touched = BaselineFindings.touchedItemIDs(own).intersection(currentIDs)
        let removed = own.filter { $0.kind == .removed }
        return (own, currentIDs, touched, removed, touched.union(removed.flatMap(\.itemIDs).filter { $0.hasPrefix(prefix) }))
    }

    /// `entries` is the check's `entriesByItem`; an item missing from it is read here.
    public static func build(harnessID: String, items: [BaselineItem], findings: [BaselineFinding],
                             enablement: PluginEnablement, updates: [PluginUpdate],
                             filter: FlowFilter, search: String, entries: [String: [FlowEntry]] = [:]) -> HarnessFlow {
        let harnessItems = items.filter { $0.harnessID == harnessID }
        let (own, currentIDs, touched, removed, attention) = attentionParts(harnessID: harnessID, items: items, findings: findings)
        let risky = Set(own.filter { $0.kind == .looksRisky }.compactMap(\.itemIDs.first)).intersection(currentIDs)
        // "content unchanged" needs every current item of the plugin untouched. A plugin that only lost items
        // can't be seen from current items, so a removal alone doesn't clear it.
        let changedPlugins = Set(harnessItems.filter { touched.contains($0.id) }.compactMap { $0.origin?.key })
            .union(updates.filter { $0.removed > 0 }.map(\.key))
        let keepIDs: Set<String> = filter == .worthReading ? risky : touched

        var drafts: [String: Draft] = [:]
        func add(_ id: String, _ column: FlowColumn, _ title: String, _ sortKey: [String], entry: FlowEntry, status: FlowStatus, keep: Bool,
                 role: EntryRole? = nil) {
            // Mutated in place through the default subscript, so the sets are not copied per entry.
            func merge(_ draft: inout Draft) {
                draft.status = min(draft.status, status)
                draft.entryIDs.insert(entry.id)
                draft.keep = draft.keep || keep
                draft.events.formUnion(entry.activation.events)
                draft.labels.append(entry.label)
            }
            merge(&drafts[id, default: Draft(id: id, column: column, title: title, sortKey: sortKey, role: role)])
        }

        for item in harnessItems {
            var itemStatus = FlowStatus.noPatternMatched
            if risky.contains(item.id) { itemStatus = .worthReading }
            else if touched.contains(item.id) { itemStatus = .newOrChanged }
            let pluginOff = item.origin.map { enablement.state($0) == .off } ?? false
            if itemStatus == .noPatternMatched, let origin = item.origin {
                switch enablement.state(origin) {
                case .off: itemStatus = .turnedOff
                case .unknown: itemStatus = .unknown
                case .on: break
                }
            }
            let ownNode = touched.contains(item.id) || risky.contains(item.id)
            let keep = keepIDs.contains(item.id)
            for entry in entries[item.id] ?? HarnessActivation.entries(for: item) where matches(item, entry: entry, query: search) {
                let status = entry.activation == .unknown ? min(itemStatus, .unknown) : itemStatus
                let sourceTitle = sourceTitle(of: item, role: entry.role)
                let groupKey: String, groupSort: [String]
                if let origin = item.origin {
                    groupKey = origin.key
                    groupSort = ["0", origin.marketplace, origin.plugin]
                    add("plugin:\(origin.key)", .plugin, origin.plugin, groupSort, entry: entry, status: status, keep: keep)
                } else {
                    groupKey = sourceTitle
                    groupSort = ["1", rank(of: sourceTitle), ""]
                    add("plugin:none", .plugin, "No plugin", ["1"], entry: entry, status: status, keep: keep)
                }
                add("source:\(sourceTitle)", .source, sourceTitle, item.origin != nil ? ["0", sourceTitle] : ["1", rank(of: sourceTitle)],
                    entry: entry, status: status, keep: keep)
                let role = String(format: "%02d", roleOrder.firstIndex(of: entry.role) ?? 99)
                if ownNode {
                    add("gives:item:\(item.id)", .gives, item.name, groupSort + [role, "1", item.name, item.id], entry: entry, status: status, keep: keep)
                } else {
                    add("gives:\(groupKey)|\(entry.role.rawValue)", .gives, "", groupSort + [role, "0"], entry: entry, status: status, keep: keep,
                        role: entry.role)
                }
                let when = whenText(entry.activation, pluginOff: pluginOff)
                add("when:\(when)", .when, when, [String(format: "%02d", activationOrder.firstIndex(of: entry.activation.title) ?? 99),
                                                   when == entry.activation.title ? "0" : "1"],
                    entry: entry, status: status, keep: keep)
            }
        }

        var columns: [FlowColumn: [FlowNode]] = Dictionary(uniqueKeysWithValues: FlowColumn.allCases.map { ($0, []) })
        for column in FlowColumn.allCases {
            let ordered = drafts.values.filter { $0.column == column }
                .sorted { $0.sortKey.lexicographicallyPrecedes($1.sortKey) || ($0.sortKey == $1.sortKey && $0.id < $1.id) }
            var kept: [FlowNode] = [], folded: [FlowNode] = []
            for draft in ordered {
                let node = FlowNode(id: draft.id, column: column, title: title(of: draft),
                                    detail: detail(of: draft, updates: updates, changedPlugins: changedPlugins),
                                    status: draft.status, entryIDs: draft.entryIDs)
                if filter == .all || draft.keep { kept.append(node) } else { folded.append(node) }
            }
            if !folded.isEmpty {
                let word = filter == .worthReading ? "more" : "unchanged"
                let status = folded.map(\.status).min() ?? .noPatternMatched
                // Name how many folded nodes carry the pressing status, so "12 unchanged" doesn't read as 12 of them.
                let detail = status < .noPatternMatched
                    ? "\(folded.filter { $0.status == status }.count) \(status.word.lowercased())" : nil
                kept.append(FlowNode(id: "fold:\(column)", column: column, title: "\(folded.count) \(word)", detail: detail,
                                     status: status, entryIDs: [], foldedNodes: folded))
            }
            columns[column] = kept
        }

        return HarnessFlow(harnessID: harnessID, columns: columns, attentionCount: attention.count, worthReadingCount: risky.count,
                           itemCount: harnessItems.count, removed: removed, attentionItemIDs: attention)
    }

    private static func rank(of sourceTitle: String) -> String {
        switch sourceTitle {
        case yourFolders: "0"
        case settingsFiles: "1"
        default: "2"
        }
    }

    private static func title(of draft: Draft) -> String {
        guard draft.column == .gives, draft.title.isEmpty else { return draft.title }
        let n = draft.entryIDs.count
        let noun: (String, String)
        switch draft.role {
        case .skill: noun = ("skill", "skills")
        case .agent: noun = ("agent", "agents")
        case .command: noun = ("command", "commands")
        case .hook: noun = ("hook", "hooks")
        case .mcpServer: noun = ("MCP server", "MCP servers")
        case .instructions:
            if n == 1, let name = draft.labels.first { return name }
            noun = ("instruction file", "instruction files")
        case .settings, nil: noun = ("settings file", "settings files")
        }
        return "\(n) \(n == 1 ? noun.0 : noun.1)"
    }

    private static func detail(of draft: Draft, updates: [PluginUpdate], changedPlugins: Set<String>) -> String? {
        switch draft.column {
        case .when:
            return draft.events.isEmpty ? nil : draft.events.sorted().joined(separator: ", ")
        case .plugin:
            let key = String(draft.id.dropFirst("plugin:".count))
            guard draft.id != "plugin:none", let update = updates.first(where: { $0.key == key }) else { return nil }
            return "\(update.from ?? "unknown") → \(update.to ?? "unknown")" + (changedPlugins.contains(key) ? "" : ", content unchanged")
        default:
            return nil
        }
    }

    // MARK: - Harness list

    private static let catalogueOrder: [String] = (try? HarnessCatalogue.bundled())?.harnesses.map(\.id) ?? []

    /// Harness ids that have captured items or removed items, in catalogue order; ids the catalogue doesn't list
    /// follow, sorted. An agent whose items were all removed stays reachable until the review.
    public static func harnesses(in items: [BaselineItem], findings: [BaselineFinding] = []) -> [String] {
        var present = Set(items.map(\.harnessID))
        for finding in findings where finding.kind == .removed {
            for id in finding.itemIDs { if let bar = id.firstIndex(of: "|") { present.insert(String(id[..<bar])) } }
        }
        let listed = catalogueOrder.filter(present.contains)
        return listed + present.subtracting(listed).sorted()
    }
}
