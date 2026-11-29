import Foundation

/// One installed configuration profile, reduced to the fields the 2026-11-29 decision allows. Kept in memory
/// only: never written to the journal, the exposure baseline, confirmed answers or the diagnostic export.
public struct ConfigurationProfileSummary: Equatable, Sendable, Identifiable {
    public enum Scope: String, Sendable { case device = "This Mac", user = "A user account" }
    public let displayName: String
    public let organization: String?
    public let identifier: String
    public let installDate: Date?
    /// Device-level or user-level. The user's name is dropped.
    public let scope: Scope
    /// Labels from `ExposureReader.restrictionKeys` that a Restrictions payload sets to false, in catalogue order.
    public let restricts: [String]
    public var id: String { scope.rawValue + "\u{0}" + identifier + "\u{0}" + displayName }
}

/// Parses `profiles show -type configuration -all -output stdout-xml`. The key names below come from
/// administrator scripts, not Apple documentation (only `_computerLevel` is in `man profiles`); they are
/// unverified on macOS 27 (spec, open gate 2). Every other key is dropped unread.
public enum ConfigurationProfiles {
    public static let maxProfiles = 200
    public static let maxLength = 200
    static let restrictionsPayload = "com.apple.applicationaccess"

    /// nil when the output isn't the expected shape or any entry can't be read, so a misread or a partial list
    /// never looks like "no profiles" or like the complete list.
    public static func parse(_ data: Data) -> [ConfigurationProfileSummary]? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        var found: [ConfigurationProfileSummary] = []
        for owner in root.keys.sorted() {
            guard let list = root[owner] as? [Any] else { return nil }
            let scope: ConfigurationProfileSummary.Scope = owner == "_computerLevel" ? .device : .user
            for entry in list {
                guard found.count < maxProfiles, let profile = entry as? [String: Any],
                      let name = text(profile["ProfileDisplayName"]), let identifier = text(profile["ProfileIdentifier"]) else { return nil }
                found.append(ConfigurationProfileSummary(
                    displayName: name, organization: text(profile["ProfileOrganization"]), identifier: identifier,
                    installDate: date(profile["ProfileInstallDate"]), scope: scope, restricts: restricted(profile["ProfileItems"])))
            }
        }
        return found
    }

    /// Profiles whose payload sets the restriction behind `label` to false.
    public static func profiles(restricting label: String, in profiles: [ConfigurationProfileSummary]) -> [ConfigurationProfileSummary] {
        profiles.filter { $0.restricts.contains(label) }
    }

    private static func restricted(_ items: Any?) -> [String] {
        guard let items = items as? [Any] else { return [] }
        var falseKeys = Set<String>()
        for case let item as [String: Any] in items where item["PayloadType"] as? String == restrictionsPayload {
            guard let content = item["PayloadContent"] as? [String: Any] else { continue }
            for entry in ExposureReader.restrictionKeys {
                if let number = content[entry.key] as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID(), !number.boolValue {
                    falseKeys.insert(entry.key)
                }
            }
        }
        return ExposureReader.restrictionKeys.filter { falseKeys.contains($0.key) }.map(\.label)
    }

    private static func text(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxLength))
    }

    private static func date(_ value: Any?) -> Date? {
        if let date = value as? Date { return date }
        guard let string = value as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter.date(from: string)
    }
}
