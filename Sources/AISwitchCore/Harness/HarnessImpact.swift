import Foundation

/// What an item can do beyond giving the agent text. Structural only: read from the item's kind, its captured
/// settings entries and its file extensions, never from what its text says. Ascending strength.
public enum PowerSignal: Int, Comparable, Sendable {
    case runsCommands, startsProgram, reachesNetwork
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What changed about an item since the person last reviewed. Phase 1 holds only what today's data proves.
/// Declared most pressing first, so a sorted list leads with the signal the headline and the sort use.
public enum ChangeSignal: Int, Comparable, Sendable {
    case newSinceReview, changedWithoutPluginUpdate, changedSinceReview, pluginUpdatedSinceReview
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// When an item's text enters the agent's context, as documented (`docs/THIRD_PARTY_FACTS.md`).
public enum Loading: Sendable, Hashable { case everySession, atAgentStart, onUse, unknown }

/// One item's effects, computed once per check from the check's own fields. In memory only: it never enters
/// `harness-report.json` and is never persisted.
public struct ItemImpact: Sendable, Hashable {
    public let itemID: String
    public let harnessID: String
    /// This harness first, then other harnesses holding identical content (duplicate findings), catalogue order.
    public let reach: [String]
    public let loading: Loading
    /// Empty means text only; nil means it couldn't be told.
    public let power: Set<PowerSignal>?
    /// Estimated tokens; nil = Unknown.
    public let everySessionTokens: Int?
    public let onUseTokens: Int?
    public let origin: ItemOrigin?
    /// nil when the item has no plugin.
    public let pluginState: PluginState?
    /// Sorted, most pressing first.
    public let change: [ChangeSignal]
    public let dates: ItemDates?
    /// The `detail` of each looksRisky finding on the item, in finding order.
    public let findings: [String]
    /// The item's kind; only the origin chip reads it, to tell a settings or instruction file from a folder.
    public let kind: ExtensionKind
    /// False when there was no reviewed state to compare with, so an empty `change` proves nothing.
    public var changeKnown = true
    /// MCP servers in the item with a `command` or `url` key; 0 for every item that isn't a settings file.
    public var mcpServers = 0

    /// Change can't be told: nothing to compare with, or no dates to say since when it is unchanged.
    public var changeIsUnknown: Bool { change.isEmpty && (!changeKnown || dates == nil) }

    /// The effects of some of a settings item's own hook and MCP server entries: Power, Reach's loading and the
    /// server count come from those entries alone, so a hook row doesn't claim the network reach of a server in the
    /// same file. Every other effect stays the item's. Any other item, or other entries, return the item unchanged.
    public func narrowed(to entries: [FlowEntry]) -> ItemImpact {
        guard kind == .settingsHooksAndMCP, !entries.isEmpty,
              entries.allSatisfy({ $0.itemID == itemID && ($0.role == .hook || $0.role == .mcpServer) }) else { return self }
        let read = HarnessImpact.entryPower(entries)
        return ItemImpact(itemID: itemID, harnessID: harnessID, reach: reach, loading: HarnessImpact.earliest(entries.map(HarnessImpact.entryLoading)),
                          power: read.signals.isEmpty && read.untold ? nil : read.signals,
                          everySessionTokens: everySessionTokens, onUseTokens: onUseTokens, origin: origin, pluginState: pluginState,
                          change: change, dates: dates, findings: findings, kind: kind, changeKnown: changeKnown, mcpServers: read.servers)
    }
}

public enum HarnessImpact {
    /// Extensions of files the agent can run as a program.
    static let scriptExtensions: Set<String> = ["sh", "bash", "zsh", "py", "js", "mjs", "cjs", "ts"]
    /// Claude Code keeps at most this many characters of `description` plus `when_to_use` per skill in its
    /// listing (code.claude.com/docs/en/skills, the default of `skillListingMaxDescChars`).
    static let listingCap = 1_536

