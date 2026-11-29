import Foundation

/// Observed AI reach on this Mac: features, betas, outside providers, and the data Siri can act on.
/// Every source is undocumented and read-only; readers keep only what the map shows and drop account
/// identifiers. A missing or unreadable source stays nil ("Unknown"), never "Off".
public struct ExposureState: Codable, Equatable, Sendable {
    public struct Provider: Codable, Equatable, Sendable {
        public let name: String
        public let appBundleID: String?
        /// nil when the provider record lists no features, which is Unknown rather than none.
        public let features: [String]?
        public let enabled: Bool?
        public init(name: String, appBundleID: String?, features: [String]?, enabled: Bool?) {
            self.name = name; self.appBundleID = appBundleID; self.features = features; self.enabled = enabled
        }
    }

    public var appleIntelligence: Bool?
    public var siri: Bool?
    /// Raw waitlist status for Siri AI (Beta), such as `notYetQueued`; nil when no record exists.
    public var siriAIBeta: String?
    public var siriAIAppInstalled: Bool
    public var providers: [Provider]?
    public var siriDataReach: [String]
    public var hiddenFromSiriSuggestions: [String]?
    /// Features a configuration profile blocks through restriction keys; empty when none is observed,
    /// nil when a forced restriction value cannot be read.
    public var blockedByProfile: [String]?
    public var dictation: Bool?
    /// Raw "Improve Siri & Dictation" opt-in status; what each number means is not documented.
    public var siriDataSharing: Int?
    /// Names of the AI asset folders that can be listed on disk; nil when the folder can't be listed.
    public var assetFolders: [String]?
    public var assetFolderCount: Int? { assetFolders?.count }
    /// Asset types whose download server a profile forces elsewhere, which stops them downloading;
    /// nil when the asset folders can't be listed, since the asset types to check come from that listing.
    public var downloadOverrides: [String]?
    /// RemoveMacAI's own forced marker. It names the tool's profile; it doesn't prove who installed it.
    /// nil when the marker is forced but its value isn't a Boolean.
    public var removeMacAIMarker: Bool?
    /// Privacy keys a profile forces in their restricting direction (`ExposureReader.privacyRestrictionKeys`);
    /// empty when none is observed, nil when a forced value can't be read.
    public var privacyRestrictions: [String]? = []

    public init(appleIntelligence: Bool?, siri: Bool?, siriAIBeta: String?, siriAIAppInstalled: Bool,
                providers: [Provider]?, siriDataReach: [String], hiddenFromSiriSuggestions: [String]?,
                blockedByProfile: [String]? = [], dictation: Bool? = nil, siriDataSharing: Int? = nil, assetFolders: [String]? = nil,
                downloadOverrides: [String]? = [], removeMacAIMarker: Bool? = false) {
        self.appleIntelligence = appleIntelligence; self.siri = siri; self.siriAIBeta = siriAIBeta
        self.siriAIAppInstalled = siriAIAppInstalled; self.providers = providers
        self.siriDataReach = siriDataReach; self.hiddenFromSiriSuggestions = hiddenFromSiriSuggestions
        self.blockedByProfile = blockedByProfile; self.dictation = dictation; self.siriDataSharing = siriDataSharing
        self.assetFolders = assetFolders; self.downloadOverrides = downloadOverrides; self.removeMacAIMarker = removeMacAIMarker
    }

    /// One group of the map: its rows, the caveat that qualifies them, and where to change them.
    public struct Section: Identifiable, Equatable, Sendable {
        public enum ID: String, Sendable { case apple, providers, siriReach, moreSettings }
        public struct Row: Equatable, Sendable {
            public let readerID: ExposureReaderID
            public let label: String
            public let value: String
            /// Detail of the row above it, such as one provider's extension state.
            public let nested: Bool
            /// The reading, or part of it, could not be read.
            public var isUnknown: Bool { ExposureChange.isUnknown(value) }
            /// Saved at review and compared afterwards. Settings AI Switch can't read never are, and an
            /// asset-folder count that couldn't be taken isn't either (OV5).
            public var isCompared: Bool { !readerID.needsUserCheck && !(readerID == .assetFolders && isUnknown) }
        }
        public let id: ID
        public let title: String
        public let rows: [Row]
        public let note: String
    }

