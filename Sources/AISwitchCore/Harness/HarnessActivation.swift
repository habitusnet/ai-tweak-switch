import Foundation

/// When a coding agent can use an item, as read from the item's own captured text. Each rule is checked
/// against the publisher's documentation (`docs/THIRD_PARTY_FACTS.md`, "When harness items act"); anything
/// no rule covers is `.unknown`, never a guess.
public enum Activation: Hashable, Sendable {
    case alwaysInContext, onEvents([String]), onEventsOnceTrusted([String]), atAgentStart, atAgentStartInProject, modelPicks, youCall, youOrModelCall, modelStarts, unknown

    public var title: String {
        switch self {
        case .alwaysInContext: "Always in context"
        case .onEvents: "On events, without asking"
        case .onEventsOnceTrusted: "On events, once you trust it"
        case .atAgentStart: "When the agent starts"
        case .atAgentStartInProject: "When the agent starts in that project"
        case .modelPicks: "When the model picks it"
        case .youCall: "When you call it"
        case .youOrModelCall: "When you or the model call it"
        case .modelStarts: "When the model starts it"
        case .unknown: "Unknown"
        }
    }

    /// The hook events an on-events activation names; empty for every other activation.
    public var events: [String] {
        switch self {
        case .onEvents(let events), .onEventsOnceTrusted(let events): events
        default: []
        }
    }
}

public enum EntryRole: String, Sendable { case instructions, skill, agent, command, hook, mcpServer, settings }

/// One thing an item gives the agent. A settings file splits into one entry per hook event and MCP server,
/// each pointing back to its file item for status, findings and diff; every other item is one entry.
public struct FlowEntry: Hashable, Sendable, Identifiable {
    public let id: String
    public let itemID: String
    public let label: String
    public let role: EntryRole
    public let activation: Activation
    /// For an MCP server, the keys of its captured block (such as `command` or `url`); empty for every other entry.
    public let serverKeys: Set<String>

    public init(id: String, itemID: String, label: String, role: EntryRole, activation: Activation, serverKeys: Set<String> = []) {
        self.id = id; self.itemID = itemID; self.label = label; self.role = role; self.activation = activation
        self.serverKeys = serverKeys
    }
}

public enum HarnessActivation {
    static let claudeCode = "claude-code", codex = "codex-cli", opencode = "opencode"
    /// Harnesses whose documentation says their user instruction file is read at the start of every session.
    static let instructionHarnesses: Set<String> = [claudeCode, codex, opencode]

    /// Pure: reads only the captured text already on the item.
    public static func entries(for item: BaselineItem) -> [FlowEntry] {
        switch item.kind {
        case .settingsHooksAndMCP: return settingsEntries(item)
        case .instructions: return [single(item, .instructions, instructionHarnesses.contains(item.harnessID) ? .alwaysInContext : .unknown)]
        case .skill: return [single(item, .skill, skillActivation(item))]
        case .command: return [single(item, .command, commandActivation(item))]
        case .agent: return [single(item, .agent, agentActivation(item))]
        case .plugin: return [single(item, .settings, .unknown)]
        }
    }

    private static func single(_ item: BaselineItem, _ role: EntryRole, _ activation: Activation) -> FlowEntry {
        FlowEntry(id: item.id, itemID: item.id, label: item.name, role: role, activation: activation)
    }

    // MARK: Skills, commands, agents

    private static func file(_ item: BaselineItem, named name: String) -> BaselineFile? {
        item.files.first { $0.relativePath.lowercased() == name.lowercased() }
    }

    private static func skillActivation(_ item: BaselineItem) -> Activation {
        guard let skillFile = file(item, named: "SKILL.md") else { return .unknown }
        switch item.harnessID {
        case claudeCode: return claudeInvocation(frontmatter(skillFile.text))
        case codex:
            // `policy.allow_implicit_invocation: false` in agents/openai.yaml leaves only explicit `$skill` calls.
            let policy = file(item, named: "agents/openai.yaml")?.text ?? ""
            guard let off = implicitInvocationOff(policy) else { return .unknown }
            return off ? .youCall : .youOrModelCall
        default: return .unknown
        }
    }

    private static func commandActivation(_ item: BaselineItem) -> Activation {
        switch item.harnessID {
        case claudeCode:
            guard let text = item.files.first?.text else { return .unknown }
            return claudeInvocation(frontmatter(text))
        // Codex 0.117.0 removed custom prompts (docs/THIRD_PARTY_FACTS.md), and the capture doesn't know which
        // Codex reads them, so a leftover prompt file is listed but not claimed callable.
        case codex: return .unknown
        case opencode: return .youCall
        default: return .unknown
        }
    }

    private static func agentActivation(_ item: BaselineItem) -> Activation {
        switch item.harnessID {
        case claudeCode: return .modelStarts
        case opencode:
            // Only a subagent is started by the model; a primary agent (the default) is one the person runs.
            guard let text = item.files.first?.text else { return .unknown }
            return frontmatter(text)["mode"]?.lowercased() == "subagent" ? .modelStarts : .unknown
        default: return .unknown
        }
    }

