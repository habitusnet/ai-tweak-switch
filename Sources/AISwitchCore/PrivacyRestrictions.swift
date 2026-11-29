import Foundation

/// Privacy and AI-adjacent restriction keys a configuration profile can force (0.8). Read-only, like the
/// twelve Apple Intelligence keys in `ExposureReader.restrictionKeys`, and kept in their own reader so the
/// two lists, and their evidence, stay separate.
///
/// Evidence (docs/EXPOSURE_MAP.md, "Privacy restriction keys"): each key is listed for macOS in Apple's published
/// schema (apple/device-management, `mdm/profiles/com.apple.applicationaccess.yaml`, read 2026-11-29) and present
/// in macOS 27.2.1's restrictions handler. The two dictation keys are deprecated there as of macOS 26.4 in favour of
/// declarative Intelligence settings. Labels follow Apple's titles and claim no effect on macOS 27.
extension ExposureReader {
    /// A key, the value a profile forces to restrict the feature, and the label shown when it does.
    public struct PrivacyRestrictionKey: Equatable, Sendable {
        public let key: String
        /// `false` for `allow…` keys; `true` for `force…` keys.
        public let restrictingValue: Bool
        public let label: String
    }

    public static let privacyRestrictionKeys: [PrivacyRestrictionKey] = [
        .init(key: "allowDictation", restrictingValue: false, label: "Dictation"),
        .init(key: "forceOnDeviceOnlyDictation", restrictingValue: true, label: "Dictation on this Mac only"),
        .init(key: "allowDiagnosticSubmission", restrictingValue: false, label: "Diagnostics sharing"),
        .init(key: "allowSpotlightInternetResults", restrictingValue: false, label: "Siri Suggestions in Spotlight"),
    ]

    /// Labels of the keys a profile forces in their restricting direction. A value the user could change is
    /// not a profile restriction, so only forced values count; a forced value that is not a Boolean makes the
    /// whole reading nil (Unknown), so a list that may be missing a restriction never looks complete.
    public static func privacyRestricted(read: (String) -> (value: Any?, forced: Bool)) -> [String]? {
        var labels: [String] = []
        for entry in privacyRestrictionKeys {
            let reading = read(entry.key)
            guard reading.forced else { continue }
            guard let value = boolean(reading.value) else { return nil }
            if value == entry.restrictingValue { labels.append(entry.label) }
        }
        return labels
    }

    /// The live reading: one synchronize of the restrictions domain, then forced values only.
    static func capturePrivacyRestrictions() -> [String]? {
        let id = restrictionsDomain as CFString
        CFPreferencesAppSynchronize(id)
        return privacyRestricted { key in
            (CFPreferencesCopyAppValue(key as CFString, id), CFPreferencesAppValueIsForced(key as CFString, id))
        }
    }
}