    /// Grouped observations. Labels are stable identifiers for the reviewed baseline, so renaming one
    /// needs an entry in `ExposureBaseline.renamedLabels`.
    public var sections: [Section] {
        func onOff(_ value: Bool?) -> String { value.map { $0 ? "On" : "Off" } ?? "Unknown" }
        typealias Row = Section.Row
        let apple = [
            Row(readerID: .appleIntelligence, label: "Apple Intelligence", value: onOff(appleIntelligence), nested: false),
            Row(readerID: .siriAIBeta, label: "Siri AI (Beta)", value: ExposureReader.betaLabel(siriAIBeta, installed: siriAIAppInstalled), nested: false),
            Row(readerID: .profileRestrictions, label: "Restricted by a configuration profile", value: blockedByProfile.map { $0.isEmpty ? "None" : $0.joined(separator: ", ") } ?? "Unknown", nested: false),
            Row(readerID: .downloadOverrides, label: "Download server set by a profile",
                value: downloadOverrides.map { $0.isEmpty ? "None" : $0.joined(separator: ", ") } ?? "Unknown", nested: false),
            Row(readerID: .removeMacAIMarker, label: "RemoveMacAI marker", value: removeMacAIMarker.map { $0 ? "Found" : "None" } ?? "Unknown", nested: false),
            Row(readerID: .privacyRestrictions, label: "Privacy restrictions set by a profile",
                value: privacyRestrictions.map { $0.isEmpty ? "None" : $0.joined(separator: ", ") } ?? "Unknown", nested: false),
        ]
        var outside = [Row(readerID: .providers, label: "Outside AI providers",
                           value: providers.map { $0.isEmpty ? "None" : $0.map(\.name).joined(separator: ", ") } ?? "Unknown", nested: false)]
        for provider in providers ?? [] {
            let state = provider.enabled.map { $0 ? "Enabled" : "Installed, not enabled" } ?? "Installed; enabled state Unknown"
            outside.append(Row(readerID: .providers, label: "\(provider.name) extension", value: state, nested: true))
            if provider.features?.isEmpty != true {
                outside.append(Row(readerID: .providers, label: "\(provider.name) can be used in",
                                   value: provider.features.map { $0.map(ExposureReader.featureLabel).joined(separator: ", ") } ?? "Unknown", nested: true))
            }
        }
        let reach = [
            Row(readerID: .siri, label: "Siri", value: onOff(siri), nested: false),
            Row(readerID: .siriActions, label: "Siri actions installed for", value: siriDataReach.isEmpty ? "No catalogued system extensions" : siriDataReach.joined(separator: ", "), nested: false),
            Row(readerID: .hiddenFromSuggestions, label: "Apps hidden from Siri suggestions",
                value: hiddenFromSiriSuggestions.map { $0.isEmpty ? "None" : $0.sorted().joined(separator: ", ") } ?? "Unknown", nested: false),
        ]
        var more = [
            Row(readerID: .dictation, label: "Dictation", value: onOff(dictation), nested: false),
            Row(readerID: .siriDataSharing, label: "Improve Siri & Dictation",
                value: siriDataSharing.map { "Observed status: \($0)" } ?? "Unknown", nested: false),
            Row(readerID: .assetFolders, label: "AI asset folders", value: assetFolderCount.map(String.init) ?? "Unknown", nested: false),
        ]
        more += ExposureReaderID.allCases.filter(\.needsUserCheck).map {
            Row(readerID: $0, label: $0.label, value: ExposureSummary.needsChecking, nested: false)
        }
        return [
            Section(id: .apple, title: "Apple features", rows: apple,
                    note: "Read from undocumented preferences. Stored preferences do not verify feature behavior or network privacy. Profile blocks come from restriction profiles; settings applied through device management may not appear."),
            Section(id: .providers, title: "Outside AI providers", rows: outside,
                    note: "Enabled state comes from a system metrics snapshot that can lag System Settings."),
            Section(id: .siriReach, title: "What Siri can reach", rows: reach,
                    note: "Installed system capabilities, not grants to individual apps. Which apps Siri learns from is not readable here; review it under Siri → App Access."),
            Section(id: .moreSettings, title: "More AI settings", rows: more,
                    note: "Settings marked Needs checking are not stored where AI Switch can read them; check them in the pane named for each. The meaning of the Improve Siri & Dictation status number is not documented."),
        ]
    }

    /// Every row of the map, in order.
    public var rows: [Section.Row] { sections.flatMap(\.rows) }

    /// Rows read from this Mac. Settings AI Switch can't read are left out, so they never enter the
    /// reviewed baseline or the change list.
    public var observedRows: [Section.Row] { rows.filter(\.isCompared) }

    /// Ordered label → value pairs; the same strings drive the map and the change list.
    public var observations: [(label: String, value: String)] {
        observedRows.map { (label: $0.label, value: $0.value) }
    }
}

/// Stable identity of the reader behind a map row. Raw values are stored in saved app data, so they never
/// change; a relabelled row keeps its ID. One reader can produce several rows, such as one per provider.
public enum ExposureReaderID: String, Codable, CaseIterable, Sendable {
    case appleIntelligence, siriAIBeta, profileRestrictions, providers, siri, siriActions, hiddenFromSuggestions
    case dictation, siriDataSharing, assetFolders, downloadOverrides, removeMacAIMarker
    case privacyRestrictions
    // Settings stored where AI Switch can't read them (app containers, Screen Time, Full Disk Access);
    // see docs/designs/ai-settings-coverage.md.
    case notificationSummaries, mailSummaries, safariSummaries, writingTools, imageCreation, intelligenceReport, appAccess

    /// Not readable by AI Switch by design; the row reads Needs checking until the user checks it.
    public var needsUserCheck: Bool {
        switch self {
        case .notificationSummaries, .mailSummaries, .safariSummaries, .writingTools, .imageCreation, .intelligenceReport, .appAccess: true
        default: false
        }
    }

    /// On/Off settings counted in the summary line. Lists, statuses, and profile keys are not.
    public var countsInSummary: Bool {
        switch self {
        case .appleIntelligence, .siri, .dictation: true
        default: needsUserCheck
        }
    }

    /// Where the setting is changed. The asset-folder count has no settings pane.
    public var pane: SettingsPane? {
        switch self {
        case .appleIntelligence, .siriAIBeta, .siri, .siriActions, .providers, .hiddenFromSuggestions, .appAccess: .intelligenceAndSiri
        case .writingTools, .imageCreation: .screenTime
        case .dictation: .keyboard
        case .notificationSummaries: .notifications
        case .siriDataSharing: .analytics
        case .intelligenceReport: .privacy
        case .mailSummaries: .mail
        case .safariSummaries: .safari
        case .profileRestrictions, .downloadOverrides, .removeMacAIMarker, .privacyRestrictions: .deviceManagement
        case .assetFolders: nil
        }
    }