    /// Pure: reads only the captured text, the findings and the check's readings. `entries` is the check's
    /// `HarnessFlow.entriesByItem`; an item missing from it is read here.
    public static func impacts(items: [BaselineItem], findings: [BaselineFinding], entries: [String: [FlowEntry]],
                               enablement: PluginEnablement, updates: [PluginUpdate], dates: [String: ItemDates],
                               changeKnown: Bool = true) -> [String: ItemImpact] {
        var byItem: [String: [BaselineFinding]] = [:]
        for finding in findings {
            for id in Set(finding.itemIDs) { byItem[id, default: []].append(finding) }
        }
        let harnessOf = Dictionary(items.map { ($0.id, $0.harnessID) }, uniquingKeysWith: { a, _ in a })
        let updated = Set(updates.map(\.key))
        var result: [String: ItemImpact] = [:]
        for item in items where result[item.id] == nil {
            let own = byItem[item.id] ?? []
            let itemEntries = entries[item.id] ?? HarnessActivation.entries(for: item)
            let weight = weight(item, itemEntries)
            let servers = item.kind == .settingsHooksAndMCP ? entryPower(itemEntries.filter { $0.role == .mcpServer }).servers : 0
            result[item.id] = ItemImpact(
                itemID: item.id, harnessID: item.harnessID,
                reach: reach(item, own, harnessOf: harnessOf),
                loading: loading(item, itemEntries),
                power: power(item, itemEntries),
                everySessionTokens: weight.everySession, onUseTokens: weight.onUse,
                origin: item.origin, pluginState: item.origin.map(enablement.state),
                change: change(item, own, updated: updated),
                dates: dates[item.id],
                findings: own.filter { $0.kind == .looksRisky && $0.itemIDs.first == item.id }.map(\.detail),
                kind: item.kind, changeKnown: changeKnown, mcpServers: servers)
        }
        return result
    }

    /// Characters ÷ 4, rounded up: an estimate, always shown with "≈".
    static func tokens(_ text: String) -> Int { (text.count + 3) / 4 }

    // MARK: Reach

    private static func reach(_ item: BaselineItem, _ findings: [BaselineFinding], harnessOf: [String: String]) -> [String] {
        var others = Set<String>()
        for finding in findings where finding.kind == .duplicate {
            for id in finding.itemIDs {
                guard let harness = harnessOf[id] ?? id.split(separator: "|", maxSplits: 1).first.map(String.init) else { continue }
                if harness != item.harnessID { others.insert(harness) }
            }
        }
        let listed = HarnessFlow.catalogueOrder.filter(others.contains)
        return [item.harnessID] + listed + others.subtracting(listed).sorted()
    }

    // MARK: Loading and weight

    static func entryLoading(_ entry: FlowEntry) -> Loading {
        switch (entry.role, entry.activation) {
        case (.instructions, .alwaysInContext): .everySession
        case (.mcpServer, .atAgentStart), (.mcpServer, .atAgentStartInProject): .atAgentStart
        case (.hook, .onEvents), (.hook, .onEventsOnceTrusted): .onUse
        case (.skill, .youCall), (.skill, .modelPicks), (.skill, .youOrModelCall),
             (.command, .youCall), (.command, .modelPicks), (.command, .youOrModelCall): .onUse
        default: .unknown
        }
    }

    /// Skills and commands load on use only for Claude Code, the one harness whose documentation says when.
    private static func loading(_ item: BaselineItem, _ entries: [FlowEntry]) -> Loading {
        let isClaudeSkillOrCommand = item.harnessID == HarnessActivation.claudeCode && (item.kind == .skill || item.kind == .command)
        return earliest(entries.filter { isClaudeSkillOrCommand || ($0.role != .skill && $0.role != .command) }.map(entryLoading))
    }

    /// A settings item with several entries loads as early as its earliest documented entry.
    static func earliest(_ known: [Loading]) -> Loading {
        for loading in [Loading.everySession, .atAgentStart, .onUse] where known.contains(loading) { return loading }
        return .unknown
    }

    private static func weight(_ item: BaselineItem, _ entries: [FlowEntry]) -> (everySession: Int?, onUse: Int?) {
        guard !item.files.isEmpty else { return (nil, nil) }
        switch item.kind {
        case .instructions:
            guard entries.contains(where: { $0.activation == .alwaysInContext }) else { return (nil, nil) }
            return (item.files.reduce(0) { $0 + tokens($1.text) }, nil)
        case .skill, .command:
            guard item.harnessID == HarnessActivation.claudeCode, let entry = entries.first else { return (nil, nil) }
            let text = item.kind == .skill ? item.files.first { $0.relativePath.lowercased() == "skill.md" }?.text : item.files.first?.text
            guard let text else { return (nil, nil) }
            switch entry.activation {
            // "Description not in context, full skill loads when invoked" (disable-model-invocation: true).
            case .youCall: return (0, tokens(text))
            case .modelPicks, .youOrModelCall: return (listingLength(text).map { ($0 + 3) / 4 }, tokens(text))
            default: return (nil, nil)
            }
        default:
            return (nil, nil)
        }
    }

