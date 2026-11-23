import Foundation

/// The effects an item can have, in headline order.
public enum ImpactEffect: Int, CaseIterable, Sendable { case findings, power, change, weight, reach, origin }

/// One effect worded for the screen: an SF Symbol plus words, never colour alone.
public struct ImpactChip: Hashable, Sendable {
    public let effect: ImpactEffect
    public let symbol: String
    public let text: String
    /// Worth attention (`ItemImpact.isNotable`): only a notable value takes its effect's colour; the rest are secondary.
    public let notable: Bool
    public init(effect: ImpactEffect, symbol: String, text: String, notable: Bool = false) {
        self.effect = effect; self.symbol = symbol; self.text = text; self.notable = notable
    }

    /// The symbol of a value that can't be told, in place of the effect's own.
    public static let unknownSymbol = "questionmark.circle"

    /// The symbol every surface uses for an effect.
    public static func symbol(for effect: ImpactEffect) -> String {
        switch effect {
        case .findings: "exclamationmark.triangle"
        case .power: "bolt"
        case .change: "arrow.triangle.2.circlepath"
        case .weight: "gauge.with.dots.needle.33percent"
        case .reach: "scope"
        case .origin: "folder"
        }
    }
}

extension ItemImpact {
    /// "≈ 850 tok", "≈ 3.1k tok".
    static func tokenText(_ tokens: Int) -> String {
        tokens < 1_000 ? "≈ \(tokens) tok" : String(format: "≈ %.1fk tok", Double(tokens) / 1_000)
    }

    /// Every applicable effect, in headline order.
    public func chips(harnessLabel: (String) -> String) -> [ImpactChip] {
        func chip(_ effect: ImpactEffect, _ text: String, unknown: Bool = false) -> ImpactChip {
            ImpactChip(effect: effect, symbol: unknown ? ImpactChip.unknownSymbol : ImpactChip.symbol(for: effect), text: text, notable: isNotable(effect))
        }
        var chips: [ImpactChip] = []
        if let text = findingsText { chips.append(chip(.findings, text)) }
        chips.append(chip(.power, powerText, unknown: power == nil))
        chips.append(chip(.change, changeText, unknown: changeIsUnknown))
        chips.append(chip(.weight, weightText))
        chips.append(chip(.reach, reachText(harnessLabel)))
        chips.append(originChip)
        return chips
    }

    /// Whether an effect's value is worth attention: a finding, any power, any change, an every-session weight
    /// above zero, or reach shared with another agent. Text only, Unchanged, Unknown and Origin are not.
    public func isNotable(_ effect: ImpactEffect) -> Bool {
        switch effect {
        case .findings: !findings.isEmpty
        case .power: !(power ?? []).isEmpty
        case .change: !change.isEmpty
        case .weight: (everySessionTokens ?? 0) > 0
        case .reach: reach.count > 1
        case .origin: false
        }
    }

    /// The first notable chip; Origin when nothing else is notable.
    public func headline(harnessLabel: (String) -> String) -> ImpactChip {
        chips(harnessLabel: harnessLabel).first(where: \.notable) ?? originChip
    }

    /// Comparable value of one effect; nil = Unknown (sorts last).
    public func sortKey(_ effect: ImpactEffect) -> Int? {
        switch effect {
        case .findings: findings.count
        case .power: power.map { $0.map(\.rawValue).max().map { $0 + 1 } ?? 0 }
        // The most pressing signal ranks the item (`change` is sorted most pressing first); unchanged is 0.
        case .change: changeIsUnknown ? nil : change.first.map { 4 - $0.rawValue } ?? 0
        case .weight: everySessionTokens == nil && onUseTokens == nil ? nil : (everySessionTokens ?? 0) + (onUseTokens ?? 0)
        case .reach: reach.count
        case .origin: nil
        }
    }

    private var findingsText: String? {
        guard let first = findings.first else { return nil }
        return "\(findings.count) \(findings.count == 1 ? "rule" : "rules"): \(first)"
    }

    private var powerText: String {
        guard let power else { return "Power unknown" }
        guard let strongest = power.max() else { return "Text only" }
        switch strongest {
        case .reachesNetwork: return "Reaches the network"
        case .startsProgram: return "Starts a program"
        case .runsCommands: return "Runs commands"
        }
    }

    /// Every signal that applies, most pressing first. "Changed without a plugin update" already says the item
    /// changed since review, so "Changed since review" is not repeated beside it.
    private var changeText: String {
        if !change.isEmpty {
            let quiet = change.contains(.changedWithoutPluginUpdate)
            return change.compactMap { signal -> String? in
                switch signal {
                case .newSinceReview: "New since review"
                case .changedWithoutPluginUpdate: "Changed without a plugin update"
                case .changedSinceReview: quiet ? nil : "Changed since review"
                case .pluginUpdatedSinceReview: "Plugin updated since review"
                }
            }.joined(separator: " · ")
        }
        guard !changeIsUnknown, let dates else { return "Change unknown" }
        return "Unchanged since \(dates.lastChanged.formatted(date: .abbreviated, time: .omitted))"
    }

