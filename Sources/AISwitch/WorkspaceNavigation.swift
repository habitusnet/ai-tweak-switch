import AISwitchCore

/// Where the workspace is: a section, an optional focused task, and the perspective. It identifies the
/// detail scroll position and is the one-entry history Back returns to.
struct WorkspaceLocation: Hashable {
    let section: WorkspaceSection
    let focus: WorkspaceFocus?
    let perspective: Perspective

    /// What "Back to …" names: the task when one was focused, otherwise the section.
    var title: String { focus?.title ?? section.rawValue }
}

/// A specific task inside a workspace section. These are ephemeral navigation, not saved settings.
enum WorkspaceFocus: Hashable {
    case memory, processes, reclamation, aiSettings, settingsPane(SettingsPane), siri, permissions, keepAwake, cloudModels

    var section: WorkspaceSection {
        switch self {
        case .memory, .processes, .reclamation: .overview
        case .aiSettings, .settingsPane, .siri, .permissions: .privacy
        case .keepAwake, .cloudModels: .localAI
        }
    }

    var title: String {
        switch self {
        case .memory: "Memory pressure"
        case .processes: "AI processes"
        case .reclamation: "Helper reclamation"
        case .aiSettings: "AI settings on this Mac"
        case .settingsPane(let pane): pane.title
        case .siri: "Siri preference control"
        case .permissions: "Mac privacy permissions"
        case .keepAwake: "Keep awake during local generation"
        case .cloudModels: "Cloud-forwarding model files"
        }
    }

    var requiresAdvanced: Bool {
        switch self {
        case .memory, .processes, .reclamation, .keepAwake, .cloudModels: true
        default: false
        }
    }
}

extension Capability {
    var workspaceFocus: WorkspaceFocus? {
        switch id {
        case "system.memory": .memory
        case "ai.activity": .processes
        case "ai.preferences": .aiSettings
        case "siri.preference": .siri
        case "helpers.reclaim": .reclamation
        case "workload.awake": .keepAwake
        case "privacy.settings": .permissions
        default: nil
        }
    }

    var actionTitle: String {
        switch id {
        case "system.memory": "Show memory pressure"
        case "ai.activity": "Inspect AI processes"
        case "ai.preferences": "Review AI settings"
        case "siri.preference": "Review Siri control"
        case "helpers.reclaim": "Review helper reclamation"
        case "workload.awake": "Review keep-awake option"
        case "privacy.settings": "Review Mac permissions"
        default: "Open \(destination)"
        }
    }
}

/// Named, familiar topics drawn only from settings that actually require a manual check.
struct PrivacyReviewTopic: Identifiable {
    let title: String
    let symbol: String
    let purpose: String
    let readers: [ExposureReaderID]
    let pane: SettingsPane
    var id: SettingsPane { pane }

    static func pending(in exposure: ExposureState, excluding: Set<ExposureReaderID> = []) -> [PrivacyReviewTopic] {
        let pending = Set(exposure.rows.filter {
            $0.readerID.needsUserCheck && $0.value == ExposureSummary.needsChecking && !excluding.contains($0.readerID)
        }.map(\.readerID))
        return all.filter { $0.readers.contains(where: pending.contains) }
    }

    /// "1 setting AI Switch can't read" / "7 settings AI Switch can't read": a limit of the app, not a fault.
    static func unreadableCount(_ count: Int) -> String {
        "\(count) \(count == 1 ? "setting" : "settings") AI Switch can't read"
    }

    func count(in exposure: ExposureState, excluding: Set<ExposureReaderID> = []) -> Int {
        exposure.rows.filter {
            readers.contains($0.readerID) && $0.value == ExposureSummary.needsChecking && !excluding.contains($0.readerID)
        }.count
    }

    private static let all: [PrivacyReviewTopic] = [
        .init(title: "Writing & images", symbol: "pencil.and.scribble", purpose: "Review writing, image, and emoji features.",
              readers: [.writingTools, .imageCreation], pane: .screenTime),
        .init(title: "Notification summaries", symbol: "bell", purpose: "Review AI summaries of notifications.",
              readers: [.notificationSummaries], pane: .notifications),
        .init(title: "Mail summaries", symbol: "envelope", purpose: "Review summaries and smart replies in Mail.",
              readers: [.mailSummaries], pane: .mail),
        .init(title: "Safari summaries", symbol: "safari", purpose: "Review webpage summaries in Safari.",
              readers: [.safariSummaries], pane: .safari),
        .init(title: "Siri app learning", symbol: "app.connected.to.app.below.fill", purpose: "Review which apps Siri can learn from.",
              readers: [.appAccess], pane: .intelligenceAndSiri),
        .init(title: "AI activity report", symbol: "doc.text.magnifyingglass", purpose: "Review the Apple Intelligence Report setting.",
              readers: [.intelligenceReport], pane: .privacy)
    ]
}