    /// The preference or file the reading comes from, for the raw-source disclosure; nil when AI Switch
    /// can't read the setting.
    public var source: String? {
        switch self {
        case .appleIntelligence: "com.apple.CloudSubscriptionFeatures.optIn › numeric feature keys"
        case .siriAIBeta: "com.apple.CloudSubscriptionFeatures.waitlist › waitlistResults (ai.enhanced-siri)"
        case .siri: "com.apple.assistant.support › Assistant Enabled"
        case .siriActions: "/System/Library/ExtensionKit/Extensions › Siri App Intents extensions"
        case .providers: "com.apple.generativepartnerservicesettings › externalProviders, siriExtensionProvidersMetricsSnapshot"
        case .hiddenFromSuggestions: "com.apple.suggestions › AppCanShowSiriSuggestionsBlacklist"
        case .dictation: "com.apple.assistant.support › Dictation Enabled"
        case .siriDataSharing: "com.apple.assistant.support › Siri Data Sharing Opt-In Status"
        case .assetFolders: "/System/Library/AssetsV2/com_apple_MobileAsset_UAF_*"
        case .profileRestrictions: "com.apple.applicationaccess › 12 restriction keys, forced values only"
        case .downloadOverrides: "com.apple.MobileAsset › DownloadServerBaseURLOverride-<asset type>, forced only"
        case .removeMacAIMarker: "io.github.omlahore.removemacai › installed, forced only"
        case .privacyRestrictions: "com.apple.applicationaccess › 4 privacy restriction keys, forced values only"
        default: nil
        }
    }

    /// Row label for a reader with a single row; readers with several rows label them in `sections`.
    var label: String {
        switch self {
        case .notificationSummaries: "Notification summaries"
        case .mailSummaries: "Mail summaries and smart replies"
        case .safariSummaries: "Safari summaries"
        case .writingTools: "Writing Tools"
        case .imageCreation: "Image Playground and Genmoji"
        case .intelligenceReport: "Apple Intelligence Report"
        case .appAccess: "Apps Siri can learn from"
        default: rawValue
        }
    }

    /// The reader behind a label saved by a version-1 baseline, which stored labels only; nil for a label
    /// no reader produced.
    public static func v1(label: String) -> ExposureReaderID? {
        switch ExposureBaseline.renamedLabels[label] ?? label {
        case "Apple Intelligence": .appleIntelligence
        case "Siri AI (Beta)": .siriAIBeta
        case "Restricted by a configuration profile": .profileRestrictions
        case "Outside AI providers": .providers
        case let label where label.hasSuffix(" extension") || label.hasSuffix(" can be used in"): .providers
        case "Siri": .siri
        case "Siri actions installed for": .siriActions
        case "Apps hidden from Siri suggestions": .hiddenFromSuggestions
        default: nil
        }
    }
}

extension ExposureReaderID {
    /// How to check the setting by hand, for the readers AI Switch can't read; nil for observed readers.
    /// Wording follows the panes as of macOS 27.0.1 and is rechecked during packaged-app acceptance.
    public var reviewInstruction: String? {
        switch self {
        case .notificationSummaries: "Check whether notification summaries are on under System Settings › Notifications › Summarize Notifications."
        case .mailSummaries: "Check message summaries and smart replies under Mail › Settings."
        case .safariSummaries: "Check webpage summaries under Safari › Settings."
        case .writingTools: "Check the Writing Tools allowed control under Screen Time › Content & Privacy › Intelligence & Siri."
        case .imageCreation: "Check the Image Creation allowed control under Screen Time › Content & Privacy › Intelligence & Siri."
        case .intelligenceReport: "Check the report under Privacy & Security › Apple Intelligence Report."
        case .appAccess: "Check which apps Siri can learn from under Apple Intelligence & Siri."
        default: nil
        }
    }

    /// The two answers a manual check offers. App Access is per app and reads Yes/No; everything else
    /// reads On/Off. The labels are presentation only: a stored answer stays a Boolean.
    public var answerLabels: (yes: String, no: String) {
        self == .appAccess ? (yes: "Yes", no: "No") : (yes: "On", no: "Off")
    }
}

/// A place where AI settings are changed. Only a verified link opens its pane; any other opens System
/// Settings, and the path names the pane (decision 2A), because opening an unknown pane fails silently.
public enum SettingsPane: String, CaseIterable, Sendable {
    case intelligenceAndSiri, screenTime, keyboard, notifications, analytics, privacy, mail, safari, deviceManagement

    public var title: String {
        switch self {
        case .intelligenceAndSiri: "Apple Intelligence & Siri"
        case .screenTime: "Screen Time"
        case .keyboard: "Keyboard"
        case .notifications: "Notifications"
        case .analytics: "Analytics & Improvements"
        case .privacy: "Privacy & Security"
        case .mail: "Mail"
        case .safari: "Safari"
        case .deviceManagement: "Device Management"
        }
    }

    public var path: String {
        switch self {
        case .intelligenceAndSiri: "System Settings › Apple Intelligence & Siri"
        case .screenTime: "System Settings › Screen Time › Content & Privacy › Intelligence & Siri"
        case .keyboard: "System Settings › Keyboard › Dictation"
        case .notifications: "System Settings › Notifications"
        case .analytics: "System Settings › Privacy & Security › Analytics & Improvements"
        case .privacy: "System Settings › Privacy & Security › Apple Intelligence Report"
        case .mail: "Mail › Settings"
        case .safari: "Safari › Settings"
        case .deviceManagement: "System Settings › General › Device Management"
        }
    }

    /// Settings kept in an app's own Settings window, which AI Switch doesn't open.
    public var inSystemSettings: Bool { self != .mail && self != .safari }

    /// Verified on macOS 27.0.1; every other pane opens System Settings at its default page.
    public var url: URL? { self == .intelligenceAndSiri ? SystemSettings.settingsURL : nil }
}

