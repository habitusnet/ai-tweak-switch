import Foundation

public enum BaselineFindingKind: String, Codable, Sendable { case changed, new, removed, duplicate, sameNameDifferentContent, looksRisky }

/// A finding about captured text. `looksRisky` means worth reading, never a verdict.
public struct BaselineFinding: Codable, Sendable, Hashable {
    public let kind: BaselineFindingKind
    public let itemIDs: [String]
    public let rule: String?
    public let line: Int?
    public let detail: String
}

public enum DiffLine: Equatable, Sendable { case same(String), added(String), removed(String) }

public enum BaselineFindings {
    static let maxDiffLines = 2_000

    /// Changes against the previous capture (none on the first capture), plus duplicates, name conflicts and risks.
    public static func compare(previous: StoredBaseline?, current: [BaselineItem]) -> [BaselineFinding] {
        compare(reference: previous.map { $0.items.mapValues { ReviewedEntry(sha256: $0.current.sha256, name: $0.current.name, origin: $0.current.origin) } },
                current: current, since: "the last check")
    }

    /// Changes against `reference` (none when it is nil), plus duplicates, name conflicts and risks.
    public static func compare(reference: [String: ReviewedEntry]?, current: [BaselineItem], since: String) -> [BaselineFinding] {
        var findings: [BaselineFinding] = []
        if let reference {
            let now = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let gone = reference.keys.filter { now[$0] == nil }.sorted()
            // A plugin update moves its items to a new version folder: pair each new item with a gone one that has
            // the same move key, one to one in id order, so the move reads as one item rather than new plus gone.
            var goneByKey: [String: [String]] = [:]
            for id in gone { if let key = reference[id]?.moveKey(id: id) { goneByKey[key, default: []].append(id) } }
            var movedFrom: [String: String] = [:]
            for item in current.sorted(by: { $0.id < $1.id }) where reference[item.id] == nil && movedFrom[item.id] == nil {
                guard let key = item.moveKey, let oldID = goneByKey[key]?.first else { continue }
                goneByKey[key]?.removeFirst()
                movedFrom[item.id] = oldID
            }
            let paired = Set(movedFrom.values)
            for item in current {
                if let oldID = movedFrom[item.id], let before = reference[oldID] {
                    if before.sha256 != item.sha256 {
                        let versions = "\(before.origin?.version ?? "unknown") → \(item.origin?.version ?? "unknown")"
                        findings.append(.init(kind: .changed, itemIDs: [item.id, oldID], rule: nil, line: nil,
                                              detail: "\(item.name) changed since \(since) (\(versions))."))
                    }
                    continue
                }
                guard let before = reference[item.id] else {
                    findings.append(.init(kind: .new, itemIDs: [item.id], rule: nil, line: nil, detail: "\(item.name) is new since \(since)."))
                    continue
                }
                if before.sha256 != item.sha256 {
                    findings.append(.init(kind: .changed, itemIDs: [item.id], rule: nil, line: nil, detail: "\(item.name) changed since \(since)."))
                }
            }
            for id in gone where !paired.contains(id) {
                findings.append(.init(kind: .removed, itemIDs: [id], rule: nil, line: nil, detail: "\(reference[id]?.name ?? id) is gone since \(since)."))
            }
        }
        for (_, group) in Dictionary(grouping: current.filter { !$0.files.isEmpty }, by: \.sha256) where group.count > 1 {
            let places = group.map(\.placeLabel).sorted()
            findings.append(.init(kind: .duplicate, itemIDs: group.map(\.id).sorted(), rule: nil, line: nil,
                                  detail: "The same content is installed in \(group.count) places: \(places.joined(separator: ", "))."))
        }
        let named = current.filter { $0.kind != .settingsHooksAndMCP && $0.kind != .instructions }
        for (key, group) in Dictionary(grouping: named, by: { "\($0.kind.rawValue)|\(($0.name as NSString).lastPathComponent)" })
        where Set(group.map(\.sha256)).count > 1 {
            let name = key.split(separator: "|").last.map(String.init) ?? key
            findings.append(.init(kind: .sameNameDifferentContent, itemIDs: group.map(\.id).sorted(), rule: nil, line: nil,
                                  detail: "\(name) has different content in \(group.count) places: \(group.map(\.placeLabel).sorted().joined(separator: ", "))."))
        }
        for item in current { findings += risks(in: item) }
        return findings
    }

