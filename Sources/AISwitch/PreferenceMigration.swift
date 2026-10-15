import Foundation

/// One-time copy of app preferences from the development bundle identifier.
/// Preferences are stored per bundle identifier, so switching from `local.groot.ai-switch` to the
/// public identifier would otherwise silently reset them. The recovery journal and model files live
/// in Application Support and are unaffected. Notification permission and login registration are
/// granted by macOS per identifier and cannot be carried over; their states are re-observed instead.
enum PreferenceMigration {
    static let legacyDomain = "local.groot.ai-switch"
    /// Only app-owned keys; window/split-view state and other system-written keys are not copied.
    static let keys = ["keepIntelligenceOff", "modelLibrary", "generationPresets.v1", "notifiedOS"]
    static let marker = "migratedPreferences.local.groot.ai-switch"

    /// The legacy preferences, or nil when running under the legacy identifier itself.
    static func legacyDefaults(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> UserDefaults? {
        guard bundleIdentifier != legacyDomain else { return nil }
        return UserDefaults(suiteName: legacyDomain)
    }

    /// Copies each known key that the current domain lacks, at most once. Never overwrites a current
    /// value and leaves the legacy domain untouched so the previous build keeps working.
    @discardableResult
    static func run(from legacy: UserDefaults, to current: UserDefaults) -> [String] {
        guard !current.bool(forKey: marker) else { return [] }
        let copied = keys.filter { key in
            guard current.object(forKey: key) == nil, let value = legacy.object(forKey: key) else { return false }
            current.set(value, forKey: key)
            return true
        }
        current.set(true, forKey: marker)
        return copied
    }
}