public enum ExposureReader {
    public static let waitlistDomain = "com.apple.CloudSubscriptionFeatures.waitlist"
    public static let providerDomain = "com.apple.generativepartnerservicesettings"
    public static let suggestionsDomain = "com.apple.suggestions"
    public static let siriAIFeature = "ai.enhanced-siri"
    public static let siriAIAppPath = "/System/Applications/Siri AI.app"
    public static let extensionsPath = "/System/Library/ExtensionKit/Extensions"

    /// Apple's Siri App Intents extensions, named after the data or capability they let Siri act on.
    public static let siriExtensions: [(file: String, label: String)] = [
        ("SiriMessagesAppIntentsExtension.appex", "Messages"),
        ("SiriPhoneAppIntentsExtension.appex", "Phone"),
        ("SiriPhotosAppIntentsExtension.appex", "Photos"),
        ("SiriNotificationsAppIntentsExtension.appex", "Notifications"),
        ("SiriNotebookAppIntentsExtension.appex", "Notebook"),
        ("SiriVideoAppIntents.appex", "Video"),
        ("SiriGeoAppIntentExtension.appex", "Location"),
        ("SiriPlaybackControlAppIntentsExtension.appex", "Media playback"),
    ]

    public static func capture(siri: Bool?, appleIntelligence: Bool?) -> ExposureState {
        let installed = (try? FileManager.default.contentsOfDirectory(atPath: extensionsPath)) ?? []
        let folders = assetFolders()
        var state = ExposureState(
            appleIntelligence: appleIntelligence, siri: siri,
            siriAIBeta: (value(siriAIFeatureKey, in: waitlistDomain) as? Data).flatMap { betaStatus(waitlist: $0) },
            siriAIAppInstalled: FileManager.default.fileExists(atPath: siriAIAppPath),
            providers: providers(settings: values(in: providerDomain)),
            siriDataReach: dataReach(installedExtensions: Set(installed)),
            hiddenFromSiriSuggestions: value("AppCanShowSiriSuggestionsBlacklist", in: suggestionsDomain) as? [String],
            blockedByProfile: blocked { key in
                let id = restrictionsDomain as CFString
                CFPreferencesAppSynchronize(id)
                return (CFPreferencesCopyAppValue(key as CFString, id), CFPreferencesAppValueIsForced(key as CFString, id))
            },
            dictation: boolean(value("Dictation Enabled", in: SystemSettings.siriDomain)),
            siriDataSharing: integer(value("Siri Data Sharing Opt-In Status", in: SystemSettings.siriDomain)),
            assetFolders: folders,
            downloadOverrides: {
                // One synchronize per refresh, not one per asset folder.
                let id = mobileAssetDomain as CFString
                CFPreferencesAppSynchronize(id)
                return downloadOverrides(assetFolders: folders) { CFPreferencesAppValueIsForced($0 as CFString, id) }
            }(),
            removeMacAIMarker: {
                let id = removeMacAIDomain as CFString
                CFPreferencesAppSynchronize(id)
                return removeMacAIMarker(isForced: CFPreferencesAppValueIsForced("installed" as CFString, id),
                                         value: CFPreferencesCopyAppValue("installed" as CFString, id))
            }())
        state.privacyRestrictions = capturePrivacyRestrictions()
        return state
    }

    /// Found only when a profile forces `installed` to true; a forced value that isn't a Boolean is Unknown.
    public static func removeMacAIMarker(isForced: Bool, value: Any?) -> Bool? {
        guard isForced else { return false }
        return boolean(value)
    }

    public static let restrictionsDomain = "com.apple.applicationaccess"
    public static let mobileAssetDomain = "com.apple.MobileAsset"
    public static let removeMacAIDomain = "io.github.omlahore.removemacai"

    /// Asset types, by short name, whose `DownloadServerBaseURLOverride-<asset type>` key a profile forces.
    /// Keys are derived from the folders on disk; only forced keys count, and their values are never read.
    public static func downloadOverrides(assetFolders: [String]?, isForced: (String) -> Bool) -> [String]? {
        assetFolders?.compactMap { folder in
            let assetType = folder.replacingOccurrences(of: "_", with: ".")
            guard isForced("DownloadServerBaseURLOverride-" + assetType) else { return nil }
            return assetShortName(folder)
        }
    }
    /// Documented Restrictions payload keys for macOS (apple/device-management, checked 2026-10-15). All are
    /// deprecated since macOS 26.4 in favour of declarative Intelligence settings, which this reader cannot observe.
    public static let restrictionKeys: [(key: String, label: String)] = [
        ("allowAssistant", "Siri"),
        ("allowExternalIntelligenceIntegrations", "ChatGPT and other extensions"),
        ("allowExternalIntelligenceIntegrationsSignIn", "Extension sign-in"),
        ("allowWritingTools", "Writing Tools"),
        ("allowGenmoji", "Genmoji"),
        ("allowImagePlayground", "Image Playground"),
        ("allowMailSummary", "Mail summaries"),
        ("allowMailSmartReplies", "Mail smart replies"),
        ("allowSafariSummary", "Safari summaries"),
        ("allowNotesTranscription", "Notes transcription"),
        ("allowNotesTranscriptionSummary", "Notes transcription summaries"),
        ("allowAppleIntelligenceReport", "Apple Intelligence Report"),
    ]

    /// Labels of features whose restriction key is forced to false by a managed profile. A value the user
    /// could change is not a profile block, so only forced values count; a forced value that is not a
    /// Boolean makes the whole reading nil (Unknown).
    public static func blocked(read: (String) -> (value: Any?, forced: Bool)) -> [String]? {
        var labels: [String] = []
        for entry in restrictionKeys {
            let reading = read(entry.key)
            guard reading.forced else { continue }
            guard let allowed = boolean(reading.value) else { return nil }
            if !allowed { labels.append(entry.label) }
        }
        return labels
    }

