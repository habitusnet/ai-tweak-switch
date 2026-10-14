import AISwitchCore
import AISwitchInference
import Foundation

enum InferencePhase: String, Sendable {
    case idle = "No model loaded", validating = "Validating import", downloading = "Downloading"
    case loading = "Loading", ready = "Ready", preparing = "Preparing generation"
    case generating = "Generating", stopping = "Stopping", unloading = "Unloading", clearing = "Clearing context"

    var canStop: Bool { [.downloading, .loading, .preparing, .generating].contains(self) }
    var isWorking: Bool { ![.idle, .ready].contains(self) }
}

enum RunOutcome: String, Sendable {
    case completed = "Completed", cancelled = "Cancelled", failed = "Failed", needsReview = "Needs attention"
    var historySummary: String {
        switch self {
        case .completed: return "Generation completed. The model remains loaded."
        case .cancelled: return "Generation cancelled; runtime work settled and context was reset."
        case .failed: return "Generation failed; context was reset. Detailed error remains in the app's ephemeral feedback."
        case .needsReview: return "Generation ended but workload cleanup needs attention. Inspect the current app state."
        }
    }
}

/// Intentionally not Codable: prompt identities and session measurements stay in memory.
struct WorkloadRun: Identifiable, Sendable {
    let id: UUID
    let modelSession: UUID
    let modelName: String
    let promptFingerprint: String
    let settings: InferenceSettings
    let freshContext: Bool
    let keepAwake: Bool
    let before: ResourceObservation
    let after: ResourceObservation
    let metrics: InferenceMetrics?
    let outcome: RunOutcome
    let detail: String

    var settingsSummary: String {
        "\(settings.maxTokens) tokens · temperature \(settings.temperature.formatted(.number.precision(.fractionLength(1)))) · top-p \(settings.topP.formatted(.number.precision(.fractionLength(2)))) · seed \(settings.seed)"
    }
}

struct RunComparison {
    let reasons: [String]
    let throughputPercent: Double?
    let secondsDelta: Double?
    var isComparable: Bool { reasons.isEmpty }

    static func evaluate(reference: WorkloadRun, candidate: WorkloadRun) -> RunComparison {
        var reasons: [String] = []
        if reference.outcome != .completed || candidate.outcome != .completed { reasons.append("Both runs must complete.") }
        if reference.modelSession != candidate.modelSession { reasons.append("The loaded model session changed.") }
        if reference.promptFingerprint != candidate.promptFingerprint { reasons.append("The prompts differ.") }
        if reference.settings != candidate.settings { reasons.append("Generation settings differ.") }
        if !reference.freshContext || !candidate.freshContext { reasons.append("Both runs must start with fresh context.") }
        if reference.keepAwake != candidate.keepAwake { reasons.append("The idle-sleep option differs.") }
        if reference.before.pressure == .unknown || candidate.before.pressure == .unknown {
            reasons.append("Starting memory pressure was unavailable.")
        } else if reference.before.pressure != candidate.before.pressure { reasons.append("Starting memory pressure changed.") }
        guard let baseline = reference.metrics, let measured = candidate.metrics,
              valid(baseline), valid(measured) else {
            reasons.append("Valid completed generation metrics are unavailable.")
            return RunComparison(reasons: reasons, throughputPercent: nil, secondsDelta: nil)
        }
        if baseline.tokens != measured.tokens { reasons.append("Output token counts differ.") }
        guard reasons.isEmpty else { return RunComparison(reasons: reasons, throughputPercent: nil, secondsDelta: nil) }
        let percent = (measured.tokensPerSecond / baseline.tokensPerSecond - 1) * 100
        let delta = measured.seconds - baseline.seconds
        guard percent.isFinite, delta.isFinite else {
            return RunComparison(reasons: ["The measurement difference is outside its valid range."], throughputPercent: nil, secondsDelta: nil)
        }
        return RunComparison(reasons: [], throughputPercent: percent, secondsDelta: delta)
    }

    private static func valid(_ metrics: InferenceMetrics) -> Bool {
        metrics.hasValidMeasurements
    }
}

struct GenerationPreset: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let settings: InferenceSettings

    static let builtIns: [GenerationPreset] = {
        var short = InferenceSettings(); short.maxTokens = 128; short.temperature = 0.2
        var longer = InferenceSettings(); longer.maxTokens = 512
        return [GenerationPreset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Short check", settings: short),
                GenerationPreset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Balanced", settings: InferenceSettings()),
                GenerationPreset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Longer response", settings: longer)]
    }()

    static func make(name: String, settings: InferenceSettings, existing: [GenerationPreset]) throws -> GenerationPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40, !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw ControlError.message("Name the preset using 1–40 characters without line breaks or control characters.")
        }
        guard existing.count < 12 else { throw ControlError.message("You can keep up to 12 personal presets. Remove one before adding another.") }
        guard !(builtIns + existing).contains(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) else {
            throw ControlError.message("A preset with that name already exists. Choose another name.")
        }
        try settings.validate()
        return GenerationPreset(id: UUID(), name: trimmed, settings: settings)
    }
}
