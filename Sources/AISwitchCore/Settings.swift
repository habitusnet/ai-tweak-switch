import Foundation

/// Reads and (for Siri only) writes the system preferences behind the two switches.
public enum SystemSettings {
    public static let siriDomain = "com.apple.assistant.support"
    public static let siriKey = "Assistant Enabled"
    public static let optInDomain = "com.apple.CloudSubscriptionFeatures.optIn"
    /// Deep link to System Settings → Apple Intelligence & Siri.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!

    public static func siriEnabled() -> Bool? {
        CFPreferencesAppSynchronize(siriDomain as CFString)
        let v = CFPreferencesCopyAppValue(siriKey as CFString, siriDomain as CFString)
        return (v as? NSNumber)?.boolValue
    }

    /// Flip Siri through `defaults` (so cfprefsd sees it) and restart the Siri agent so it rereads.
    public static func setSiri(_ on: Bool) throws {
        try run("/usr/bin/defaults", ["write", siriDomain, siriKey, "-bool", on ? "true" : "false"])
        _ = try? run("/usr/bin/killall", ["Siri"])
    }

    public static func optInValues() -> [String: Any] {
        let id = optInDomain as CFString
        CFPreferencesAppSynchronize(id)
        guard let keys = CFPreferencesCopyKeyList(id, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String],
              let dict = CFPreferencesCopyMultiple(keys as CFArray, id, kCFPreferencesCurrentUser,
                                                   kCFPreferencesAnyHost) as? [String: Any]
        else { return [:] }
        return dict
    }

    /// Apple Intelligence opt-in, read from the numeric feature keys of the opt-in domain.
    /// true = some feature opted in, false = all present ones opted out, nil = no feature keys
    /// (the format is undocumented, so "unknown" is an honest answer rather than "off").
    public static func intelligenceOptedIn(_ values: [String: Any]) -> Bool? {
        let flags = values.filter { $0.key.allSatisfy(\.isNumber) }.compactMap { ($0.value as? NSNumber)?.boolValue }
        return flags.isEmpty ? nil : flags.contains(true)
    }

    public static func osVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
}

/// "Keep Apple Intelligence off": warn whenever it is on, notify once per OS version
/// (an update is what silently turns it back on).
public enum Guard {
    public static func shouldWarn(keepOff: Bool, optedIn: Bool?) -> Bool {
        keepOff && optedIn == true
    }

    public static func shouldNotify(keepOff: Bool, optedIn: Bool?, os: String, lastNotifiedOS: String?) -> Bool {
        shouldWarn(keepOff: keepOff, optedIn: optedIn) && lastNotifiedOS != os
    }
}