    /// An integer preference value; Booleans, fractions, and every other type are nil.
    static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = Int(exactly: number.doubleValue) else { return nil }
        return integer
    }

    /// A Boolean preference value; numbers other than 0 and 1 and every other type are nil.
    static func boolean(_ value: Any?) -> Bool? {
        // intValue truncates (0.5 → 0), so a fraction would pass a [0, 1] check and read as true.
        guard let number = value as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID() || Int(exactly: number.doubleValue).map({ [0, 1].contains($0) }) == true
        else { return nil }
        return number.boolValue
    }

    static let siriAIFeatureKey = "waitlistResults"

    /// Status for the Siri AI feature from the waitlist JSON; account fields are never read out. Any entry
    /// that does not decode makes the status nil, since it could be the Siri AI record.
    public static func betaStatus(waitlist data: Data) -> String? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        for entry in entries {
            guard let value = entry["value"] as? [String: Any], let features = value["featureIDs"] as? [String] else { return nil }
            if features.contains(siriAIFeature) { return value["status"] as? String }
        }
        return nil
    }

    public static func betaLabel(_ status: String?, installed: Bool) -> String {
        switch status {
        // Only statuses observed on a real Mac get a plain label; anything else is shown as recorded.
        case "notYetQueued": return installed ? "Available, not joined" : "Not joined"
        case let other?: return "Observed status: \(other)"
        case nil: return installed ? "App installed; enrollment Unknown" : "Unknown"
        }
    }

    /// Outside providers from the settings domain; nil when the domain cannot be read, or when any value
    /// present has the wrong type, so a list that may be missing a provider never looks complete.
    public static func providers(settings: [String: Any]?) -> [ExposureState.Provider]? {
        guard let settings else { return nil }
        var enabledByName: [String: Bool] = [:]
        if let snapshot = settings["siriExtensionProvidersMetricsSnapshot"] {
            guard let items = snapshot as? [[String: Any]] else { return nil }
            for item in items {
                guard let name = item["providerName"] as? String else { return nil }
                if let enabled = item["isEnabled"] {
                    guard let enabled = boolean(enabled) else { return nil }
                    enabledByName[name] = enabled
                }
            }
        }
        guard let data = settings["externalProviders"] as? Data,
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else {
            return settings.isEmpty ? [] : nil
        }
        var providers: [ExposureState.Provider] = []
        for item in list {
            guard let name = item["name"] as? String else { return nil }
            let bundleID = item["appBundleID"]
            guard bundleID == nil || bundleID is String else { return nil }
            var features: [String]?
            if let supported = item["agentIntentSupportedFeatures"] {
                guard let supported = supported as? [String: Any], let list = supported["features"] as? [String] else { return nil }
                features = list
            }
            providers.append(.init(name: name, appBundleID: bundleID as? String, features: features, enabled: enabledByName[name]))
        }
        return providers
    }

    public static func featureLabel(_ feature: String) -> String {
        switch feature {
        case "writingTools": return "Writing Tools"
        case "imagePlayground": return "Image Playground"
        case "visualIntelligence": return "Visual Intelligence"
        case "systemAssistant": return "Siri"
        case "shortcuts": return "Shortcuts"
        default: return feature
        }
    }

    /// macOS major.minor versions on which every reader was checked (decision 10A). Recheck after OS
    /// updates, like Catalog.swift.
    public static let verifiedVersions: Set<String> = ["27.0"]

    /// The major.minor part of a version such as `27.0.1`.
    public static func minorVersion(_ version: String) -> String { version.split(separator: ".").prefix(2).joined(separator: ".") }

    public static func isVerified(osVersion: String) -> Bool { verifiedVersions.contains(minorVersion(osVersion)) }

    /// Display names for asset folders seen on macOS 27.0.1, pinned like Catalog.swift. They spell out
    /// the folder name and claim no more about what a folder is for; any other folder shows its raw name.
    public static let assetFolderNames: [String: String] = [
        "DeviceCheck": "Device check", "FM_CodeLM": "Foundation model, code", "FM_GenerativeModels": "Foundation models",
        "FM_Overrides": "Foundation model overrides", "FM_Visual": "Foundation model, visual",
        "Handwriting_Synthesis": "Handwriting synthesis", "IF_Planner": "IF planner",
        "IF_PlannerOverrides": "IF planner overrides", "LinguisticData": "Linguistic data",
        "Photos_MagicCleanup": "Photos Clean Up", "Photos_SpatialPhotosRelive": "Photos spatial photos",
        "SearchQueryUnderstanding": "Search query understanding", "SearchQueryUnderstandingOverrides": "Search query overrides",
        "Shortcuts_Generator": "Shortcuts generator", "Siri_AnswerSynthesis": "Siri answer synthesis",
        "Siri_DialogAssets": "Siri dialog assets", "Siri_FindMyConfigurationFiles": "Siri Find My configuration",
        "Siri_PlatformAssets": "Siri platform assets", "Siri_TextToSpeech": "Siri text to speech", "Siri_Understanding": "Siri understanding",
        "Siri_UnderstandingASRHammer": "Siri understanding, ASR", "Siri_UnderstandingNLOverrides": "Siri understanding overrides",
        "Speech_AutomaticSpeechRecognition": "Speech recognition", "SummarizationKitConfiguration": "Summarization configuration",
        "TKModelMessages": "TK model, Messages", "Translation_Assets": "Translation", "Translation_MMAssets": "Translation, multimodal",
        "Unilog": "Unilog",
    ]

    /// A folder's short name without the common prefix, such as `FM_GenerativeModels`.
    public static func assetShortName(_ folder: String) -> String {
        folder.hasPrefix(assetFolderPrefix) ? String(folder.dropFirst(assetFolderPrefix.count)) : folder
    }

    public static let assetsRoot = URL(fileURLWithPath: "/System/Library/AssetsV2", isDirectory: true)
    static let assetFolderPrefix = "com_apple_MobileAsset_UAF_"

    /// Names of the AI asset folders that can be listed, sorted; nil when the root can't be listed.
    /// A cheap listing, taken on every refresh.
    public static func assetFolders(root: URL = assetsRoot) -> [String]? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return nil }
        return names.filter { $0.hasPrefix(assetFolderPrefix) }.sorted()
    }

    /// Allocated size of each named folder, read from ordinary file metadata. A folder that can't be
    /// walked completely has no size, so no total ever looks complete. Symlinks are not followed.
    public static func measureAssetFolders(_ names: [String], root: URL = assetsRoot, at date: Date = Date()) -> AssetFolderSizes {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isSymbolicLinkKey]
        let sizes = names.map { name -> AssetFolderSizes.Folder in
            let folder = root.appendingPathComponent(name, isDirectory: true)
            var failed = (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != false
            var bytes: Int64 = 0
            if !failed, let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [],
                                                                  errorHandler: { _, _ in failed = true; return false }) {
                for case let file as URL in walk {
                    guard let values = try? file.resourceValues(forKeys: Set(keys)) else { failed = true; break }
                    bytes += Int64(values.totalFileAllocatedSize ?? 0)
                }
            } else { failed = true }
            return .init(name: name, bytes: failed ? nil : bytes)
        }
        return AssetFolderSizes(folders: sizes, measured: date)
    }

    public static func dataReach(installedExtensions: Set<String>) -> [String] {
        siriExtensions.filter { installedExtensions.contains($0.file) }.map(\.label)
    }

    static func value(_ key: String, in domain: String) -> Any? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
    }

    static func values(in domain: String) -> [String: Any]? {
        let id = domain as CFString
        CFPreferencesAppSynchronize(id)
        guard let keys = CFPreferencesCopyKeyList(id, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] else { return nil }
        return CFPreferencesCopyMultiple(keys as CFArray, id, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any]
    }
}

