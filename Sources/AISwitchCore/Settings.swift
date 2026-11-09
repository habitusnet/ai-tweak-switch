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
        try setSiri(on,
                    write: { try run("/usr/bin/defaults", ["write", siriDomain, siriKey, "-bool", $0 ? "true" : "false"]) },
                    restartAgent: { _ = try? run("/usr/bin/killall", ["Siri"]) },
                    read: siriEnabled)
    }

    /// The write, agent restart, and stored-value readback behind `setSiri(_:)`, with each step injectable so
    /// tests can check the readback rule without a live preference write. A readback that is not exactly the
    /// requested value, including Unknown, throws.
    static func setSiri(_ on: Bool, write: (Bool) throws -> Void, restartAgent: () -> Void, read: () -> Bool?) throws {
        try write(on)
        restartAgent()
        guard read() == on else {
            throw ControlError.message("Siri preference readback did not match. Inspect System Settings before retrying.")
        }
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
    /// true = some feature opted in, false = all present ones opted out, nil = no feature keys or any
    /// feature key that is not a number (the format is undocumented, so "unknown" is an honest answer
    /// rather than "off").
    public static func intelligenceOptedIn(_ values: [String: Any]) -> Bool? {
        var flags: [Bool] = []
        for (key, value) in values where !key.isEmpty && key.allSatisfy(\.isNumber) {
            guard let number = value as? NSNumber else { return nil }
            flags.append(number.boolValue)
        }
        return flags.isEmpty ? nil : flags.contains(true)
    }

    /// The macOS build, such as `26A434`; nil when the system call fails.
    public static func osBuild() -> String? {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    public static func osVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let result = try CommandRunner.run(tool, args)
        guard result.status == 0 else {
            throw ControlError.message("\((tool as NSString).lastPathComponent) failed (\(result.status)): \(result.error.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return result.status
    }
}

/// "Keep Apple Intelligence off": warn whenever it is on, notify once per OS version
/// without attributing the observed setting to an unverified cause.
public enum Guard {
    public static func shouldWarn(keepOff: Bool, optedIn: Bool?) -> Bool {
        keepOff && optedIn == true
    }

    public static func shouldNotify(keepOff: Bool, optedIn: Bool?, os: String, lastNotifiedOS: String?) -> Bool {
        shouldWarn(keepOff: keepOff, optedIn: optedIn) && lastNotifiedOS != os
    }
}
