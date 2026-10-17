import AISwitchCore
import AISwitchInference
import AppKit
import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    @State private var search = ""
    @State private var showReclaim = false
    @State private var showSiri = false
    @State private var siriTarget: Bool?
    @State private var showDelete = false
    @State private var showClearHistory = false
    /// What changed keeps its place for the rest of a visit once it led, so reviewing does not move it away.
    @State private var changesLead = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(model.visibleSections, selection: $model.section) { section in
                Label(section.rawValue, systemImage: section.symbol).tag(section)
                    .padding(.vertical, 3)
            }
            .navigationTitle("AI Switch")
            .navigationSplitViewColumnWidth(min: 175, ideal: 195, max: 240)
            .safeAreaInset(edge: .top) {
                Picker("Perspective", selection: $model.perspective) {
                    ForEach(Perspective.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .help("Standard shows what AI can reach and what changed. Advanced adds Discover, Local AI, process detail, and helper reclamation.")
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("On this Mac").font(.callout.weight(.medium))
                    Text("macOS \(model.os)").font(.caption).foregroundStyle(.secondary)
                    if !model.canWrite {
                        Label("New changes unavailable", systemImage: "lock").font(.caption)
                            .help(model.recoveryStatus)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
        } detail: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        heading
                        if !model.canWrite { RecoveryStorageNotice(model: model) }
                        switch model.section {
                        case .overview: overview
                        case .discover: discovery
                        case .privacy: privacy
                        case .localAI: inference
                        case .history: history
                        }
                    }
                    .frame(maxWidth: 920, alignment: .leading).padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(model.section)
                if !model.message.isEmpty {
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: model.messageSeverity.symbol)
                            .foregroundStyle(model.messageSeverity == .warning ? AnyShapeStyle(.orange) : model.messageSeverity == .failure ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                            .padding(.top, 2)
                            .accessibilityLabel(model.messageSeverity == .failure ? "Failed" : model.messageSeverity == .warning ? "Warning" : model.messageSeverity == .success ? "Done" : "Status")
                        Text(model.message).font(.callout).textSelection(.enabled)
                        Spacer(minLength: 0)
                        Button { model.message = "" } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("Dismiss message")
                            .keyboardShortcut(.cancelAction).help("Dismiss message (Esc)")
                    }.padding(14).background(.bar)
                }
            }
            .navigationTitle(model.section.rawValue)
            .toolbar {
                ToolbarItem {
                    Button { model.refresh() } label: { Label("Refresh readings", systemImage: "arrow.clockwise") }
                        .disabled(model.refreshing).help("Refresh system observations")
                }
            }
        }
        .frame(minWidth: 840, minHeight: 610)
        .onAppear {
            let open = openWindow
            model.openWorkspace = { open(id: "workspace"); NSApp.activate(ignoringOtherApps: true) }
        }
        .confirmationDialog("Request helper termination?", isPresented: $showReclaim, titleVisibility: .visible) {
            Button("Request Termination", role: .destructive) { model.reclaim() }
        } message: {
            Text("Only allowlisted, same-user helpers with matching identities will receive SIGTERM. This may interrupt AI requests, cannot restore their prior state, and may not reduce memory pressure. Helpers may restart.")
        }
        .confirmationDialog("Set Siri preference \(siriTarget == true ? "On" : "Off")?", isPresented: $showSiri, titleVisibility: .visible) {
            Button("Set \(siriTarget == true ? "On" : "Off") and Verify") {
                if let target = siriTarget { model.setSiri(target) }
            }
        } message: {
            Text("The original value will be recorded, then the preference changed and Siri restarted. Readback verifies the stored value, not Siri's behavior. Restore remains available in History; quitting does not restore it automatically.")
        }
        .confirmationDialog("Remove app-managed model files?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Remove Download", role: .destructive) { model.removeModel() }
        } message: { Text("The selected model's managed download and partial files will be deleted. You can download them again. Imported folders are excluded.") }
        .sheet(isPresented: Binding(get: { model.exportPreview != nil }, set: { if !$0 { model.exportPreview = nil } })) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Preview diagnostic export").font(.title2.bold())
                Text("Includes dates, capability IDs, and outcomes. Excludes prompts, responses, paths, setting values, and detailed errors.")
                ScrollView { Text(model.exportPreview ?? "").font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Button("Cancel") { model.exportPreview = nil }
                    Spacer()
                    Button("Save JSON…") {
                        if let text = model.exportPreview { model.saveText(text, name: "AI Switch diagnostics.json", type: .json) }
                        model.exportPreview = nil
                    }.buttonStyle(.borderedProminent)
                }
            }.padding(24).frame(width: 640, height: 460)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.section == .overview ? "Understand this Mac" : model.section.rawValue)
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var subtitle: String {
        switch model.section {
        case .overview: return model.perspective == .advanced
            ? "What AI can reach, what changed since your last review, and the resources AI uses."
            : "What AI can reach on this Mac and what changed since your last review."
        case .discover: return "Find useful capabilities and inspect their evidence, tradeoffs, and recovery limits."
        case .privacy: return "Review observed preferences and choose what this app stores."
        case .localAI: return "Prepare a model, run text inference locally, and release its resources when finished."
        case .history: return "Inspect results and restore eligible changes without replaying old actions."
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 28) {
            // Pending changes lead; otherwise the map leads and the review status follows it.
            let pending = !model.exposureChanges.isEmpty || model.exposureBaselineProblem != nil
            let lead = pending || changesLead
            if lead { WhatChangedView(model: model) }
            ExposureMapView(model: model)
            if !lead { WhatChangedView(model: model) }
            // While changes are pending, What changed owns the next step.
            if model.nextStep != .reviewChanges { WorkloadNextStep(model: model) }
            if model.perspective == .advanced { advancedOverview }
        }
        .onAppear { changesLead = !model.exposureChanges.isEmpty || model.exposureBaselineProblem != nil }
        .onChange(of: model.exposureChanges.isEmpty && model.exposureBaselineProblem == nil) { _, settled in
            if !settled { changesLead = true }
        }
    }

    /// Performance, process detail, reclamation, and the local workload: shown only in Advanced.
    @ViewBuilder private var advancedOverview: some View {
        MemoryMapView(model: model)
        DisclosureGroup("All AI processes") {
            VStack(alignment: .leading, spacing: 10) {
                if model.processList.isEmpty {
                    Text("No catalogued processes in this sample. This does not prove AI features are disabled.")
                        .foregroundStyle(.secondary)
                } else {
                Table(model.processList) {
                    TableColumn("Process", value: \.name).width(min: 170, ideal: 270)
                    TableColumn("PID") { Text(String($0.pid)).monospacedDigit() }.width(65)
                    TableColumn("Feature") { Text($0.feature.rawValue) }.width(min: 80, ideal: 120)
                    TableColumn("Footprint") { Text(model.footprint($0)).monospacedDigit() }.width(min: 85, ideal: 100)
                }.frame(height: 230)
                }
                Text("Process footprints describe observed memory use. They do not prove that an AI request is active or that a feature is disabled.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Darwin process APIs, host memory statistics, and top · Known process catalog · Missing readings remain unavailable")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(.top, 8)
        }
        block("Request helper reclamation") {
            Text("A separate, one-time action. Only the explicit allowlist is eligible; the app cannot tell whether a helper is idle. Administrator termination is unavailable until safe execution-time validation is implemented.")
            let targets = model.processList.filter { Catalog.reclaimable.contains($0.name) }
            if targets.isEmpty { Text("No eligible catalogued helpers in the current sample.").foregroundStyle(.secondary) }
            ForEach(targets) { target in
                value(target.name, model.footprint(target))
            }
            Button("Review and Reclaim…") { showReclaim = true }.disabled(!model.canAct || targets.isEmpty)
                .disabledReason(targets.isEmpty ? "No eligible helpers in the current sample." : model.canAct ? nil : "New changes are unavailable while work is active or recovery storage is not writable.")
            ForEach(Array(model.reclaimResults.enumerated()), id: \.offset) { _, result in
                Text("\(result.target.name): \(result.outcome.description)").font(.callout)
            }
            Text("Termination cannot restore a process's prior state. Reduced readings are observations, not proof of a lasting performance or privacy benefit.")
                .font(.caption).foregroundStyle(.secondary)
        }
        block("Your local workload") {
            value("Inference", model.inferenceState)
            if let name = model.loadedName { value("Loaded model", name) }
            value("Idle-sleep assertion", model.hasAwakeAssertion ? "Active until generation ends" : "Not active")
            Button("Open Local AI") { model.show(.localAI) }
        }
    }

    private var discovery: some View {
        VStack(alignment: .leading, spacing: 18) {
            TextField("Search by capability or desired outcome", text: $search).textFieldStyle(.roundedBorder)
            let matches = Capabilities.all.filter { search.isEmpty || "\($0.name) \($0.category) \($0.purpose)".localizedCaseInsensitiveContains(search) }
            if matches.isEmpty { ContentUnavailableView.search(text: search) }
            ForEach(matches) { capability in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(capability.name).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(capability.kind.rawValue).font(.caption).foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Text(capability.purpose)
                    DisclosureGroup("Evidence and impact") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Source: \(capability.source)")
                            Text("Tradeoff: \(capability.tradeoff)")
                            Text("Recovery: \(capability.recovery)")
                            if let url = capability.sourceURL { Link("Read source documentation", destination: url) }
                        }.font(.callout).foregroundStyle(.secondary).padding(.top, 8)
                    }
                    Button("Open \(capability.destination)") { model.show(WorkspaceSection(rawValue: capability.destination) ?? .overview) }
                    Divider().padding(.top, 8)
                }
            }
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 28) {
            block("Apple Intelligence") {
                ReachConnection(IntelligenceFeatures.source(model.snapshot?.intelligence, warning: model.warning))
                Text("Features Apple's device-management documentation lists under Apple Intelligence. Their behavior on this Mac is not verified here.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Read-only interpretation of undocumented preference keys. This does not verify feature behavior, network traffic, or where requests are processed.")
                    .font(.callout).foregroundStyle(.secondary)
                AdaptiveActions {
                    Button("Open Apple Intelligence & Siri…") { model.openSettings() }
                    if model.warning { Label("Your warning preference is active", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                value("Warn when preferences read as On", model.keepOff ? "On" : "Off")
                value("Notification delivery", model.notificationStatus)
                SettingsLink { Text("Change in Settings…") }
            }
            block("Siri") {
                if let exposure = model.exposure {
                    ReachConnection(.siri(exposure), empty: "No catalogued system extensions")
                } else {
                    value("Observed preference", model.status(model.snapshot?.siri))
                }
                Text("Experimental preference control with recorded original and verified readback. Uses your user account and restarts Siri.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Set Siri Preference \(model.snapshot?.siri == true ? "Off" : "On")…") {
                    siriTarget = !(model.snapshot?.siri ?? false)
                    showSiri = true
                }
                    .disabled(!model.canAct || model.snapshot?.siri == nil || !model.recoveryRecords.isEmpty)
                    .disabledReason(!model.recoveryRecords.isEmpty ? "Review the existing Siri change in History first."
                        : model.snapshot?.siri == nil ? "The Siri preference reads as Unknown, so no change can be prepared."
                        : model.canAct ? nil : unavailableReason)
                if !model.recoveryRecords.isEmpty { Button("Review existing change first") { model.section = .history } }
            }
            block("Mac privacy permissions") {
                Text("Use Apple's interface to review app access to protected data. AI Switch does not infer other apps' permissions or network behavior.")
                Button("Open Privacy & Security…") { model.openSettings(privacy: true) }
            }
            block("AI Switch data") {
                Text("What AI Switch keeps, and where it goes.").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 14) {
                    DataFlowRow(symbol: "text.bubble", item: "Conversations", destinationSymbol: "memorychip", destination: "Memory only",
                                detail: "Until cleared or the app quits. Local inference uses prepared model files.")
                    DataFlowRow(symbol: "square.and.arrow.down", item: "Saved conversations", destinationSymbol: "doc", destination: "A file you choose",
                                detail: "Only through Save Conversation.")
                    DataFlowRow(symbol: "clock.arrow.circlepath", item: "Operation history", destinationSymbol: "internaldrive", destination: "This Mac, 30 days",
                                detail: "Checked hourly and on launch while recovery storage is writable. Unresolved recovery records are retained.")
                    DataFlowRow(symbol: "arrow.down.circle", item: "Model downloads", destinationSymbol: "network", destination: "Hugging Face and its file hosts",
                                detail: "Contacted only when you request a model. Files remain until you remove app-managed downloads.")
                    DataFlowRow(symbol: "doc.text.magnifyingglass", item: "Diagnostic export", destinationSymbol: "eye", destination: "Previewed, then saved by you",
                                detail: "Redacted; no automatic upload.")
                    DataFlowRow(symbol: "chart.bar.xaxis", item: "Analytics", destinationSymbol: "icloud.slash", destination: "Not collected",
                                detail: "No remote analytics or automatic diagnostic upload.")
                }
            }
        }
    }

    private var inference: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let reason = NativeRuntime.readiness { Label(reason, systemImage: "exclamationmark.triangle") }
            block("Model library") {
                Picker("Model", selection: $model.selectedModelID) {
                    ForEach(ModelDescriptor.catalog) { item in Text(item.name).tag(item.id) }
                }.frame(maxWidth: 360, alignment: .leading).disabled(!model.canAct || model.loadedName != nil)
                    .onChange(of: model.selectedModelID) { _, _ in model.selectCatalogModel() }
                if let name = model.importedName {
                    value("Imported folder", name)
                    Button("Use selected catalog model") { model.selectCatalogModel() }.disabled(!model.canAct || model.loadedName != nil)
                } else if let item = model.selectedModel {
                    Text(item.note).font(.callout).foregroundStyle(.secondary)
                    Text("\(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)) download · \(item.license) · Pinned revision \(item.revision.prefix(12))")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("Model source and terms", destination: URL(string: "https://huggingface.co/\(item.id)/tree/\(item.revision)")!)
                }
                modelActions
                if !model.canLoad, model.loadedName == nil, !model.busy, NativeRuntime.readiness == nil {
                    Text("Download or import a model to enable loading.").font(.caption).foregroundStyle(.secondary)
                }
                if model.inferencePhase == .downloading {
                    ProgressView(value: model.progress) { Text(model.progressDetail).font(.caption) }
                    Text("Progress advances as each file is verified. A large weight file can take several minutes.").font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("Storage and model trust") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(model.libraryRoot.path).font(.caption).textSelection(.enabled)
                        Text("Pinned downloads are checked against their artifact hashes. Imports are validated for structure and stay user-owned. Hashes do not prove publisher trust. Custom executable model code is not supported.").font(.callout)
                        AdaptiveActions {
                            SettingsLink { Text("Change in Settings…") }
                            Button("Remove Selected Download…", role: .destructive) { showDelete = true }
                                .disabled(!model.canAct || model.loadedName != nil || model.importedName != nil)
                        }
                    }.padding(.top, 8)
                }
                value("Session", model.loadedName.map { "\($0) · \(model.inferenceState)" } ?? model.inferenceState)
                if let readings = model.releaseReadings { ResourceReleaseView(readings: readings) }
            }
            block("Generation settings") {
                GenerationPresetControls(model: model)
                HStack(spacing: 24) {
                    Stepper("Output limit: \(model.settings.maxTokens) tokens", value: $model.settings.maxTokens, in: 16...2048, step: 16)
                    Spacer()
                    Button("Reset") { model.settings = InferenceSettings() }
                }
                HStack {
                    Text("Temperature").frame(width: 100, alignment: .leading)
                    Slider(value: $model.settings.temperature, in: 0...1.5, step: 0.1)
                        .accessibilityLabel("Temperature")
                        .accessibilityValue(model.settings.temperature.formatted(.number.precision(.fractionLength(1))))
                    Text(model.settings.temperature, format: .number.precision(.fractionLength(1))).monospacedDigit().frame(width: 32)
                }
                HStack {
                    Text("Top-p").frame(width: 100, alignment: .leading)
                    Slider(value: $model.settings.topP, in: 0.1...1, step: 0.05)
                        .accessibilityLabel("Top-p")
                        .accessibilityValue(model.settings.topP.formatted(.number.precision(.fractionLength(2))))
                    Text(model.settings.topP, format: .number.precision(.fractionLength(2))).monospacedDigit().frame(width: 32)
                }
                Text("Lower temperature reduces randomness. Top-p limits the token sampling pool. Settings apply to the next turn; seed 42 and a 4,096-token rotating cache bound this preview's workflow.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Start each generation with fresh context", isOn: $model.freshContext)
                Toggle("Prevent idle system sleep during generation", isOn: $model.keepAwake)
                Text("The idle-sleep assertion lasts only for generation. Stop waits for runtime work to settle before releasing it. Display sleep, explicit sleep, and lid-close sleep still apply; battery use may increase.")
                    .font(.caption).foregroundStyle(.secondary)
            }.disabled(!model.canAct)
            if model.loadedName == nil, model.transcript.isEmpty, model.runs.isEmpty {
                LocalAIPlanView(model: model)
            } else {
                block("Conversation") {
                    if model.transcript.isEmpty {
                        Text("Load a model, then enter a prompt. Conversation content stays in memory unless you explicitly save it.")
                            .foregroundStyle(.secondary).padding(.vertical, 12)
                    }
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.transcript) { line in
                            VStack(alignment: .leading, spacing: 6) {
                                if line.startsFreshContext {
                                    Label("New context", systemImage: "arrow.counterclockwise").font(.caption).foregroundStyle(.secondary)
                                }
                                Text(line.role).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                                Text(line.text.isEmpty ? (line.state == .streaming ? "Waiting for output…" : "No output returned.") : line.text).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if line.contextEnded {
                                    Label(line.state == .stopped ? "Stopped · context reset" : "Failed · context reset", systemImage: "arrow.counterclockwise")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text("The next turn starts a new context; earlier messages remain here for reference.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 6)
                        }
                    }
                    if model.prompt.utf8.count > 16_384 {
                        Label("Prompt exceeds 16 KiB. Shorten it; your draft is preserved.", systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.red)
                    }
                    Text("Prompt").font(.callout.weight(.medium))
                    TextEditor(text: $model.prompt).font(.body).frame(height: 90)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(.separator))
                        .accessibilityLabel("Prompt").disabled(!model.canGenerate)
                    SplitActions {
                        Button("Generate") { model.generate() }.buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: [.command])
                            .disabled(!model.canGenerate || model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .disabledReason(model.loadedName == nil ? "Load a model first."
                            : !model.canGenerate ? unavailableReason
                            : model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a prompt first." : nil)
                        Button("Stop") { model.stop() }.disabled(!model.busy || !model.inferencePhase.canStop)
                    } trailing: {
                        Button("Clear Conversation") { model.clearConversation() }.disabled(!model.canRelease || model.transcript.isEmpty)
                        Button("Save Conversation…") { model.saveTranscript() }.disabled(model.busy || model.transcript.isEmpty)
                    }
                }
                block("Measured runs") { WorkloadResultsView(model: model) }
            }
        }
    }

    private var unavailableReason: String {
        model.canWrite ? "Unavailable while other work is running." : "Unavailable because recovery storage cannot record new changes."
    }

    /// One prominent model action, following readiness: Download → Load → (loaded) Unload.
    @ViewBuilder private var modelActions: some View {
        AdaptiveActions {
            if model.loadedName != nil {
                Button("Unload") { model.unload() }.disabled(!model.canRelease)
            } else if model.canLoad {
                Button("Load Model") { model.loadModel() }.buttonStyle(.borderedProminent)
                if model.importedName == nil {
                    Button("Verify Files") { model.downloadModel() }.disabled(!model.canAct)
                }
                Button("Import Folder…") { model.importModel() }.disabled(!model.canAct)
            } else {
                Button(model.selectedModel.map { "Download (\(ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file)))" } ?? "Download") {
                    model.downloadModel()
                }.buttonStyle(.borderedProminent)
                    .disabled(!model.canAct || model.importedName != nil || NativeRuntime.readiness != nil)
                    .disabledReason(NativeRuntime.readiness ?? (model.importedName != nil ? "An imported folder is selected. Use the catalog model to download." : model.canAct ? nil : unavailableReason))
                Button("Import Folder…") { model.importModel() }.disabled(!model.canAct)
            }
        }
    }

    private var history: some View {
        let newestFirst = Array(model.records.reversed())
        let attention = newestFirst.filter(HistoryEntry.needsReview)
        let recent = HistoryEntry.entries(newestFirst.filter { !HistoryEntry.needsReview($0) })
        return VStack(alignment: .leading, spacing: 20) {
            SplitActions {
                Button("Preview Diagnostic Export…") { model.previewExport() }
            } trailing: {
                Button("Clear Resolved History…") { showClearHistory = true }.disabled(!model.canAct || recent.isEmpty)
            }
            Text("Original settings are retained before a change. Restoration compares the current value with the recorded change. Equal-value comparisons cannot detect an external change away and back again; inspect System Settings when unsure.")
                .font(.callout).foregroundStyle(.secondary)
            if model.records.isEmpty {
                ContentUnavailableView("No recorded operations", systemImage: "clock.arrow.circlepath", description: Text("Actions appear here with their verified outcomes and recovery options."))
            }
            if !attention.isEmpty {
                Text("Needs your review").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(attention) { record in historyRow(record) }
                }
            }
            if !recent.isEmpty {
                if !attention.isEmpty { Text("Recent").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader) }
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(recent) { entry in
                        switch entry {
                        case .record(let record): historyRow(record)
                        case .generations(let records): generationGroup(records)
                        }
                    }
                }
            }
        }
        .confirmationDialog("Clear resolved history?", isPresented: $showClearHistory, titleVisibility: .visible) {
            Button("Clear Resolved History", role: .destructive) { model.clearHistory() }
        } message: { Text("Completed, cancelled, failed, and restored records are removed. Records that need recovery are kept.") }
    }

    private func historyRow(_ record: OperationRecord) -> some View {
        HStack(alignment: .top, spacing: 14) {
            TimelineMarker(capability: record.capability, state: record.state)
            historyContent(record)
        }
    }

    private func historyContent(_ record: OperationRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(ModelDescriptor.readableTitle(record.title)).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                stateLabel(record.state)
            }
            Text(record.created.formatted()).font(.caption).foregroundStyle(.secondary)
            if record.capability == "siri.preference" {
                // The change itself: original state to requested state.
                HStack(spacing: 8) {
                    StateChip(value: record.original)
                    Image(systemName: "arrow.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    StateChip(value: record.intended)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Original \(model.status(record.original)), requested \(model.status(record.intended))")
            }
            Text(ModelDescriptor.readableTitle(record.detail)).font(.callout).textSelection(.enabled)
            if record.capability == "siri.preference", record.state.needsRecovery {
                AdaptiveActions {
                    Button("Check and Restore Original") { model.restore(record) }.buttonStyle(.borderedProminent)
                    Button("Keep Current; Dismiss Recovery") { model.keepCurrent(record) }
                    Button("Open Settings…") { model.openSettings() }
                }.disabled(!model.canAct)
            }
        }
        .padding(.bottom, 14)
        .accessibilityElement(children: .contain)
    }

    private func generationGroup(_ records: [OperationRecord]) -> some View {
        HStack(alignment: .top, spacing: 14) {
            TimelineMarker(capability: "mlx.generation", state: nil)
            generationContent(records)
        }
    }

    private func generationContent(_ records: [OperationRecord]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(records) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(record.created.formatted()).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                stateLabel(record.state)
                            }
                            Text(record.detail).font(.callout).textSelection(.enabled)
                        }.accessibilityElement(children: .contain)
                    }
                }.padding(.top, 8)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(records.count) local generations · \(ModelDescriptor.readableTitle(records[0].title).replacingOccurrences(of: "Local generation · ", with: ""))")
                        .font(.headline).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(records.last!.created.formatted()) – \(records[0].created.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.bottom, 14)
    }

    @ViewBuilder private func stateLabel(_ state: OperationRecord.State) -> some View {
        if state.needsRecovery || state == .failed {
            Label(state.label, systemImage: state == .failed ? "xmark.octagon" : "exclamationmark.circle")
                .font(.callout.weight(.medium)).fixedSize()
                .accessibilityLabel("Operation status: \(state.label)")
        } else {
            Text(state.label).font(.caption).foregroundStyle(.secondary).fixedSize()
                .accessibilityLabel("Operation status: \(state.label)")
        }
    }

    private func block<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
    }
    private func value(_ label: String, _ text: String) -> some View {
        EvidenceValue(label: label, value: text)
    }
}