    /// A YAML boolean: missing reads as the default, a value that isn't `true` or `false` as nil.
    private static func flag(_ value: String?, default fallback: Bool) -> Bool? {
        guard let value else { return fallback }
        switch value.lowercased() {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    /// Claude Code skills and command files share these two fields; both set leaves no one who can call it.
    /// A field set to something other than a boolean can't be read, so the activation is Unknown.
    private static func claudeInvocation(_ fields: [String: String]) -> Activation {
        guard let modelOff = flag(fields["disable-model-invocation"], default: false),
              let userOn = flag(fields["user-invocable"], default: true) else { return .unknown }
        let userOff = !userOn
        switch (modelOff, userOff) {
        case (true, true): return .unknown
        case (true, false): return .youCall
        case (false, true): return .modelPicks
        case (false, false): return .youOrModelCall
        }
    }

    /// `allow_implicit_invocation` read only inside the top-level `policy:` block: true when it is `false`, false
    /// when it is missing or `true`, nil when it is set to something else.
    static func implicitInvocationOff(_ yaml: String) -> Bool? {
        var inPolicy = false
        for line in yaml.components(separatedBy: .newlines) {
            guard let first = line.first, !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") else { continue }
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if !first.isWhitespace {
                inPolicy = parts.first == "policy" && (parts.count < 2 || scalar(parts[1]).isEmpty)
                continue
            }
            guard inPolicy, parts.count == 2, parts[0] == "allow_implicit_invocation" else { continue }
            return flag(scalar(parts[1]), default: true).map(!)
        }
        return false
    }

    /// The leading `---` block, `key: value` lines only; indented, list and unterminated content is ignored.
    /// Lines are taken one at a time and reading stops at the closing `---`, so a long body is never split.
    static func frontmatter(_ text: String) -> [String: String] {
        let scalars = text.unicodeScalars
        var start = scalars.first == "\u{FEFF}" ? scalars.index(after: scalars.startIndex) : scalars.startIndex
        var finished = false
        func nextLine() -> String? {
            guard !finished else { return nil }
            let end = scalars[start...].firstIndex(of: "\n") ?? scalars.endIndex
            var line = String(String.UnicodeScalarView(scalars[start..<end]))
            if line.unicodeScalars.last == "\r" { line.unicodeScalars.removeLast() }
            if end == scalars.endIndex { finished = true } else { start = scalars.index(after: end) }
            return line
        }
        guard nextLine()?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        var fields: [String: String] = [:]
        while let line = nextLine() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { return fields }
            guard let first = line.first, !first.isWhitespace, first != "#", first != "-",
                  let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            fields[key] = scalar(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        return [:]
    }

    /// A YAML scalar: a quoted value up to its closing quote, else the text before a ` #` comment, trimmed.
    static func scalar(_ value: String) -> String {
        if let quote = value.first, quote == "\"" || quote == "'" {
            let rest = value.dropFirst()
            guard let close = rest.firstIndex(of: quote) else { return value }
            return String(rest[..<close])
        }
        var text = value
        if text.hasPrefix("#") { return "" }
        if let comment = text.range(of: " #") ?? text.range(of: "\t#") { text = String(text[..<comment.lowerBound]) }
        return text.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Settings, hook and MCP files

    /// Which key a server was listed under. Each harness documents only its own keys.
    enum ServerKey: Sendable { case mcpServers, mcpServersTable, mcpOlder, tomlTable }

    private struct Parsed {
        var hooks: Set<String> = []
        var servers: [(name: String, key: ServerKey, disabled: Bool, keys: Set<String>)] = []
        var projectServers: [(project: String, name: String, keys: Set<String>)] = []
    }

    /// `:` and `%` escaped, so `project:name` ids can't collide (`/a:b` + `c` versus `/a` + `b:c`).
    static func idPart(_ text: String) -> String {
        text.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: ":", with: "%3A")
    }

    private static func settingsEntries(_ item: BaselineItem) -> [FlowEntry] {
        guard let captured = item.files.first else { return [single(item, .settings, .unknown)] }
        let fileName = captured.relativePath
        let parsed = fileName.hasSuffix(".toml") ? parseTOML(captured.text) : parseJSON(captured.text)
        guard let parsed else { return [single(item, .settings, .unknown)] }
        let place = Place(harness: item.harnessID, fileName: fileName, fromPlugin: item.origin != nil)
        var entries: [FlowEntry] = parsed.hooks.sorted().map {
            FlowEntry(id: "\(item.id)#hook:\($0)", itemID: item.id, label: $0, role: .hook,
                      activation: !place.hooksAct ? .unknown : place.hooksNeedTrust ? .onEventsOnceTrusted([$0]) : .onEvents([$0]))
        }
        // One entry per server name: a name listed under two keys keeps the listing the harness documents.
        var servers: [String: FlowEntry] = [:]
        for server in parsed.servers {
            let activation: Activation = place.startingKey == server.key && !server.disabled ? .atAgentStart : .unknown
            let entry = FlowEntry(id: "\(item.id)#mcp:\(idPart(server.name))", itemID: item.id, label: server.name, role: .mcpServer,
                                  activation: activation, serverKeys: server.keys)
            if let existing = servers[server.name], existing.activation != .unknown { continue }
            servers[server.name] = entry
        }
        entries += servers.keys.sorted().compactMap { servers[$0] }
        var seenProjects = Set<String>()
        entries += parsed.projectServers.sorted { ($0.project, $0.name) < ($1.project, $1.name) }.compactMap {
            let id = "\(item.id)#mcp:\(idPart($0.project)):\(idPart($0.name))"
            guard seenProjects.insert(id).inserted else { return nil }
            return FlowEntry(id: id, itemID: item.id, label: $0.name, role: .mcpServer,
                             activation: place.projectServersStart ? .atAgentStartInProject : .unknown, serverKeys: $0.keys)
        }
        return entries.isEmpty ? [single(item, .settings, .unknown)] : entries
    }

    /// Which documented place a settings file is, and so which of its entries the harness acts on.
    private struct Place {
        let hooksAct: Bool, projectServersStart: Bool
        /// Codex runs a non-managed hook only after the person reviews and trusts it, which the text doesn't show.
        var hooksNeedTrust = false
        /// The one server key this harness documents for this file; servers under any other key read Unknown.
        let startingKey: ServerKey?

        init(harness: String, fileName: String, fromPlugin: Bool) {
            switch harness {
            case HarnessActivation.claudeCode where fromPlugin:
                // A plugin's hooks/hooks.json and .mcp.json.
                hooksAct = fileName == "hooks.json"; projectServersStart = false
                startingKey = fileName == ".mcp.json" ? .mcpServers : nil
            case HarnessActivation.claudeCode:
                // Hooks live in settings.json; user and per-project (local scope) MCP servers in ~/.claude.json.
                hooksAct = fileName == "settings.json"; projectServersStart = fileName == ".claude.json"
                startingKey = fileName == ".claude.json" ? .mcpServers : nil
            case HarnessActivation.codex:
                hooksAct = fileName == "hooks.json" || fileName == "config.toml"; projectServersStart = false; hooksNeedTrust = true
                startingKey = fileName == "config.toml" ? .tomlTable : nil
            case HarnessActivation.opencode:
                hooksAct = false; projectServersStart = false; startingKey = .mcpServersTable
            default:
                hooksAct = false; projectServersStart = false; startingKey = nil
            }
        }
    }

    private static func parseJSON(_ text: String) -> Parsed? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        var parsed = Parsed()
        if let hooks = root["hooks"] as? [String: Any] { parsed.hooks = Set(hooks.keys) }
        func keys(_ block: Any) -> Set<String> { Set(((block as? [String: Any]) ?? [:]).keys) }
        if let servers = root["mcpServers"] as? [String: Any] {
            parsed.servers += servers.map { ($0.key, .mcpServers, false, keys($0.value)) }
        }
        if let mcp = root["mcp"] as? [String: Any] {
            if let servers = mcp["servers"] as? [String: Any] {
                parsed.servers += servers.map { ($0.key, .mcpServersTable, ($0.value as? [String: Any])?["disabled"] as? Bool == true, keys($0.value)) }
            } else {
                parsed.servers += mcp.compactMap { $0.value is [String: Any] ? ($0.key, .mcpOlder, false, keys($0.value)) : nil }
            }
        }
        if let projects = root["projects"] as? [String: Any] {
            for (project, value) in projects {
                guard let servers = (value as? [String: Any])?["mcpServers"] as? [String: Any] else { continue }
                parsed.projectServers += servers.map { (project, $0.key, keys($0.value)) }
            }
        }
        return parsed
    }

    /// The table headers `SettingsExtractor.extractTOML` keeps: `[mcp_servers.<name>…]` and `[hooks.<event>…]`
    /// (or `[[…]]`), plus the bare keys of a server's own table (its `enabled = false` line among them).
    private static func parseTOML(_ text: String) -> Parsed? {
        let header = try! NSRegularExpression(pattern: #"^\s*\[\[?\s*([^\]]+?)\s*\]\]?\s*(#.*)?$"#)
        var parsed = Parsed()
        var servers: [String] = []
        var disabled: Set<String> = []
        var serverKeys: [String: Set<String>] = [:]
        var currentServer: String?
        for line in text.components(separatedBy: .newlines) {
            if let match = header.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line) {
                let components = String(line[range]).replacingOccurrences(of: "\"", with: "").split(separator: ".").map(String.init)
                currentServer = nil
                guard components.count >= 2 else { continue }
                switch components[0] {
                case "mcp_servers":
                    if !servers.contains(components[1]) { servers.append(components[1]) }
                    if components.count == 2 { currentServer = components[1] }
                case "hooks": parsed.hooks.insert(components[1])
                default: continue
                }
                continue
            }
            guard let server = currentServer else { continue }
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == "enabled", parts[1].hasPrefix("false") { disabled.insert(server) }
            if parts.count == 2 { serverKeys[server, default: []].insert(parts[0].replacingOccurrences(of: "\"", with: "")) }
        }
        parsed.servers = servers.map { ($0, .tomlTable, disabled.contains($0), serverKeys[$0] ?? []) }
        return parsed
    }
}