/// Sizes of the AI asset folders from one walk, kept with the folder list they measured, so a later
/// listing that differs marks them as out of date rather than silently mixing two inventories.
public struct AssetFolderSizes: Equatable, Sendable {
    public struct Folder: Equatable, Sendable {
        public let name: String
        /// nil when the folder can't be measured.
        public let bytes: Int64?
        public init(name: String, bytes: Int64?) { self.name = name; self.bytes = bytes }
    }
    public let folders: [Folder]
    public let measured: Date
    public init(folders: [Folder], measured: Date) { self.folders = folders; self.measured = measured }

    public var measuredBytes: Int64 { folders.compactMap(\.bytes).reduce(0, +) }
    public var unmeasured: Int { folders.filter { $0.bytes == nil }.count }

    /// True when the current listing differs from the one these sizes came from.
    public func isStale(current names: [String]?) -> Bool { names.map { $0 != folders.map(\.name) } ?? true }
}

/// The count line under the map: how the pinned On/Off settings read, with provenance kept apart.
public struct ExposureSummary: Equatable, Sendable {
    public static let needsChecking = "Needs checking"
    public var observedOn = 0, observedOff = 0, confirmed = 0, needsChecking = 0, unknown = 0

    public init(observedOn: Int = 0, observedOff: Int = 0, confirmed: Int = 0, needsChecking: Int = 0, unknown: Int = 0) {
        self.observedOn = observedOn; self.observedOff = observedOff; self.confirmed = confirmed
        self.needsChecking = needsChecking; self.unknown = unknown
    }

    /// Each counted setting falls in exactly one bucket. `confirmed` holds the user's answers for
    /// settings AI Switch can't read; an observed reading never counts as confirmed.
    public static func buckets(rows: [ExposureState.Section.Row], confirmed: Set<ExposureReaderID> = []) -> ExposureSummary {
        var summary = ExposureSummary()
        for row in rows where row.readerID.countsInSummary {
            if row.readerID.needsUserCheck {
                if confirmed.contains(row.readerID) { summary.confirmed += 1 } else { summary.needsChecking += 1 }
            } else {
                switch row.value {
                case "On": summary.observedOn += 1
                case "Off": summary.observedOff += 1
                default: summary.unknown += 1
                }
            }
        }
        return summary
    }

    /// "Observed: 4 On, 3 Off · 2 you confirmed · 3 need checking · 1 Unknown"; empty buckets are left out.
    public var text: String {
        var parts: [String] = []
        let observed = [observedOn > 0 ? "\(observedOn) On" : nil, observedOff > 0 ? "\(observedOff) Off" : nil].compactMap { $0 }
        if !observed.isEmpty { parts.append("Observed: " + observed.joined(separator: ", ")) }
        if confirmed > 0 { parts.append("\(confirmed) you confirmed") }
        if needsChecking > 0 { parts.append("\(needsChecking) \(needsChecking == 1 ? "needs" : "need") checking") }
        if unknown > 0 { parts.append("\(unknown) Unknown") }
        return parts.joined(separator: " · ")
    }