struct MenuSummary: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("AI Switch").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let date = model.snapshot?.date, model.exposure != nil {
                    Text("Observed \(date.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let exposure = model.exposure {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(ReachSource.all(exposure, warning: model.warning)) { MiniReachRow(source: $0) }
                }
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
            let changes = model.exposureChanges.count
            if changes > 0 {
                Button { model.section = .overview; openWorkspace() } label: {
                    Label(changes == 1 ? "1 change since your last review" : "\(changes) changes since your last review", systemImage: "arrow.triangle.2.circlepath")
                }.buttonStyle(.link).font(.callout)
            }
            Divider()
            if model.perspective == .advanced {
                if let snapshot = model.snapshot, snapshot.systemFootprints {
                    MiniMemoryBar(snapshot: snapshot)
                } else {
                    Text("Measuring helper memory…").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !model.recoveryRecords.isEmpty { Label("\(model.recoveryRecords.count) change(s) available for recovery", systemImage: "arrow.uturn.backward").font(.callout) }
            if model.perspective == .advanced || model.loadedName != nil || model.busy {
                Text(model.loadedName.map { "\($0) · \(model.inferenceState)" } ?? model.inferenceState).font(.callout)
            }
            if model.hasAwakeAssertion { Label("Keeping awake for generation", systemImage: "sun.max").font(.caption) }
            if model.busy, model.inferencePhase.canStop || model.inferencePhase == .stopping {
                Button("Stop Work") { model.stop() }.disabled(model.inferencePhase == .stopping)
            }
            Button("Open AI Switch") { openWorkspace() }.buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
            HStack {
                Button("Privacy") { model.section = .privacy; openWorkspace() }
                if model.perspective == .advanced { Button("Local AI") { model.show(.localAI); openWorkspace() } }
                Button("History") { model.section = .history; openWorkspace() }
            }.font(.callout)
            HStack {
                SettingsLink { Text("Settings…") }
                Spacer()
                Button("Quit") { model.requestQuit() }
            }.font(.callout)
        }.padding(18).frame(width: 350)
        .onAppear {
            let open = openWindow
            model.openWorkspace = { open(id: "workspace"); NSApp.activate(ignoringOtherApps: true) }
        }
    }
    private func openWorkspace() {
        openWindow(id: "workspace")
        NSApp.activate(ignoringOtherApps: true)
    }
}
