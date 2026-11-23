import Foundation

public enum PluginState: String, Sendable { case on, off, unknown }

/// Which Claude Code plugins are turned on: the `enabledPlugins` booleans of `~/.claude/settings.json`. The file
/// may hold secrets, so it is parsed in memory through the bounded read and nothing but those booleans is kept.
public struct PluginEnablement: Sendable, Equatable {
    public let readable: Bool
    /// Key "plugin@marketplace".
    public let values: [String: Bool]

    public static let unread = PluginEnablement(readable: false, values: [:])

    public static func read(home: URL) -> PluginEnablement {
        let path = home.appendingPathComponent(".claude/settings.json").path
        guard case .success(let data) = BoundedFile.read(path, cap: BaselineCapture.maxSettingsBytes),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .unread }
        var values: [String: Bool] = [:]
        if let enabled = root["enabledPlugins"] as? [String: Any] {
            for (key, value) in enabled {
                guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { continue }
                values[key] = number.boolValue
            }
        }
        return PluginEnablement(readable: true, values: values)
    }

    public func state(_ origin: ItemOrigin) -> PluginState {
        guard readable, let value = values[origin.key] else { return .unknown }
        return value ? .on : .off
    }
}