    /// The same counts spoken in full.
    public var spoken: String {
        var parts: [String] = []
        if observedOn > 0 { parts.append("\(observedOn) observed On") }
        if observedOff > 0 { parts.append("\(observedOff) observed Off") }
        if confirmed > 0 { parts.append("\(confirmed) you confirmed") }
        if needsChecking > 0 { parts.append("\(needsChecking) \(needsChecking == 1 ? "needs" : "need") checking") }
        if unknown > 0 { parts.append("\(unknown) Unknown") }
        return parts.joined(separator: ", ")
    }
}

/// Holds alerts back until a reading has held for two refreshes, and remembers which sets of changes
/// were announced until the next review, so a reading that flaps alerts at most once.
///
///     changes:  seen once ─▶ pending ─(same next refresh)─▶ announce ─▶ announced
///                              └─(differs next refresh)─▶ dropped      └─(Mark as Reviewed)─▶ cleared
///     AI on:    on for two refreshes in a row ─▶ warn (the caller keeps its once-per-OS rule)
public struct ExposureAlertGate: Codable, Equatable, Sendable {
    public struct Output: Equatable, Sendable {
        /// Changes to announce now; empty when nothing new has held for two refreshes.
        public let changes: [ExposureChange]
        public let warnAIOn: Bool
    }

    private var pending: String?
    private var aiOnStreak = 0
    private var announced: Set<String> = []
    private enum CodingKeys: String, CodingKey { case announced }

    public init(announced: Set<String> = []) { self.announced = announced }

    public static func signature(_ changes: [ExposureChange]) -> String {
        changes.map { "\($0.label)=\($0.after ?? "-")" }.joined(separator: "|")
    }

    /// One refresh: whether the AI-On warning applies now, and the changes since the review.
    public mutating func step(aiOn: Bool, changes: [ExposureChange]) -> Output {
        aiOnStreak = aiOn ? min(aiOnStreak + 1, 2) : 0
        let signature = changes.isEmpty ? nil : Self.signature(changes)
        let held = signature != nil && signature == pending
        pending = signature
        let announce = held && !announced.contains(signature!) ? changes : []
        return Output(changes: announce, warnAIOn: aiOnStreak == 2)
    }

    /// The changes to post in a notification. When the AI-On warning was just posted it already covers
    /// Apple Intelligence, so that reader's change is left out; matched by reader, not by display text.
    public static func changesToPost(_ changes: [ExposureChange], warned: Bool) -> [ExposureChange] {
        warned ? changes.filter { ExposureReaderID.v1(label: $0.label) != .appleIntelligence } : changes
    }

    /// Records that these changes were tried, so they are not announced again before the review.
    public mutating func didAnnounce(_ changes: [ExposureChange]) { announced.insert(Self.signature(changes)) }

    /// Mark as Reviewed starts over; the AI-On warning does not depend on the review.
    public mutating func reviewed() { pending = nil; announced = [] }
}

/// One difference between the reviewed baseline and the current observation.
public struct ExposureChange: Equatable, Sendable {
    public enum Kind: String, Sendable { case added, removed, changed }
    /// How a change reads: a new value, or a move between a value and Unknown, which never reads as On or Off.
    public enum Transition: Sendable { case value, couldNoLongerBeRead, canNowBeRead }
    public let kind: Kind
    public let label: String
    public let before: String?
    public let after: String?
    public init(kind: Kind, label: String, before: String?, after: String?) {
        self.kind = kind; self.label = label; self.before = before; self.after = after
    }

    /// A reading that is Unknown, or that has an Unknown part such as "Installed; enabled state Unknown".
    public static func isUnknown(_ value: String) -> Bool { value == "Unknown" || value.hasSuffix(" Unknown") }

    public var transition: Transition {
        guard kind == .changed, let before, let after else { return .value }
        switch (Self.isUnknown(before), Self.isUnknown(after)) {
        case (false, true): return .couldNoLongerBeRead
        case (true, false): return .canNowBeRead
        default: return .value
        }
    }

    /// One plain sentence, as used in notifications. It states the reading, never an effect.
    public var sentence: String {
        switch (kind, transition) {
        case (.changed, .couldNoLongerBeRead): return "\(label) could no longer be read"
        case (.changed, .canNowBeRead): return "\(label) can now be read: \(after ?? "")"
        case (.removed, _): return "\(label) is no longer observed"
        default: return Self.isUnknown(after ?? "") ? "\(label) could not be read" : "\(label) reads as \(after ?? "")"
        }
    }

    /// Notification body: up to two readings, then how many more.
    public static func notificationBody(_ changes: [ExposureChange]) -> String {
        let named = changes.prefix(2).map(\.sentence)
        let more = changes.count - named.count
        return (named + (more > 0 ? ["and \(more) more"] : [])).joined(separator: "; ") + "."
    }

    /// Changes since the review, leaving out rows from readers the review didn't observe (OV1): those are
    /// new to the app, not new on this Mac.
    ///
    /// A parent row that turns Unknown is listed alone: its detail rows are not also listed as removed.
    /// A parent that was Unknown at the review and can now be read is listed with its value, and its
    /// detail rows are not also listed as added. Against a known empty parent they are.
    public static func between(_ baseline: ExposureBaseline, current: [ExposureState.Section.Row]) -> [ExposureChange] {
        let compared = current.filter { baseline.readers.contains($0.readerID) && $0.isCompared }
        let skipped = Set(current.filter { !$0.isCompared }.map(\.label))
        let old = Dictionary(baseline.rows.map { ($0.label, $0.value) }, uniquingKeysWith: { first, _ in first })
        let parents = compared.filter { !$0.nested }
        let unreadable = Set(parents.filter(\.isUnknown).map(\.readerID))
        let recovered = Set(parents.filter { !$0.isUnknown && old[$0.label].map(isUnknown) == true }.map(\.readerID))
        let rows = compared.filter { !($0.nested && old[$0.label] == nil && recovered.contains($0.readerID)) }
        let parentLabels = Set(parents.map(\.label))
        return between(baseline: baseline.rows, current: rows.map { .init(label: $0.label, value: $0.value) }).filter { change in
            guard change.kind == .removed, !skipped.contains(change.label) else { return change.kind != .removed }
            guard !parentLabels.contains(change.label),
                  let reader = ExposureReaderID.v1(label: change.label) else { return true }
            return !unreadable.contains(reader)
        }
    }

