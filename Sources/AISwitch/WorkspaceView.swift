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
    @AccessibilityFocusState(for: .voiceOver) private var readingFocus: WorkspaceLocation?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(model.visibleSections, selection: $model.section) { section in
                Label(section.rawValue, systemImage: section.symbol).tag(section)
                    .padding(.vertical, 3)
                    // List doesn't report choosing the row that is already selected; that shows all of it.
                    .simultaneousGesture(TapGesture().onEnded { model.selectSection(section) })
            }
            .navigationTitle("AI Switch")
            .navigationSplitViewColumnWidth(min: 175, ideal: 195, max: 240)
            .safeAreaInset(edge: .top) {
                Picker("Perspective", selection: $model.perspective) {
                    ForEach(Perspective.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .help("Standard shows what AI can reach and what changed. Advanced adds Discover, Local AI and Harnesses, plus AI process detail and asking helpers to quit.")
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
                        if let focus = model.focusedTarget {
                            HStack(spacing: 16) {
                                Button { model.goBack() } label: {
                                    Label("Back to \(model.origin?.title ?? model.section.rawValue)", systemImage: "chevron.backward")
                                }
                                .help("Return to \(model.origin?.title ?? model.section.rawValue). View › Back has the keyboard shortcut.")
                                if model.origin?.section != model.section || model.origin?.focus != nil {
                                    Button("Show all of \(model.section.rawValue)") { model.showFullSection() }
                                        .help("Show the complete \(model.section.rawValue) section instead of \(focus.title).")
                                }
                            }
                            .buttonStyle(.link)
                        }
                        switch model.section {
                        case .overview: overview
                        case .discover: discovery
                        case .privacy: privacy
                        case .localAI: inference
                        case .harnesses: HarnessesView(model: model)
                        case .history: history
                        }
                    }
                    .frame(maxWidth: 920, alignment: .leading).padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(location)
                if !model.message.isEmpty {
                    Divider()
                    StatusMessageView(model: model)
                }
            }
            .navigationTitle(model.section.rawValue)
            .toolbar {
                ToolbarItem {
                    Button { model.userRefresh() } label: { Label("Refresh readings", systemImage: "arrow.clockwise") }
                        // Stays enabled: a request during an automatic refresh is queued, so the button never blinks off.
                        .help("Refresh system observations")
                }
            }
        }
        .frame(minWidth: 840, minHeight: 610)
        .onAppear {
            let open = openWindow
            model.openWorkspace = { open(id: "workspace"); NSApp.activate() }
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
                Text("Preview diagnostic export").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("Includes redacted operation dates, capability IDs, and outcomes. When available, also includes your reviewed AI setting values, provider and app identifiers, local user ID, and macOS version/build. Excludes prompts, responses, file paths, and detailed errors. Review the JSON before sharing.")
                ScrollView { Text(model.exportPreview ?? "").font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Button("Cancel") { model.exportPreview = nil }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Save JSON…") {
                        if let text = model.exportPreview { model.saveText(text, name: "AI Switch diagnostics.json", type: .json) }
                        model.exportPreview = nil
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 640, height: 460)
                .accessibilityAction(.escape) { model.exportPreview = nil }
        }
        .sheet(isPresented: Binding(get: { model.guidedReview != nil }, set: { if !$0 { model.closeGuidedReview() } })) {
            GuidedReviewSheet(model: model)
        }
        .sheet(isPresented: Binding(get: { model.exposureReportDraft != nil }, set: { if !$0 { model.closeExposureReport() } })) {
            ExposureReportSheet(model: model)
        }
        .sheet(isPresented: Binding(get: { model.actionPlan != nil }, set: { if !$0 { model.closeActionPlan() } })) {
            ActionPlanSheet(model: model).interactiveDismissDisabled(model.actionPlan?.isWorking == true)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.section == .overview ? "Understand this Mac" : model.section.rawValue)
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityLabel(model.focusedTarget.map { "\($0.title), \(model.section.rawValue)" }
                    ?? (model.section == .overview ? "Understand this Mac" : model.section.rawValue))
                .accessibilityFocused($readingFocus, equals: location)
                // Only a new navigation location mounts this heading. Sampling and status updates
                // retain the same location and must not pull VoiceOver away from the user's reading.
                .onAppear { readingFocus = location }
            // A focused task names itself on screen, matching what VoiceOver hears in the heading.
            Text(model.focusedTarget.map { "\($0.title) · one part of \(model.section.rawValue)" } ?? subtitle)
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var location: WorkspaceLocation { model.location }
    private var subtitle: String {
        switch model.section {
        case .overview: return model.perspective == .advanced
            ? "What AI can reach, what changed since your last review, and the resources AI uses."
            : "What AI can reach on this Mac and what changed since your last review."
        case .discover: return "Find useful capabilities and inspect their evidence, tradeoffs, and recovery limits."
        case .privacy: return "Review observed preferences and choose what this app stores."
        case .localAI: return "Prepare a model, run text inference locally, and release its resources when finished."
        case .harnesses: return "See which coding agents are on this Mac, whether each matches its publisher, and what changed in their skills and agents."
        case .history: return "Inspect results and restore eligible changes without replaying old actions."
        }
    }

    enum CodingAgentsPlacement: Equatable { case withLeadingNextStep, belowMap }

    /// Where Advanced Overview draws the Coding agents block: beside a leading next step, otherwise below the map,
    /// whatever the next step is (pending exposure changes included). nil when there are no lines.
    static func codingAgentsPlacement(nextStep: NextStep, hasLines: Bool) -> CodingAgentsPlacement? {
        guard hasLines else { return nil }
        return nextStep == .reviewRecovery || nextStep == .activeWork ? .withLeadingNextStep : .belowMap
    }

    private func codingAgentsShown(_ placement: CodingAgentsPlacement) -> Bool {
        Self.codingAgentsPlacement(nextStep: model.nextStep, hasLines: !model.overviewHarnessSummaryLines.isEmpty) == placement
    }

    /// Advanced only: each coding agent's impact line. The lines are computed once per check, not here.
    @ViewBuilder private var codingAgentsBlock: some View {
        let lines = model.overviewHarnessSummaryLines
        if !lines.isEmpty {
            block("Coding agents") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines, id: \.label) { Text("\($0.label): \($0.line)").fixedSize(horizontal: false, vertical: true) }
                    Button("Open Harnesses") { model.harnessPane = .skills; model.showHarnesses(for: nil) }
                }
            }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 28) {
            if model.nextStepLeads { WorkloadNextStep(model: model) }
            if codingAgentsShown(.withLeadingNextStep) { codingAgentsBlock }
            switch model.focusedTarget {
            case .memory?: MemoryMapView(model: model)
            case .processes?: block("AI processes") { processReadings }
            case .reclamation?: reclamation
            default: overviewReadings
            }
        }
    }

    private var overviewReadings: some View {
        VStack(alignment: .leading, spacing: 28) {
            // Pending changes lead; otherwise the map leads and the review status follows it.
            let lead = model.exposureReviewPending || changesLead
            if lead { WhatChangedView(model: model) }
            ExposureMapView(model: model)
            if !lead { WhatChangedView(model: model) }
            // While changes are pending, What changed owns the next step.
            if !model.nextStepLeads, model.nextStep != .reviewChanges { WorkloadNextStep(model: model) }
            if codingAgentsShown(.belowMap) { codingAgentsBlock }
            if model.perspective == .advanced { advancedOverview }
        }
        // The view remounts on every location change, including a perspective switch or Back, so keep the
        // lead for the rest of the Overview visit and drop it only when the user leaves Overview.
        .onAppear {
            let requested = model.takeChangesRequest()
            changesLead = requested || model.exposureReviewPending || changesLead
        }
        .onDisappear { if model.section != .overview { changesLead = false } }
        .onChange(of: model.exposureReviewPending) { _, pending in
            if pending { changesLead = true }
        }
        .onChange(of: model.changesRequested) { _, requested in
            if requested, model.takeChangesRequest() { changesLead = true }
        }
    }

    /// Performance, process detail, reclamation, and the local workload: shown only in Advanced.
    @ViewBuilder private var advancedOverview: some View {
        MemoryMapView(model: model)
        DisclosureGroup("All AI processes") { processReadings }
        reclamation
        block("Your local workload") {
            value("Inference", model.inferenceState)
            if let name = model.loadedName { value("Loaded model", name) }
            value("Idle-sleep assertion", model.hasAwakeAssertion ? "Active until generation ends" : "Not active")
            Button("Open Local AI") { model.show(.localAI) }
        }
    }

    private var processReadings: some View {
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

    private var reclamation: some View {
        block("Request helper reclamation") {
            Text("A separate, one-time action. Only the explicit allowlist is eligible; the app cannot tell whether a helper is idle. Helpers owned by macOS need the administrator password, one helper per request.")
            let targets = model.processList.filter { Catalog.reclaimable.contains($0.name) }
            if targets.isEmpty { Text("No eligible catalogued helpers in the current sample.").foregroundStyle(.secondary) }
            ForEach(targets) { target in
                value(target.name, model.footprint(target))
            }
            Button("Review and Reclaim…") { showReclaim = true }.disabled(because: targets.isEmpty ? "No eligible helpers in the current sample." : model.canAct ? nil : "New changes are unavailable while work is active or recovery storage is not writable.")
            Button("Plan Several Changes…") { model.openActionPlan() }.disabled(because: model.planDisabledReason)
            ForEach(Array(model.reclaimResults.enumerated()), id: \.offset) { _, result in
                Text("\(result.target.name): \(result.outcome.description)").font(.callout)
            }
            AdminQuitRows(model: model).padding(.top, 6)
            Text("Termination cannot restore a process's prior state. Reduced readings are observations, not proof of a lasting performance or privacy benefit.")
                .font(.caption).foregroundStyle(.secondary)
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
                    Button(capability.actionTitle) { model.openCapability(capability) }
                    Divider().padding(.top, 8)
                }
            }
        }
    }

    private var privacy: some View {
        Group {
            switch model.focusedTarget {
            case .settingsPane(let pane)?: SettingsMapView(model: model, focusedPane: pane)
            case .aiSettings?: SettingsMapView(model: model)
            case .siri?: siriControl
            case .permissions?: privacyPermissions
            default: allPrivacy
            }
        }
    }

    private var allPrivacy: some View {
        VStack(alignment: .leading, spacing: 28) {
            SettingsMapView(model: model)
            GuidedReviewEntry(model: model)
            ExposureReportEntry(model: model)
            AssetFoldersView(model: model)
            siriControl
            privacyPermissions
            block("AI Switch data") {
                Text("What AI Switch keeps, and where it goes.").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 14) {
                    DataFlowRow(symbol: "text.bubble", item: "Conversations", destinationSymbol: "memorychip", destination: "Memory only",
                                detail: "Until cleared or the app quits. Local inference uses prepared model files.")
                    DataFlowRow(symbol: "square.and.arrow.down", item: "Saved conversations", destinationSymbol: "doc", destination: "A file you choose",
                                detail: "Only through Save Conversation.")
                    DataFlowRow(symbol: "doc.text", item: "AI settings report", destinationSymbol: "doc", destination: "A file you choose",
                                detail: "Only through Export Report. Readings, caveats and your answers; never uploaded.")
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

    private var siriControl: some View {
        block("Siri") {
            // Full Privacy already shows the Siri reading in its map group (D5); the focused task repeats it here.
            if model.focusedTarget == .siri { value("Observed preference", ExposureMapView.onOff(model.snapshot?.siri)) }
            Text(Self.siriExplanation)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(Self.siriActionTitle(model.snapshot?.siri)) {
                guard let current = model.snapshot?.siri else { return }
                siriTarget = !current
                showSiri = true
            }
            .disabled(because: !model.recoveryRecords.isEmpty ? "Review the existing Siri change in History first."
                : model.snapshot?.siri == nil ? "The Siri preference reads as Unknown, so no change can be prepared."
                : model.canAct ? nil : unavailableReason)
            if !model.recoveryRecords.isEmpty { Button("Review existing change first") { model.show(.history) } }
        }
    }

    /// The Siri action names the change only when the current value is known; an Unknown reading never
    /// implies Off through a "Set … On" label.
    static func siriActionTitle(_ observed: Bool?) -> String {
        switch observed {
        case true?: "Set Siri Preference Off…"
        case false?: "Set Siri Preference On…"
        case nil: "Change Siri Preference…"
        }
    }

    static let siriExplanation = "Experimental. AI Switch records the current setting first, then checks that the new one was saved. "
        + "It can't confirm how Siri behaves. Uses your user account and restarts Siri."

    private var privacyPermissions: some View {
        block("Mac privacy permissions") {
            Text("Use Apple's interface to review app access to protected data. AI Switch does not infer other apps' permissions or network behavior.")
            Button("Open Privacy & Security…") { model.openSettings(privacy: true) }
        }
    }

    private var inference: some View {
        Group {
            if model.focusedTarget == .keepAwake {
                block("Keep awake during generation") { keepAwakeControls }
                    .disabled(because: model.mutationDisabledReason)
            } else if model.focusedTarget == .cloudModels {
                // The model-files subsection alone, as a task with Back and Show All (DR14, K2).
                LocalServersView(model: model, modelFilesOnly: true)
            } else {
                fullInference
                Divider()
                LocalServersView(model: model)
            }
        }
    }

    private var keepAwakeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Prevent idle system sleep during generation", isOn: $model.keepAwake)
            Text("The idle-sleep assertion lasts only for generation. Stop waits for runtime work to settle before releasing it. Display sleep, explicit sleep, and lid-close sleep still apply; battery use may increase.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var fullInference: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let reason = NativeRuntime.readiness { Label(reason, systemImage: "exclamationmark.triangle") }
            // Active work or quitting blocks every model action; said once here. A storage failure already
            // has its notice above, and preconditions such as "Unload first" stay in tooltips (design D10).
            if model.canWrite, let reason = model.mutationDisabledReason { Label(reason, systemImage: "exclamationmark.circle") }
            block("Model library") {
                Picker("Model", selection: $model.selectedModelID) {
                    ForEach(ModelDescriptor.catalog) { item in Text(item.name).tag(item.id) }
                }.frame(maxWidth: 360, alignment: .leading).disabled(because: model.modelSelectionDisabledReason)
                    .onChange(of: model.selectedModelID) { _, _ in model.selectCatalogModel() }
                if let reason = model.modelSelectionDisabledReason { Text(reason).font(.callout) }
                if let name = model.importedName {
                    value("Imported folder", name)
                    Button("Use selected catalog model") { model.selectCatalogModel() }.disabled(because: model.modelSelectionDisabledReason)
                } else if let item = model.selectedModel {
                    Text(item.note).font(.callout).foregroundStyle(.secondary)
                    Text("\(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)) download · \(item.license) · Pinned revision \(item.revision.prefix(12))")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("Model source and terms", destination: URL(string: "https://huggingface.co/\(item.id)/tree/\(item.revision)")!)
                }
                modelActions
                if model.canAct, !model.canLoad, model.loadedName == nil, NativeRuntime.readiness == nil {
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
                                .disabled(because: model.modelRemovalDisabledReason)
                        }
                        if let reason = model.modelRemovalDisabledReason { Text(reason).font(.callout) }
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
                keepAwakeControls
            }.disabled(because: model.mutationDisabledReason)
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
                        .accessibilityLabel("Prompt").disabled(because: model.generationDisabledReason)
                    SplitActions {
                        Button("Generate") { model.generate() }.buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: [.command])
                            .disabled(because: model.generationDisabledReason
                            ?? (model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a prompt first." : nil))
                        Button("Stop") { model.stop() }.disabled(because: model.stopDisabledReason)
                    } trailing: {
                        Button("Clear Conversation") { model.clearConversation() }.disabled(because: model.clearConversationDisabledReason)
                        Button("Save Conversation…") { model.saveTranscript() }.disabled(because: model.saveConversationDisabledReason)
                    }
                    if let reason = model.generationDisabledReason { Text(reason).font(.callout) }
                }
                block("Measured runs") { WorkloadResultsView(model: model) }
            }
        }
    }

    private var unavailableReason: String {
        model.mutationDisabledReason ?? "This action is unavailable."
    }

    /// One prominent model action, following readiness: Download → Load → (loaded) Unload.
    @ViewBuilder private var modelActions: some View {
        AdaptiveActions {
            if model.loadedName != nil {
                Button("Unload") { model.unload() }.disabled(because: model.canRelease ? nil : "Wait for active work to settle before unloading.")
            } else if model.canLoad {
                Button("Load Model") { model.loadModel() }.buttonStyle(.borderedProminent)
                if model.importedName == nil {
                    Button("Verify Files") { model.downloadModel() }.disabled(because: model.mutationDisabledReason)
                }
                Button("Import Folder…") { model.importModel() }.disabled(because: model.modelSelectionDisabledReason)
            } else {
                Button(model.selectedModel.map { "Download (\(ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file)))" } ?? "Download") {
                    model.downloadModel()
                }.buttonStyle(.borderedProminent)
                    .disabled(because: NativeRuntime.readiness ?? (model.importedName != nil ? "An imported folder is selected. Use the catalog model to download." : model.canAct ? nil : unavailableReason))
                Button("Import Folder…") { model.importModel() }.disabled(because: model.modelSelectionDisabledReason)
            }
        }
    }

    private var history: some View {
        let newestFirst = Array(model.records.reversed())
        let attention = newestFirst.filter(HistoryEntry.needsReview)
        let recent = HistoryEntry.entries(newestFirst.filter { !HistoryEntry.needsReview($0) })
        // Reading order: what needs review, then the records (or the empty state), then how restoring works,
        // then the housekeeping actions.
        return VStack(alignment: .leading, spacing: 20) {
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
            if !model.records.isEmpty {
                // Standard keeps the caveat one click away; Advanced shows it in full.
                if model.perspective == .standard {
                    DisclosureGroup("How restoring works") {
                        Text(Self.restorationCaveat).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Text(Self.restorationCaveat).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            SplitActions {
                Button("Preview Diagnostic Export…") { model.previewExport() }
                Button("Plan Several Changes…") { model.openActionPlan() }.disabled(because: model.planDisabledReason)
            } trailing: {
                Button("Clear Resolved History…") { showClearHistory = true }
                    .disabled(because: model.mutationDisabledReason ?? (recent.isEmpty ? "There is no resolved history to clear." : nil))
            }
        }
        .confirmationDialog("Clear resolved history?", isPresented: $showClearHistory, titleVisibility: .visible) {
            Button("Clear Resolved History", role: .destructive) { model.clearHistory() }
        } message: { Text("Completed, cancelled, failed, and restored records are removed. Records that need recovery are kept.") }
    }

    static let restorationCaveat = "Original settings are retained before a change. Restoration compares the current value with the recorded change. Equal-value comparisons cannot detect an external change away and back again; inspect System Settings when unsure."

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
            if record.routeEdit != nil { RouteEditHistoryView(model: model, record: record) }
            if record.capability == "siri.preference", record.state.needsRecovery {
                AdaptiveActions {
                    Button("Check and Restore Original") { model.restore(record) }.buttonStyle(.borderedProminent)
                        .disabled(because: model.mutationDisabledReason)
                    Button("Keep Current; Dismiss Recovery") { model.keepCurrent(record) }
                        .disabled(because: model.mutationDisabledReason)
                    // Only opens System Settings, so it stays available as the manual route (design D9).
                    Button("Open Settings…") { model.openSettings() }
                }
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
    var updater: SoftwareUpdater?
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("AI Switch").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let date = model.snapshot?.date, model.exposure != nil {
                        Text("Observed \(date.formatted(date: .omitted, time: .shortened))").font(.caption)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    if let exposure = model.exposure {
                        ForEach(ReachSource.all(exposure, warning: model.warning)) { MiniReachRow(source: $0) }
                    } else {
                        ProgressView { Text("Reading observed AI settings…").foregroundStyle(.primary) }.controlSize(.small)
                    }
                    let changes = model.exposureChanges.count
                    if changes > 0 {
                        Button { model.requestChangesOnOverview(); openWorkspace() } label: {
                            Label(changes == 1 ? "1 change since your last review" : "\(changes) changes since your last review", systemImage: "arrow.triangle.2.circlepath")
                        }.buttonStyle(.link).font(.callout)
                    }
                }
            }
            Divider()
            if model.perspective == .advanced || model.loadedName != nil || model.busy || model.hasAwakeAssertion || !model.recoveryRecords.isEmpty
                || model.harnessFailureLine != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let line = model.harnessFailureLine {
                        // The same line Overview shows, only for a failed publisher check.
                        Button { model.showHarnesses(for: model.harnessAttention); openWorkspace() } label: {
                            Label(line, systemImage: "xmark.octagon").font(.callout)
                        }
                        .buttonStyle(.link)
                        .help("Review in Harnesses")
                        .accessibilityHint("Opens Harnesses with what was checked and how to fix it.")
                    }
                    if !model.recoveryRecords.isEmpty {
                        // The most urgent line in the menu is also the way to act on it.
                        Button { model.show(.history); openWorkspace() } label: {
                            Label(AppModel.recoveryLine(model.recoveryRecords.count), systemImage: "arrow.uturn.backward").font(.callout)
                        }
                        .buttonStyle(.link)
                        .help("Review in History")
                        .accessibilityHint("Opens History to review before restoring.")
                    }
                    if model.perspective == .advanced {
                        if let snapshot = model.snapshot, snapshot.systemFootprints {
                            MiniMemoryBar(snapshot: snapshot)
                        } else {
                            Text("Measuring helper memory…").font(.caption)
                        }
                    }
                    if model.perspective == .advanced || model.loadedName != nil || model.busy {
                        Text(model.loadedName.map { "\($0) · \(model.inferenceState)" } ?? model.inferenceState)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if model.hasAwakeAssertion { Label("Keeping awake for generation", systemImage: "sun.max").font(.caption) }
                    if model.busy, model.inferencePhase.canStop || model.inferencePhase == .stopping {
                        Button("Stop Work") { model.stop() }.disabled(because: model.inferencePhase == .stopping ? "Waiting for runtime work to settle." : nil)
                    }
                }
            }
            VStack(spacing: 8) {
                Button { openWorkspace() } label: {
                    Text("Open AI Switch").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                    .help("Open the full AI Switch workspace.")
                HStack(spacing: 8) {
                    Button { model.show(.privacy); openWorkspace() } label: { MenuActionLabel("Privacy").frame(maxWidth: .infinity) }
                        .help("Review AI settings and what this app stores.")
                    if model.perspective == .advanced {
                        Button { model.show(.localAI); openWorkspace() } label: { MenuActionLabel("Local AI").frame(maxWidth: .infinity) }
                            .help("Prepare and run a local model.")
                    }
                    Button { model.show(.history); openWorkspace() } label: { MenuActionLabel("History").frame(maxWidth: .infinity) }
                        .help("Review recorded operations and recovery options.")
                }.buttonStyle(.borderless).font(.callout)
            }
            if let updater { MenuUpdateRow(updater: updater, model: model).buttonStyle(.borderless).font(.callout) }
            Divider()
            HStack {
                SettingsLink { MenuActionLabel("Settings…") }
                    .help("Open AI Switch settings (⌘,).")
                Spacer()
                Button { model.requestQuit() } label: { MenuActionLabel("Quit") }
            }.buttonStyle(.borderless).font(.callout)
        }.padding(18).frame(width: 350)
        .onAppear {
            let open = openWindow
            model.openWorkspace = { open(id: "workspace"); NSApp.activate() }
        }
    }
    private func openWorkspace() {
        openWindow(id: "workspace")
        NSApp.activate()
    }
}

/// Native borderless controls stay readable when enabled and retain their disabled distinction.
private struct MenuActionLabel: View {
    let title: LocalizedStringKey
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title).foregroundStyle(isEnabled ? Color.primary : Color.secondary)
    }
}
