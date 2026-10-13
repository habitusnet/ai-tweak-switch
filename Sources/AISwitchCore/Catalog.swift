import Foundation

/// Which feature a background process belongs to.
public enum Feature: String, CaseIterable, Sendable {
    case intelligence = "Apple Intelligence"
    case siri = "Siri"
}

/// The processes this app knows about, by executable name (last path component).
/// Names were taken from a live macOS 27.0.1 process list; an unknown name is simply not shown.
public enum Catalog {
    public static let intelligence: Set<String> = [
        "TGOnDeviceInferenceProviderService",
        "GenerativeExperiencesSafetyInferenceProvider",
        "generativeexperiencesd",
        "IntelligencePlatformComputeService",
        "intelligencecontextd",
        "intelligenceflowd",
        "modelmanagerd",
        "PCCAgentClientExtension",
        "AppleIntelligenceReportingSELFIngestor",
        "Siri AI",
    ]

    public static let siri: Set<String> = [
        "Siri",
        "siriactionsd",
        "siriinferenced",
        "siriknowledged",
        "SiriNCService",
        "sirittsd",
        "SiriTTSTrainingAgent",
        "SiriSuggestionsBookkeepingService",
        "SiriSetupSettingsIntents",
    ]

    /// Helpers that only hold model memory and are relaunched on demand, so quitting one is safe.
    /// Daemons that own state (modelmanagerd, intelligenceflowd, the Siri agent) are left alone.
    public static let reclaimable: Set<String> = [
        "TGOnDeviceInferenceProviderService",
        "GenerativeExperiencesSafetyInferenceProvider",
        "IntelligencePlatformComputeService",
        "siriinferenced",
        "SiriTTSTrainingAgent",
    ]

    public static func feature(of name: String) -> Feature? {
        if intelligence.contains(name) { return .intelligence }
        if siri.contains(name) { return .siri }
        return nil
    }
}