    /// Readers with current rows that the review didn't observe, so their rows are not compared yet.
    /// Settings AI Switch can't read are never compared, so they are not counted.
    public static func uncompared(_ baseline: ExposureBaseline, current: [ExposureState.Section.Row]) -> Set<ExposureReaderID> {
        Set(current.filter(\.isCompared).map(\.readerID)).subtracting(baseline.readers)
    }

    public static func between(baseline: [ExposureBaseline.Row], current: [ExposureBaseline.Row]) -> [ExposureChange] {
        let old = Dictionary(baseline.map { ($0.label, $0.value) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(current.map { ($0.label, $0.value) }, uniquingKeysWith: { first, _ in first })
        // A row that appears or disappears with the value "None" adds no reach, such as a row a newer
        // version of the app observes for the first time.
        var changes: [ExposureChange] = current.compactMap { row in
            guard let previous = old[row.label] else {
                return row.value == "None" ? nil : .init(kind: .added, label: row.label, before: nil, after: row.value)
            }
            return previous == row.value ? nil : .init(kind: .changed, label: row.label, before: previous, after: row.value)
        }
        changes += baseline.filter { new[$0.label] == nil && $0.value != "None" }.map { .init(kind: .removed, label: $0.label, before: $0.value, after: nil) }
        return changes
    }
}

/// The last reviewed observation, stored locally next to the recovery journal. It holds labels and
/// observed values only: setting states, provider names, and app identifiers, never app content.
public struct ExposureBaseline: Codable, Equatable, Sendable {
    public struct Row: Codable, Equatable, Sendable {
        public let label: String
        public let value: String
        public init(label: String, value: String) { self.label = label; self.value = value }
    }
    /// Version 2 adds the owner, the macOS build, and the readers the review observed. Version 1 files
    /// still load and are rewritten as version 2 only on Mark as Reviewed.
    public static let version = 2
    public static let acceptedVersions: Set<Int> = [1, 2]
    public let version: Int
    public let uid: UInt32?
    public let reviewed: Date
    public let osVersion: String
    public let osBuild: String?
    /// Readers whose rows this review compared. Rows from any other reader are new to it and are not
    /// listed as changes until the next review.
    public let readers: Set<ExposureReaderID>
    public let rows: [Row]

    public init(reviewed: Date, osVersion: String, osBuild: String? = nil, state: ExposureState) {
        version = Self.version; uid = getuid(); self.reviewed = reviewed; self.osVersion = osVersion; self.osBuild = osBuild
        readers = Set(state.observedRows.map(\.readerID))
        rows = state.observations.map { Row(label: $0.label, value: $0.value) }
    }

    public static func fileURL(in directory: URL) -> URL { directory.appendingPathComponent("exposure-baseline.json") }

    /// Earlier labels mapped to current ones, so a relabelled row is not reported as a change.
    public static let renamedLabels = ["Siri can act on": "Siri actions installed for",
                                       "Blocked by a configuration profile": "Restricted by a configuration profile"]

    private enum CodingKeys: String, CodingKey { case version, uid, reviewed, osVersion, osBuild, readers, rows }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        uid = try container.decodeIfPresent(UInt32.self, forKey: .uid)
        reviewed = try container.decode(Date.self, forKey: .reviewed)
        osVersion = try container.decode(String.self, forKey: .osVersion)
        osBuild = try container.decodeIfPresent(String.self, forKey: .osBuild)
        rows = try container.decode([Row].self, forKey: .rows).map { Row(label: Self.renamedLabels[$0.label] ?? $0.label, value: $0.value) }
        if version == 1 {
            // Version 1 stored labels only; the readers it compared are the ones its labels came from.
            readers = Set(rows.compactMap { ExposureReaderID.v1(label: $0.label) })
        } else {
            // A reader this build doesn't know is ignored rather than failing the load.
            readers = Set(try container.decode([String].self, forKey: .readers).compactMap(ExposureReaderID.init(rawValue:)))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encodeIfPresent(uid, forKey: .uid)
        try container.encode(reviewed, forKey: .reviewed)
        try container.encode(osVersion, forKey: .osVersion)
        try container.encodeIfPresent(osBuild, forKey: .osBuild)
        try container.encode(readers.map(\.rawValue).sorted(), forKey: .readers)
        try container.encode(rows, forKey: .rows)
    }

    /// nil when no baseline exists; throws when one exists but cannot be trusted, so callers never treat
    /// a corrupt file as "no changes".
    public static func load(from directory: URL) throws -> ExposureBaseline? {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try AppDataFile.load(ExposureBaseline.self, from: fileURL(in: directory), versions: acceptedVersions, decoder: decoder)
    }

    public func save(to directory: URL) throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try AppDataFile.save(try encoder.encode(self), to: Self.fileURL(in: directory))
    }
}

extension ExposureReaderID {
    /// Readers whose non-None value comes from a configuration profile. The on-screen map and the exported report
    /// both take provenance from this one set.
    public static let profileSourced: Set<ExposureReaderID> = [.profileRestrictions, .downloadOverrides, .removeMacAIMarker, .privacyRestrictions]
}