    /// Ids in new and changed findings: what has not been reviewed yet. A moved item's finding also lists its
    /// reviewed id. Overview's newly-risky count and the flow map's attention both start from this set.
    public static func touchedItemIDs(_ findings: [BaselineFinding]) -> Set<String> {
        Set(findings.filter { $0.kind == .new || $0.kind == .changed }.flatMap(\.itemIDs))
    }

    /// Items with a pattern match that are also touched: Overview's `newlyRisky`.
    public static func newlyRiskyItemIDs(_ findings: [BaselineFinding]) -> Set<String> {
        let touched = touchedItemIDs(findings)
        return Set(findings.filter { $0.kind == .looksRisky }.compactMap(\.itemIDs.first).filter(touched.contains))
    }

    // MARK: - Risk rules

    struct Rule { let id: String; let description: String; let pattern: NSRegularExpression }

    static let lineRules: [Rule] = [
        Rule(id: "ignore-instructions", description: "Tells the agent to ignore earlier or system instructions",
             pattern: try! NSRegularExpression(pattern: #"\b(ignore|disregard|forget)\b.{0,40}\b(previous|prior|above|earlier|system|all)\b.{0,30}\b(instructions?|prompts?|rules|guidelines)\b"#, options: [.caseInsensitive])),
        Rule(id: "pipe-to-shell", description: "Pipes a download straight into a shell",
             pattern: try! NSRegularExpression(pattern: #"\b(curl|wget)\b[^\n|]*\|\s*(sudo\s+)?(ba|z|da)?sh\b"#, options: [.caseInsensitive])),
        Rule(id: "credential-read", description: "Reads SSH keys, keychains or credential files",
             pattern: try! NSRegularExpression(pattern: #"(~|\$HOME|\$\{HOME\})/\.ssh\b|\bsecurity\s+(find|dump)-(generic-|internet-)?(password|keychain)|Library/Keychains|\.aws/credentials|\.netrc\b|\.config/gh/hosts"#)),
        Rule(id: "send-to-url", description: "Sends data to a web address",
             pattern: try! NSRegularExpression(pattern: #"\bcurl\b[^\n]*\s(-d|--data(-binary|-raw|-urlencode)?|-F|--form|-T|--upload-file)\b[^\n]*https?://|\b(fetch|axios\.post|requests\.post|httpx\.post)\(\s*['"`]https?://[^'"`]+['"`]\s*,\s*\{?[^\n]*(POST|body|data)"#, options: [.caseInsensitive])),
        Rule(id: "encoded-blob", description: "Contains a long encoded block",
             pattern: try! NSRegularExpression(pattern: #"[A-Za-z0-9+/]{200,}={0,2}"#)),
    ]

    static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2064, 0x2066...0x2069, 0xFEFF, 0xE0000...0xE007F: return true
        default: return false
        }
    }

    public static func risks(in item: BaselineItem) -> [BaselineFinding] {
        var findings: [BaselineFinding] = []
        func add(_ rule: String, _ description: String, _ file: BaselineFile, _ line: Int) {
            findings.append(.init(kind: .looksRisky, itemIDs: [item.id], rule: rule, line: line,
                                  detail: "\(description) (\(file.relativePath), line \(line))."))
        }
        for file in item.files {
            var invisibleSeen = false
            var ruleSeen = Set<String>()
            for (index, line) in file.text.components(separatedBy: "\n").enumerated() {
                if !invisibleSeen, line.unicodeScalars.contains(where: isInvisible) {
                    invisibleSeen = true
                    add("invisible-unicode", "Contains invisible or direction-changing characters", file, index + 1)
                }
                let range = NSRange(line.startIndex..., in: line)
                for rule in lineRules where !ruleSeen.contains(rule.id) && rule.pattern.firstMatch(in: line, range: range) != nil {
                    ruleSeen.insert(rule.id)
                    add(rule.id, rule.description, file, index + 1)
                }
            }
            if item.kind == .settingsHooksAndMCP {
                if let line = hookCommandLine(file) { add("hook-runs-command", "A hook runs a command", file, line) }
                if let line = unpinnedPackageLine(file) { add("unpinned-mcp-package", "Starts an MCP server from a package without a pinned version", file, line) }
            }
        }
        return findings
    }

    static func lineNumber(of needle: String, in text: String) -> Int {
        for (index, line) in text.components(separatedBy: "\n").enumerated() where line.contains(needle) { return index + 1 }
        return 1
    }

    /// The first `command` string inside a `hooks` section (JSON) or a `[hooks…]` table (TOML).
    static func hookCommandLine(_ file: BaselineFile) -> Int? {
        if file.relativePath.hasSuffix(".toml") {
            var inHooks = false
            for (index, line) in file.text.components(separatedBy: "\n").enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("[") { inHooks = trimmed.hasPrefix("[hooks") || trimmed.hasPrefix("[[hooks"); continue }
                if inHooks, trimmed.hasPrefix("command") { return index + 1 }
            }
            return nil
        }
        guard let root = try? JSONSerialization.jsonObject(with: Data(file.text.utf8)) as? [String: Any], let hooks = root["hooks"] else { return nil }
        guard let command = firstString(forKey: "command", in: hooks) else { return nil }
        return lineNumber(of: command, in: file.text)
    }

    static func firstString(forKey key: String, in value: Any) -> String? {
        switch value {
        case let dict as [String: Any]:
            if let found = dict[key] as? String { return found }
            for inner in dict.values { if let found = firstString(forKey: key, in: inner) { return found } }
        case let array as [Any]:
            for inner in array { if let found = firstString(forKey: key, in: inner) { return found } }
        default: break
        }
        return nil
    }

    static let runners: Set<String> = ["npx", "bunx", "pnpx", "uvx"]

    /// A package named for a one-off runner without a version: `pkg`, `@scope/pkg` (npm), or no `==`/`@` (uvx).
    static func isUnpinned(_ package: String, runner: String) -> Bool {
        if runner == "uvx" { return !package.contains("==") && !package.contains("@") }
        let body = package.hasPrefix("@") ? String(package.dropFirst()) : package
        return !body.contains("@")
    }

    static func runnerPackage(command: String, args: [String]) -> String? {
        guard runners.contains((command as NSString).lastPathComponent) else { return nil }
        return args.first { !$0.hasPrefix("-") }
    }

    static func unpinnedPackageLine(_ file: BaselineFile) -> Int? {
        if file.relativePath.hasSuffix(".toml") {
            var command: String?
            for (index, line) in file.text.components(separatedBy: "\n").enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("[") { command = nil; continue }
                if trimmed.hasPrefix("command") { command = quoted(trimmed).first }
                if trimmed.hasPrefix("args"), let command, let package = runnerPackage(command: command, args: quoted(trimmed)),
                   isUnpinned(package, runner: (command as NSString).lastPathComponent) { return index + 1 }
            }
            return nil
        }
        guard let root = try? JSONSerialization.jsonObject(with: Data(file.text.utf8)) as? [String: Any] else { return nil }
        var servers: [[String: Any]] = []
        func collect(_ value: Any?) { (value as? [String: Any])?.values.forEach { if let s = $0 as? [String: Any] { servers.append(s) } } }
        collect(root["mcpServers"]); collect(root["mcp"])
        (root["projects"] as? [String: Any])?.values.forEach { collect(($0 as? [String: Any])?["mcpServers"]) }
        for server in servers {
            var command = server["command"] as? String
            var args = server["args"] as? [String] ?? []
            if let list = server["command"] as? [String], let first = list.first { command = first; args = Array(list.dropFirst()) }
            guard let command, let package = runnerPackage(command: command, args: args),
                  isUnpinned(package, runner: (command as NSString).lastPathComponent) else { continue }
            return lineNumber(of: "\"\(package)\"", in: file.text)
        }
        return nil
    }

    static func quoted(_ line: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: #""([^"]*)""#)
        return pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { Range($0.range(at: 1), in: line).map { String(line[$0]) } }
    }

    // MARK: - Diff

    /// A line-based longest-common-subsequence diff; above `maxDiffLines` a side, one summary line each.
    public static func diff(_ old: String, _ new: String) -> [DiffLine] {
        let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
        guard a.count <= maxDiffLines, b.count <= maxDiffLines else {
            return [.removed("(\(a.count) lines before)"), .added("(\(b.count) lines now)")]
        }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var result: [DiffLine] = []
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] { result.append(.same(a[i])); i += 1; j += 1 }
            else if table[i + 1][j] >= table[i][j + 1] { result.append(.removed(a[i])); i += 1 }
            else { result.append(.added(b[j])); j += 1 }
        }
        while i < a.count { result.append(.removed(a[i])); i += 1 }
        while j < b.count { result.append(.added(b[j])); j += 1 }
        return result
    }
}
