import Foundation

/// Where a plugin item came from: the marketplace and plugin it was cached under, and the installed version
/// when Claude Code's installed-plugin list names one. Not part of an item's id or content hash.
public struct ItemOrigin: Codable, Sendable, Hashable {
    public let marketplace: String
    public let plugin: String
    /// nil = unknown.
    public let version: String?
    public var key: String { "\(plugin)@\(marketplace)" }

    public init(marketplace: String, plugin: String, version: String?) {
        self.marketplace = marketplace; self.plugin = plugin; self.version = version
    }
}

/// Claude Code's installed-plugin list (`~/.claude/plugins/installed_plugins.json`), read in memory through the
/// bounded read. Only `version` and `installPath` of user-scope entries are kept (`scope` only selects them); every other field is ignored.
public struct InstalledPlugins: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let version: String?
        public let installPath: String
    }

    /// Key "plugin@marketplace"; user-scope entries only; the first one wins.
    public let entries: [String: Entry]
    public static let maxBytes = 1_048_576

    /// nil: missing, unreadable, too large, or not JSON.
    public static func read(home: URL) -> InstalledPlugins? {
        let path = home.appendingPathComponent(".claude/plugins/installed_plugins.json").path
        guard case .success(let data) = BoundedFile.read(path, cap: maxBytes),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let plugins = root["plugins"] as? [String: Any] else { return nil }
        var entries: [String: Entry] = [:]
        for (key, value) in plugins {
            guard let list = value as? [[String: Any]] else { continue }
            for item in list where item["scope"] as? String == "user" {
                guard let installPath = item["installPath"] as? String else { continue }
                entries[key] = Entry(version: item["version"] as? String, installPath: installPath)
                break
            }
        }
        return InstalledPlugins(entries: entries)
    }
}
