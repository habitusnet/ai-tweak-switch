import AISwitchCore
import AISwitchInference
import SwiftUI

struct WorkloadNextStep: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // "Your next step" heads only real work; the normal state gets no heading and no prominent button.
            if model.nextStep != .nothingPending {
                Text("Your next step").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            switch model.nextStep {
            case .reviewRecovery:
                Label(AppModel.recoveryLine(siri: model.recoveryRecords.count, routes: model.routeRecords.count),
                      systemImage: "arrow.uturn.backward")
                    .font(.headline)
                Text(model.recoveryRecords.isEmpty ? "Review the current endpoint before restoring the one AI Switch recorded."
                     : "Review the current state before restoring an earlier Siri preference.")
                Button("Review Recovery") { model.section = .history }.buttonStyle(.borderedProminent)
            case .activeWork:
                Text("\(model.inferenceState). Closing this window keeps the app running.")
                AdaptiveActions {
                    Button("View Active Work") { model.show(.localAI) }.buttonStyle(.borderedProminent)
                    if model.inferencePhase.canStop { Button("Stop Work") { model.stop() } }
                }
            case .continueLocal:
                Text("\(model.loadedName ?? "A model") is loaded. Continue locally, or release its resources when you need them.")
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveActions {
                    Button("Continue in Local AI") { model.show(.localAI) }.buttonStyle(.borderedProminent)
                    Button("Unload Model") { model.unload() }.disabled(because: model.releaseDisabledReason)
                }
            case .reviewChanges:
                EmptyView()
            case .reviewHarnesses:
                if let attention = model.harnessAttention {
                    Label(AppModel.harnessOverviewLine(attention), systemImage: "exclamationmark.shield").font(.headline)
                }
                Button("Review Coding Agents") { model.showHarnesses(for: model.harnessAttention) }.buttonStyle(.borderedProminent)
            case .nothingPending:
                // The map above keeps the one link to Privacy, so this state adds none.
                Label(Self.calmTitle, systemImage: "checkmark.circle").font(.headline)
                Text(Self.calmDetail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.releaseReadings != nil {
                    Label("The app-owned model was unloaded.", systemImage: "checkmark.circle")
                }
                if model.perspective == .advanced || model.releaseReadings != nil {
                    Button(model.releaseReadings != nil ? "Review Release Readings" : "Prepare for Demanding Work") { model.show(.localAI) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    static let calmTitle = "Nothing needs your attention"
    /// Only what `nextStep` checked. What changed reports the readings, and nothing here claims the settings are safe.
    static let calmDetail = "No Siri change is waiting to be restored, and no local AI work is running."
}

/// Local AI before the first model session: what will appear here, current conditions, and the path to it.
struct LocalAIPlanView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("No model loaded", systemImage: "cpu").font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("A local-inference plan: review conditions, choose settings, run, compare, and release app-owned resources.")
            VStack(alignment: .leading, spacing: 10) {
                EvidenceValue(label: "Memory pressure", value: model.snapshot?.pressure.rawValue ?? "Unknown")
                if let date = model.snapshot?.date {
                    Text("Sampled \(date.formatted(date: .omitted, time: .standard)). These readings do not guarantee that a model will fit.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("Prepare and load a model above, then enter your own prompt. Conversation and measured runs appear here. Repeat the same conditions to inspect measured differences. Stop and Unload are separate actions.")
                .foregroundStyle(.secondary)
            Text("No OS preference is changed by this plan. Helper termination in Overview remains a separate, explicitly reviewed action.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

struct GenerationPresetControls: View {
    @ObservedObject var model: AppModel
    @State private var presetName = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Generation preset", selection: Binding<UUID?>(
                get: { model.presets.first { $0.settings == model.settings }?.id },
                set: { id in if let preset = model.presets.first(where: { $0.id == id }) { model.applyPreset(preset) } }
            )) {
                Text("Custom settings").tag(UUID?.none)
                ForEach(model.presets) { preset in Text(preset.name).tag(Optional(preset.id)) }
            }.frame(maxWidth: 360, alignment: .leading)
            Text("\(model.settings.maxTokens) tokens · temperature \(model.settings.temperature.formatted(.number.precision(.fractionLength(1)))) · top-p \(model.settings.topP.formatted(.number.precision(.fractionLength(2)))) · seed \(model.settings.seed)")
                .font(.caption).foregroundStyle(.secondary)
            DisclosureGroup("Save or manage personal presets") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Presets store generation settings locally. They exclude prompts, context, and the idle-sleep option.")
                        .font(.callout).foregroundStyle(.secondary)
                    AdaptiveActions {
                        TextField("Preset name", text: $presetName).textFieldStyle(.roundedBorder)
                            .frame(minWidth: 150, idealWidth: 210, maxWidth: 260)
                            .onSubmit { save() }
                        Button("Save Current Settings") { save() }
                            .disabled(because: presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a preset name first." : nil)
                    }
                    ForEach(model.savedPresets) { preset in
                        SplitActions {
                            Text(preset.name).fixedSize(horizontal: false, vertical: true)
                        } trailing: {
                            Button("Use") { model.applyPreset(preset) }.accessibilityLabel("Use \(preset.name) preset")
                            Button("Remove", role: .destructive) { model.removePreset(preset) }
                                .accessibilityLabel("Remove \(preset.name) preset")
                        }
                    }
                }.padding(.top, 8)
            }
        }.disabled(because: model.mutationDisabledReason)
    }
    private func save() { if model.savePreset(named: presetName) { presetName = "" } }
}

struct WorkloadResultsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let readings = model.releaseReadings {
                ResourceReleaseView(readings: readings)
                Divider()
            }
            if let run = model.runs.last {
                Label("Latest run: \(run.outcome.rawValue)", systemImage: run.outcome == .completed ? "checkmark.circle" : "info.circle")
                    .font(.headline)
                Text(run.settingsSummary).font(.caption).foregroundStyle(.secondary)
                if let metrics = run.metrics, run.outcome == .completed {
                    EvidenceValue(label: "Generation", value: "\(metrics.tokens) tokens · \(metrics.tokensPerSecond.formatted(.number.precision(.fractionLength(1)))) tokens/s · \(metrics.seconds.formatted(.number.precision(.fractionLength(2)))) s")
                    EvidenceValue(label: "MLX allocations at completion", value: "\(UInt64(max(0, metrics.activeBytes)).megabytes) active · \(UInt64(max(0, metrics.cacheBytes)).megabytes) cached")
                } else {
                    Text(run.detail).font(.callout)
                    if run.outcome == .completed { Text("Generation metrics unavailable.").font(.caption).foregroundStyle(.secondary) }
                }
                EvidenceValue(label: "App footprint around generation", value: "\(run.before.appFootprint?.megabytes ?? "Unavailable") → \(run.after.appFootprint?.megabytes ?? "Unavailable")")
                Text("Footprint readings were sampled \(run.before.date.formatted(date: .omitted, time: .standard)) and \(run.after.date.formatted(date: .omitted, time: .standard)). They include the app and runtime; changes do not establish causation.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Your first completed run establishes a reference. Settings, context, and resource readings are captured with each run.")
                    .foregroundStyle(.secondary)
            }
            AdaptiveActions {
                Button(model.comparisonReference?.freshContext == false ? "Start Fresh Reference" : "Repeat Same Conditions") {
                    model.repeatSameConditions()
                }.disabled(because: model.repeatConditionsDisabledReason)
                Button("Repeat Prompt with Current Settings") { model.generate(repeatLast: true) }
                    .disabled(because: model.repeatPromptDisabledReason)
            }
            if let reason = model.generationDisabledReason { Text(reason).font(.callout) }
            Text("Same Conditions uses recorded settings and the idle-sleep option with fresh context; your draft is kept. Current Settings explores a change. Earlier output remains available for inspecting answer quality.")
                .font(.caption).foregroundStyle(.secondary)
            if model.comparisonReference?.freshContext == false {
                Text("The reference used continuing context. Start a fresh reference before repeating equivalent conditions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let comparison = model.latestComparison {
                Divider()
                Text("Latest two runs").font(.headline).accessibilityAddTraits(.isHeader)
                if comparison.isComparable {
                    Label("Same recorded conditions", systemImage: "equal.circle")
                    if let percent = comparison.throughputPercent, let delta = comparison.secondsDelta {
                        EvidenceValue(label: "Throughput difference", value: percent.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())) + "%")
                        EvidenceValue(label: "Generation time difference", value: delta.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always())) + " s")
                    }
                    Text("Two runs are observations, not a benchmark or proof of optimization. Other Mac activity can differ; answer quality needs its own review.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Label("Comparison inconclusive", systemImage: "info.circle")
                    ForEach(comparison.reasons, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                }
            }
            if !model.runs.isEmpty {
                DisclosureGroup("Session runs (\(model.runs.count)/20)") {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.runs.reversed()) { run in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(run.before.date.formatted(date: .omitted, time: .shortened)) · \(run.outcome.rawValue)")
                                    .font(.headline).accessibilityAddTraits(.isHeader)
                                Text(run.modelName).fixedSize(horizontal: false, vertical: true)
                                Text(run.settingsSummary).font(.caption).foregroundStyle(.secondary)
                                Text("\(run.freshContext ? "Fresh" : "Continuing") context · idle-sleep prevention \(run.keepAwake ? "On" : "Off") · starting pressure \(run.before.pressure.rawValue)")
                                    .font(.caption).foregroundStyle(.secondary)
                                if let metrics = run.metrics, run.outcome == .completed {
                                    Text("\(metrics.tokens) tokens · \(metrics.tokensPerSecond.formatted(.number.precision(.fractionLength(1)))) tokens/s · \(metrics.seconds.formatted(.number.precision(.fractionLength(2)))) s").font(.callout)
                                } else { Text(run.detail).font(.callout) }
                                Divider()
                            }.accessibilityElement(children: .contain)
                        }
                    }.padding(.top, 8)
                }
            }
            Text("Up to 20 run summaries remain in memory until quit. Operation history stores outcomes and settings, without prompt identities or output.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ResourceReleaseView: View {
    let readings: (before: ResourceObservation, after: ResourceObservation)
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Model unloaded", systemImage: "checkmark.circle").font(.headline)
            EvidenceValue(label: "App footprint around unload", value: "\(readings.before.appFootprint?.megabytes ?? "Unavailable") → \(readings.after.appFootprint?.megabytes ?? "Unavailable")")
            Text("Sampled \(readings.before.date.formatted(date: .omitted, time: .standard)) and \(readings.after.date.formatted(date: .omitted, time: .standard)). Model references and MLX cache were released. macOS readings may settle later; this is not a guaranteed amount of recovered memory.")
                .font(.caption).foregroundStyle(.secondary)
        }.accessibilityElement(children: .contain)
    }
}