    private var weightText: String {
        var parts: [String] = []
        if let tokens = everySessionTokens, tokens > 0 { parts.append("\(Self.tokenText(tokens)) every session") }
        if let tokens = onUseTokens { parts.append("\(Self.tokenText(tokens)) on use") }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return everySessionTokens == nil && onUseTokens == nil ? "Weight unknown" : "\(Self.tokenText(0)) every session"
    }

    private func reachText(_ harnessLabel: (String) -> String) -> String {
        var text = harnessLabel(harnessID)
        switch loading {
        case .everySession: text += " · always loaded"
        case .atAgentStart: text += " · at start"
        case .onUse: text += " · on use"
        case .unknown: break
        }
        for other in reach where other != harnessID { text += " + \(harnessLabel(other))" }
        return text
    }

    private var originChip: ImpactChip {
        if let origin {
            var text = "\(origin.plugin) (\(origin.marketplace))"
            switch pluginState {
            case .off: text += ", turned off"
            case .unknown: text += ", on or off unknown"
            default: break
            }
            return ImpactChip(effect: .origin, symbol: "shippingbox", text: text)
        }
        let text: String
        switch kind {
        case .settingsHooksAndMCP: text = "Settings file"
        case .instructions: text = "Instruction file"
        default: text = "Your folder"
        }
        return ImpactChip(effect: .origin, symbol: "folder", text: text)
    }
}

/// Orders impacts by one effect. Unknown keys go last in both directions; ties fall back to the item's name.
public enum ImpactSort {
    public static func order(_ impacts: [ItemImpact], by effect: ImpactEffect, ascending: Bool, name: (String) -> String) -> [ItemImpact] {
        func originText(_ impact: ItemImpact) -> String { impact.chips(harnessLabel: { $0 }).first { $0.effect == .origin }?.text.lowercased() ?? "" }
        func tieBreak(_ a: ItemImpact, _ b: ItemImpact) -> Bool {
            name(a.itemID).localizedCaseInsensitiveCompare(name(b.itemID)) == .orderedAscending
        }
        if effect == .origin {
            return impacts.sorted { a, b in
                let (x, y) = (originText(a), originText(b))
                return x == y ? tieBreak(a, b) : (ascending ? x < y : x > y)
            }
        }
        return impacts.sorted { a, b in
            switch (a.sortKey(effect), b.sortKey(effect)) {
            case let (x?, y?): return x == y ? tieBreak(a, b) : (ascending ? x < y : x > y)
            case (nil, nil): return tieBreak(a, b)
            case (nil, _): return false
            case (_, nil): return true
            }
        }
    }
}

/// What a group of items adds up to, worded for the person and for the agent summary.
public struct ImpactSummary: Hashable, Sendable {
    public var line: String
    public var headline: ImpactChip?

    public static func make(_ impacts: [ItemImpact]) -> ImpactSummary {
        // Each part with the effect it belongs to; zero parts are left out.
        var parts: [(effect: ImpactEffect, text: String)] = []
        func add(_ effect: ImpactEffect, _ count: Int, _ text: (Int) -> String) { if count > 0 { parts.append((effect, text(count))) } }

        add(.findings, impacts.filter { !$0.findings.isEmpty }.count) { "\($0) worth reading" }
        add(.power, impacts.filter { !($0.power ?? []).isEmpty }.count) { "\($0) can run commands" }
        add(.power, impacts.reduce(0) { $0 + $1.mcpServers }) { "\($0) MCP \($0 == 1 ? "server" : "servers")" }
        let counted = impacts.filter { $0.pluginState != .off }
        let total = counted.reduce(0) { $0 + ($1.everySessionTokens ?? 0) }
        if total > 0 {
            let prefix = counted.contains { $0.everySessionTokens == nil } ? "at least " : ""
            parts.append((.weight, "\(prefix)\(ItemImpact.tokenText(total)) every session"))
        }
        add(.reach, impacts.filter { $0.reach.count > 1 }.count) { "\($0) shared with other agents" }
        add(.change, impacts.filter { $0.change.contains(.changedWithoutPluginUpdate) }.count) { "\($0) changed without a plugin update" }
        add(.origin, Set(impacts.compactMap { $0.origin?.key }).count) { "\($0) \($0 == 1 ? "plugin" : "plugins")" }

        // "Nothing changed" only when every item is known to be unchanged.
        let unchanged = impacts.allSatisfy { $0.change.isEmpty && !$0.changeIsUnknown }
        let line = parts.isEmpty ? (unchanged ? "No pattern matched, nothing changed." : "No pattern matched.") : parts.map(\.text).joined(separator: " · ")
        let notable = parts.filter { $0.effect != .origin }.min { $0.effect.rawValue < $1.effect.rawValue }
        return ImpactSummary(line: line, headline: notable.map {
            ImpactChip(effect: $0.effect, symbol: ImpactChip.symbol(for: $0.effect), text: $0.text, notable: true)
        })
    }
}
