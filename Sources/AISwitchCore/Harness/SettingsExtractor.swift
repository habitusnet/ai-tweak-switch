import Foundation

/// Keeps only the hook and MCP entries of a harness settings file, redacted. Every other key is dropped
/// unread, so API keys, account data and anything else a settings file holds never reaches the baseline.
public enum SettingsExtractor {
    public static let marker = "<redacted>"
    static let keptJSONKeys: Set<String> = ["mcpServers", "hooks", "mcp"]
    /// Tables whose every value is a secret by construction.
    static let secretContainers: Set<String> = ["env", "headers", "http_headers", "env_http_headers", "environment"]
    static let secretName = try! NSRegularExpression(pattern: #"(token|secret|password|passwd|api[_-]?key|apikey|authorization|credential|cookie)"#, options: [.caseInsensitive])

    /// nil when the file holds no hook or MCP entries. A file named `hooks.json` is all hooks, so it is kept whole (redacted).
    public static func extractJSON(_ data: Data, wholeFile: Bool = false) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var kept: [String: Any] = [:]
        if wholeFile {
            kept = root
        } else {
            for key in keptJSONKeys { if let value = root[key] { kept[key] = value } }
            if let projects = root["projects"] as? [String: Any] {
                var servers: [String: Any] = [:]
                for (project, value) in projects {
                    if let mcp = (value as? [String: Any])?["mcpServers"] as? [String: Any], !mcp.isEmpty { servers[project] = ["mcpServers": mcp] }
                }
                if !servers.isEmpty { kept["projects"] = servers }
            }
        }
        guard !kept.isEmpty, let redacted = redact(kept, secret: false) as? [String: Any],
              let out = try? JSONSerialization.data(withJSONObject: redacted, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(decoding: out, as: UTF8.self)
    }

    static func redact(_ value: Any, secret: Bool) -> Any {
        switch value {
        case let dict as [String: Any]:
            var out: [String: Any] = [:]
            for (key, inner) in dict {
                out[key] = redact(inner, secret: secret || secretContainers.contains(key.lowercased()) || isSecretName(key))
            }
            return out
        case let array as [Any]:
            return array.map { redact($0, secret: secret) }
        case let string as String:
            return secret ? marker : redactString(string)
        case is NSNumber, is NSNull:
            return secret ? marker : value
        default:
            return marker
        }
    }

    static func isSecretName(_ name: String) -> Bool {
        secretName.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
    }

    /// Strips URL userinfo and query, replaces strings that look like credentials, and replaces credential-shaped
    /// spans inside longer strings (a key in a URL path, a header inside a hook command).
    static func redactString(_ string: String) -> String {
        if looksLikeSecret(string) { return marker }
        return redactSpans(redactURL(string))
    }

    static func redactURL(_ string: String) -> String {
        guard string.contains("://"), var parts = URLComponents(string: string) else { return string }
        var changed = false
        if parts.user != nil || parts.password != nil { parts.user = nil; parts.password = nil; changed = true }
        if parts.query != nil || parts.fragment != nil { parts.query = nil; parts.fragment = nil; changed = true }
        guard changed, let scheme = parts.scheme, let host = parts.host else { return string }
        let port = parts.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(marker)@\(host)\(port)\(parts.path)\(string.contains("?") ? "?" + marker : "")"
    }

    /// Credential-shaped spans: known token prefixes, and the value after "Bearer"/"Basic"/"Token".
    static let spanRules: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: #"\b(bearer|basic|token)\s+[^\s'"]+"#, options: [.caseInsensitive]), "$1 \(marker)"),
        (try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9])(sk-|sk_|ghp_|gho_|ghu_|ghs_|github_pat_|xox[abposr]-|AKIA|eyJ|glpat-|hf_)[A-Za-z0-9._\-+=]{8,}"#), marker),
    ]
    static let longToken = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_\-+=])[A-Za-z0-9_\-+=]{32,}(?![A-Za-z0-9_\-+=])"#)

    static func redactSpans(_ string: String) -> String {
        var result = string
        for (rule, template) in spanRules {
            result = rule.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: template)
        }
        for match in longToken.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed() {
            guard let range = Range(match.range, in: result), looksLikeSecret(String(result[range])) else { continue }
            result.replaceSubrange(range, with: marker)
        }
        return result
    }

    static let secretPrefixes = ["sk-", "sk_", "ghp_", "gho_", "ghu_", "ghs_", "github_pat_", "xoxb-", "xoxp-", "xoxa-", "AKIA", "eyJ", "Bearer ", "bearer ", "glpat-", "hf_"]

    static func looksLikeSecret(_ string: String) -> Bool {
        if secretPrefixes.contains(where: string.hasPrefix) { return true }
        guard string.count >= 32, !string.contains("/"), !string.contains(" "), !string.contains(".") else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_+="))
        guard string.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        return string.contains(where: \.isNumber) && string.contains(where: \.isLetter)
    }

    /// Line-based, for the subset of TOML harness settings use; not a general TOML parser. Keeps `[mcp_servers…]`
    /// and `[hooks…]` tables and their key lines up to the next table header.
    public static func extractTOML(_ text: String) -> String? {
        let header = try! NSRegularExpression(pattern: #"^\s*\[\[?\s*([^\]]+?)\s*\]\]?\s*(#.*)?$"#)
        var output: [String] = []
        var keeping = false
        var secretTable = false
        for line in text.components(separatedBy: .newlines) {
            if let match = header.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line) {
                let name = String(line[range]).replacingOccurrences(of: "\"", with: "")
                let components = name.split(separator: ".").map(String.init)
                keeping = ["mcp_servers", "hooks"].contains(components.first ?? "")
                secretTable = components.dropFirst().contains { secretContainers.contains($0.lowercased()) || isSecretName($0) }
                if keeping { output.append(line.trimmingCharacters(in: .whitespaces)) }
                continue
            }
            guard keeping else { continue }
            output.append(redactTOMLLine(line, secretTable: secretTable))
        }
        let kept = output.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return kept.isEmpty ? nil : kept + "\n"
    }

    static func redactTOMLLine(_ line: String, secretTable: Bool) -> String {
        guard let equals = line.firstIndex(of: "=") else { return redactQuotedStrings(line) }
        let key = line[..<equals].trimmingCharacters(in: .whitespaces)
        let bare = key.replacingOccurrences(of: "\"", with: "")
        let parts = bare.split(separator: ".").map(String.init)
        if secretTable || parts.contains(where: { secretContainers.contains($0.lowercased()) || isSecretName($0) }) {
            return "\(key) = \"\(marker)\""
        }
        return "\(key) =" + redactQuotedStrings(String(line[line.index(after: equals)...]))
    }

    /// Redacts each quoted string value that is a credential or a URL with userinfo or a query.
    static func redactQuotedStrings(_ text: String) -> String {
        let quoted = try! NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)"|'([^']*)'"#)
        var result = text
        for match in quoted.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let group = match.range(at: 1).location != NSNotFound ? 1 : 2
            guard let inner = Range(match.range(at: group), in: text), let whole = Range(match.range, in: result) else { continue }
            let redacted = redactString(String(text[inner]))
            if redacted != String(text[inner]) { result.replaceSubrange(whole, with: "\"\(redacted)\"") }
        }
        return result
    }
}
