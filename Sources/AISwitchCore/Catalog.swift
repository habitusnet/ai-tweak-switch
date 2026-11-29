import Foundation

/// Which feature a background process belongs to.
public enum Feature: String, CaseIterable, Sendable {
    case intelligence = "Apple Intelligence"
    case siri = "Siri"
}

/// The processes this app knows about, by executable name (last path component).
/// Names were taken from a live macOS 27.0.1 process list, with the additions marked below seen on 27.2.1
/// (`26B131`; evidence in docs/VALIDATION.md). An unknown name is simply not shown. Additions are shown only,
/// never added to `reclaimable` without their own review.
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
        // Seen on macOS 27.2.1.
        "modelcatalogd",
        "ModelCatalogAgent",
        "privatecloudcomputed",
        "intelligenceplatformd",
        "visualintelligenced",
        "imageplaygroundd",
        "knowledge-agent",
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
        // Seen on macOS 27.2.1.
        "siriappintentsd",
    ]

    /// Explicit helper allowlist. SIGTERM can interrupt work; idle state is not observable.
    /// Daemons that own state (modelmanagerd, intelligenceflowd, the Siri agent) are left alone.
    public static let reclaimable: Set<String> = [
        "TGOnDeviceInferenceProviderService",
        "GenerativeExperiencesSafetyInferenceProvider",
        "IntelligencePlatformComputeService",
        "siriinferenced",
        "SiriTTSTrainingAgent",
    ]

    /// Helpers owned by a system account that AI Switch may ask macOS to quit with the administrator password,
    /// one PID per action. Must stay a subset of `reclaimable`. Empty until quitting each candidate is observed
    /// safe on a recorded Mac (candidates and evidence: docs/superpowers/specs/2026-11-29-admin-quit-and-profile-names.md).
    public static let adminReclaimable: Set<String> = []

    public static func feature(of name: String) -> Feature? {
        if intelligence.contains(name) { return .intelligence }
        if siri.contains(name) { return .siri }
        return nil
    }
}
