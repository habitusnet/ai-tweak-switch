@testable import AISwitch
import AISwitchCore
import AISwitchInference
import XCTest

final class WorkloadTests: XCTestCase {
    private let session = UUID()

    func testComparableRunsKeepSignedRegressionsVisible() {
        let reference = fixtureRun(speed: 100, seconds: 1)
        let candidate = fixtureRun(speed: 80, seconds: 1.25)
        let comparison = RunComparison.evaluate(reference: reference, candidate: candidate)
        XCTAssertTrue(comparison.isComparable)
        XCTAssertEqual(comparison.throughputPercent!, -20, accuracy: 0.001)
        XCTAssertEqual(comparison.secondsDelta!, 0.25, accuracy: 0.001)
    }

    func testChangedConditionsExplainWhyComparisonIsInconclusive() {
        var settings = InferenceSettings(); settings.seed = 7
        let reference = fixtureRun()
        let candidate = fixtureRun(settings: settings, fresh: false, pressure: .warning, prompt: "other", session: UUID(), awake: true)
        let comparison = RunComparison.evaluate(reference: reference, candidate: candidate)
        XCTAssertFalse(comparison.isComparable)
        XCTAssertNil(comparison.throughputPercent)
        XCTAssertEqual(comparison.reasons.count, 6)
    }

    func testUnknownMissingOrNonfiniteMetricsNeverProduceAnAdvantage() {
        XCTAssertFalse(RunComparison.evaluate(reference: fixtureRun(), candidate: fixtureRun(pressure: .unknown)).isComparable)
        XCTAssertFalse(RunComparison.evaluate(reference: fixtureRun(), candidate: fixtureRun(speed: .infinity)).isComparable)
        XCTAssertFalse(RunComparison.evaluate(reference: fixtureRun(), candidate: fixtureRun(tokens: 9)).isComparable)
        XCTAssertFalse(RunComparison.evaluate(reference: fixtureRun(), candidate: fixtureRun(outcome: .cancelled)).isComparable)
        XCTAssertFalse(RunComparison.evaluate(reference: fixtureRun(), candidate: fixtureRun(metricsMissing: true)).isComparable)
    }

    func testPresetValidationPreventsInvalidOrAmbiguousSavedSettings() throws {
        let preset = try GenerationPreset.make(name: "  My concise setting  ", settings: InferenceSettings(), existing: [])
        XCTAssertEqual(preset.name, "My concise setting")
        XCTAssertThrowsError(try GenerationPreset.make(name: "my CONCISE setting", settings: preset.settings, existing: [preset]))
        XCTAssertThrowsError(try GenerationPreset.make(name: "Balanced", settings: preset.settings, existing: []))
        XCTAssertThrowsError(try GenerationPreset.make(name: "bad\nname", settings: preset.settings, existing: []))
        XCTAssertThrowsError(try GenerationPreset.make(name: "", settings: preset.settings, existing: []))
        var invalid = InferenceSettings(); invalid.temperature = .nan
        XCTAssertThrowsError(try GenerationPreset.make(name: "invalid", settings: invalid, existing: []))
        XCTAssertThrowsError(try GenerationPreset.make(name: "thirteenth", settings: preset.settings, existing: Array(repeating: preset, count: 12)))
    }

    func testTypedStopAvailabilityExcludesSettledAndCleanupStates() {
        for phase in [InferencePhase.idle, .ready, .validating, .unloading, .clearing, .stopping] {
            XCTAssertFalse(phase.canStop)
        }
        for phase in [InferencePhase.preparing, .loading, .generating, .downloading] {
            XCTAssertTrue(phase.canStop)
        }
    }

    private func fixtureRun(speed: Double = 100, seconds: Double = 1, settings: InferenceSettings = InferenceSettings(),
                     fresh: Bool = true, pressure: MemoryPressure = .normal, prompt: String = "same",
                     session: UUID? = nil, awake: Bool = false, tokens: Int = 10,
                     outcome: RunOutcome = .completed, metricsMissing: Bool = false) -> WorkloadRun {
        WorkloadRun(id: UUID(), modelSession: session ?? self.session, modelName: "fixture", promptFingerprint: prompt,
            settings: settings, freshContext: fresh, keepAwake: awake,
            before: ResourceObservation(pressure: pressure, appFootprint: 100),
            after: ResourceObservation(pressure: pressure, appFootprint: nil),
            metrics: metricsMissing ? nil : InferenceMetrics(tokens: tokens, tokensPerSecond: speed, seconds: seconds, activeBytes: 10, cacheBytes: 5),
            outcome: outcome, detail: "Fixture")
    }
}
