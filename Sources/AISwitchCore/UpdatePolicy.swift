import Foundation

/// The person's answer to the Settings question about update checks (DECISIONS 2026-11-18 and 2026-11-29).
/// Nothing contacts the update feed until the answer is `.allowed`.
public enum UpdateConsent: String, Sendable, CaseIterable {
    case unanswered, allowed, declined
}

/// What this build was packaged with: the feed address and the EdDSA public key from `Info.plist`.
/// A development build without a key has no working updater, and says so.
public struct UpdateConfiguration: Equatable, Sendable {
    /// The one feed the app accepts; `build.sh` writes it as `SUFeedURL`.
    public static let publishedFeedURL = URL(string: "https://aiswitch.toolman.ch/appcast.xml")!
    public static let noKeyReason = "Updates are unavailable in this build: it was packaged without the update signing key. Download new versions from aiswitch.toolman.ch."
    public static let wrongFeedReason = "Updates are unavailable in this build: its update feed isn't the published aiswitch.toolman.ch feed."

    public let feedURL: URL?
    public let publicKey: String?

    public init(feedURL: URL?, publicKey: String?) {
        self.feedURL = feedURL; self.publicKey = publicKey
    }

    /// Reads `SUFeedURL` and `SUPublicEDKey`, the keys Sparkle itself reads.
    public init(infoDictionary: [String: Any]?) {
        let feed = (infoDictionary?["SUFeedURL"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        self.init(feedURL: feed, publicKey: infoDictionary?["SUPublicEDKey"] as? String)
    }

    /// An Ed25519 public key is 32 bytes; Sparkle stores it base64-encoded.
    public static func isValidPublicKey(_ key: String?) -> Bool {
        guard let key, let data = Data(base64Encoded: key) else { return false }
        return data.count == 32
    }

    public var unavailableReason: String? {
        guard Self.isValidPublicKey(publicKey) else { return Self.noKeyReason }
        guard feedURL == Self.publishedFeedURL else { return Self.wrongFeedReason }
        return nil
    }
    public var isAvailable: Bool { unavailableReason == nil }
}

/// Whether the updater may run and check, from the build and the person's answers.
public struct UpdatePolicy: Equatable, Sendable {
    public static let consentReason = "Allow update checks in Settings first."

    public let consent: UpdateConsent
    public let automaticChecks: Bool
    public let configuration: UpdateConfiguration

    public init(consent: UpdateConsent, automaticChecks: Bool, configuration: UpdateConfiguration) {
        self.consent = consent; self.automaticChecks = automaticChecks; self.configuration = configuration
    }

    /// Why Check for Updates is unavailable; nil when a check may be made.
    public var checkDisabledReason: String? {
        configuration.unavailableReason ?? (consent == .allowed ? nil : Self.consentReason)
    }
    public var mayCheck: Bool { checkDisabledReason == nil }
    /// Sparkle starts only once checks are allowed, so an unanswered question never reaches its scheduler.
    public var shouldStartUpdater: Bool { mayCheck }
    public var checksAutomatically: Bool { mayCheck && automaticChecks }
}

/// Why an update may not quit and replace AI Switch right now.
public enum UpdatePostponement {
    /// Nil when nothing is in progress. `work` is the current inference phase's label, when one runs.
    public static let quittingReason = "AI Switch is stopping work before quitting."

    public static func reason(busy: Bool, quitting: Bool, work: String?) -> String? {
        if quitting { return quittingReason }
        guard busy else { return nil }
        let what = work.map { "\($0.lowercased()) finishes" } ?? "the current change finishes"
        return "The update waits until \(what). AI Switch doesn't quit for an update while a change, download or generation is in progress."
    }
}

extension UpdatePostponement {
    /// The postponed-install alert. While quitting, the held install ends with the app, so it says when the update
    /// comes back rather than pointing to an Install button that won't be there (eng review R15).
    public static func alertText(reason: String) -> String {
        if reason == quittingReason {
            return reason + " The update isn't installed now; it will be offered again at the next update check after AI Switch reopens."
        }
        return reason + " Install it from Settings or the menu bar once the work finishes."
    }
}

/// Holds Sparkle's install handler while work runs. The handler runs only when the person asks again
/// and nothing is busy; it never resumes by itself.
public struct UpdateInstallGate {
    private var handler: (() -> Void)?
    public private(set) var reason: String?

    public init() {}

    public var hasPendingInstall: Bool { handler != nil }

    /// Returns true (postpone) and keeps `install` when `blocker` names work in progress.
    public mutating func postpone(blocker: String?, install: @escaping () -> Void) -> Bool {
        guard let blocker else { return false }
        handler = install; reason = blocker
        return true
    }

    /// The kept handler, once, if nothing blocks; nil otherwise.
    public mutating func takeHandler(blocker: String?) -> (() -> Void)? {
        guard blocker == nil, let pending = handler else { return nil }
        handler = nil; reason = nil
        return pending
    }
}

/// The two update answers in `UserDefaults`. Sparkle keeps its own `SU*` keys beside them.
public struct UpdatePreferences {
    public static let consentKey = "updateConsent"
    public static let automaticChecksKey = "updateAutomaticChecks"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var consent: UpdateConsent {
        get { defaults.string(forKey: Self.consentKey).flatMap(UpdateConsent.init(rawValue:)) ?? .unanswered }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Self.consentKey)
            if newValue != .allowed { defaults.set(false, forKey: Self.automaticChecksKey) }
        }
    }
    public var automaticChecks: Bool {
        get { defaults.bool(forKey: Self.automaticChecksKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.automaticChecksKey) }
    }
}