    /// Characters Claude Code lists every session for a skill or command: `description` plus `when_to_use`, or the
    /// first non-empty line of the body without a description, capped at the listing limit. nil when a value
    /// spans several lines or the frontmatter isn't closed, which the line reader can't measure.
    static func listingLength(_ text: String) -> Int? {
        let scalars = text.unicodeScalars
        var start = scalars.first == "\u{FEFF}" ? scalars.index(after: scalars.startIndex) : scalars.startIndex
        let bodyIfNoFrontmatter = start
        var finished = false
        func nextLine() -> String? {
            guard !finished else { return nil }
            let end = scalars[start...].firstIndex(of: "\n") ?? scalars.endIndex
            var line = String(String.UnicodeScalarView(scalars[start..<end]))
            if line.unicodeScalars.last == "\r" { line.unicodeScalars.removeLast() }
            if end == scalars.endIndex { finished = true } else { start = scalars.index(after: end) }
            return line
        }
        func firstNonEmptyLine() -> Int {
            while let line = nextLine() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { return trimmed.count }
            }
            return 0
        }
        guard nextLine()?.trimmingCharacters(in: .whitespaces) == "---" else {
            start = bodyIfNoFrontmatter; finished = false
            return min(firstNonEmptyLine(), listingCap)
        }
        var lines: [String] = []
        var closed = false
        while let line = nextLine() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { closed = true; break }
            lines.append(line)
        }
        guard closed else { return nil }
        var values: [String: String] = [:]
        for (index, line) in lines.enumerated() {
            guard let first = line.first, !first.isWhitespace, let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            guard key == "description" || key == "when_to_use" else { continue }
            let raw = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            let continued = lines.dropFirst(index + 1).first.map { ($0.first?.isWhitespace ?? false) && !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? false
            let value = HarnessActivation.scalar(raw)
            let openQuote = (raw.first == "\"" || raw.first == "'") && value == raw
            if raw.isEmpty || raw.hasPrefix("|") || raw.hasPrefix(">") || continued || openQuote { return nil }
            values[key] = value
        }
        guard let description = values["description"] else {
            return min(firstNonEmptyLine() + (values["when_to_use"]?.count ?? 0), listingCap)
        }
        return min(description.count + (values["when_to_use"]?.count ?? 0), listingCap)
    }

    // MARK: Power

    /// Hooks and MCP servers come from the item's flow entries, so `power` and `loading` read the same parse.
    private static func power(_ item: BaselineItem, _ entries: [FlowEntry]) -> Set<PowerSignal>? {
        var signals = Set<PowerSignal>()
        var untold = item.kind == .plugin
        for file in item.files where scriptExtensions.contains((file.relativePath as NSString).pathExtension.lowercased()) {
            signals.insert(.runsCommands)
        }
        if item.kind == .settingsHooksAndMCP {
            let read = entryPower(entries)
            signals.formUnion(read.signals)
            untold = untold || read.untold
        }
        return signals.isEmpty && untold ? nil : signals
    }

    /// Power read from hook and MCP server entries, and how many servers have a `command` or `url` key.
    static func entryPower(_ entries: [FlowEntry]) -> (signals: Set<PowerSignal>, untold: Bool, servers: Int) {
        var signals = Set<PowerSignal>(), untold = false, servers = 0
        for entry in entries {
            switch entry.role {
            case .hook: signals.insert(.runsCommands)
            case .mcpServer:
                let command = entry.serverKeys.contains("command"), url = entry.serverKeys.contains("url")
                if command { signals.insert(.startsProgram) }
                if url { signals.insert(.reachesNetwork) }
                if command || url { servers += 1 } else { untold = true }
            // A settings file that couldn't be parsed is one `.settings` entry.
            default: untold = true
            }
        }
        return (signals, untold, servers)
    }

    // MARK: Change

    private static func change(_ item: BaselineItem, _ findings: [BaselineFinding], updated: Set<String>) -> [ChangeSignal] {
        var signals = Set<ChangeSignal>()
        for finding in findings where finding.itemIDs.first == item.id {
            switch finding.kind {
            case .new: signals.insert(.newSinceReview)
            case .changed:
                signals.insert(.changedSinceReview)
                // One id: the item changed in the same version folder, not moved by an update. A plugin updated in
                // place explains the change, so it isn't a quiet one.
                if finding.itemIDs.count == 1, let key = item.origin?.key, !updated.contains(key) { signals.insert(.changedWithoutPluginUpdate) }
            default: break
            }
        }
        if let key = item.origin?.key, updated.contains(key) { signals.insert(.pluginUpdatedSinceReview) }
        return signals.sorted()
    }
}
