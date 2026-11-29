import AISwitchCore
import SwiftUI

/// Wording for the per-tool routing and account readings and the Local model servers block, kept apart from the
/// views so it can be tested (routing and accounts specs, "Presentation").
enum ReadingPresentation {
    /// Owner gate 7 (the cache lifecycle check) has not confirmed that utilization means "percent used".
    static let usageMeaningConfirmed = false

    static let notVerified = "Actual request destination not verified"
    static let blindSpots = "Not read: project and local settings files, shell profiles and launch-time variables, any of which can change the endpoint."
    static let anotherSignIn = "May be from another sign-in"
    static let differentAccount = "Usage is from a different account than the cached profile"
    static let checkNowHelp = "Re-reads local information; does not refresh provider usage."

    // MARK: Endpoint

    struct EndpointLine: Equatable {
        let value: String
        let sentence: String?
        let caption: String
        /// Set when the file couldn't be read; shown in the caption row.
        let problem: String?
        let showsCloudModelsLink: Bool

        var accessibilityLabel: String {
            AccessibilityText.sentences(["Endpoint in settings: \(value)", sentence, problem, notVerified])
        }
    }

    static func endpointLines(_ route: HarnessRoute, entry: HarnessEntry) -> [EndpointLine] {
        switch route {
        case .notCatalogued:
            // Most tools have no catalogued endpoint setting; a line under each would only repeat that.
            return []
        case .noRedirect(let files):
            return [EndpointLine(value: "none set",
                                 sentence: entry.publisher.map { "\(entry.label) likely uses \($0)'s service." },
                                 caption: "\(notVerified) · Not set in \(files.joined(separator: " or "))",
                                 problem: nil, showsCloudModelsLink: false)]
        case .readings(let readings):
            return readings.map { endpointLine($0) }
        }
    }

    static func endpointLine(_ reading: RouteReading, servers: [LocalServerSpec] = HarnessPresentation.catalogue.localServers ?? []) -> EndpointLine {
        let caption = "\(notVerified) · Set in \(reading.file)"
        switch reading.classification {
        case .localServer(let serverID, let name, _, let running):
            // A documentation-only server's process name isn't confirmed, so not seeing it proves little.
            let documented = servers.first { $0.id == serverID }?.documentationOnly == true
            let stopped = documented ? "\(name)'s documented port, not seen listening" : "\(name) (not running)"
            return EndpointLine(value: running ? "local server · \(name)" : stopped,
                                sentence: "Points at \(name) on this Mac." + (documented ? " \(name) is recognized \(RouteControlPresentation.documentationNote)." : ""),
                                caption: caption, problem: nil, showsCloudModelsLink: serverID == "ollama")
        case .localUnrecognized(let port):
            // A server that can't be identified by process (mlx_lm.server runs inside Python) is named only as a hint.
            let hint = servers.first { $0.processNames.isEmpty && port != nil && $0.defaultPort == port }
                .map { " Port \($0.defaultPort) is \($0.label)'s documented default; AI Switch can't identify that server's process." } ?? ""
            return EndpointLine(value: "local, unrecognized" + (port.map { " · port \($0)" } ?? ""),
                                sentence: "Points at a server on this Mac that AI Switch doesn't recognize." + hint, caption: caption,
                                problem: nil, showsCloudModelsLink: false)
        case .otherHost(let host, let port):
            let shown = host.contains(":") ? "[\(host)]" : host
            return EndpointLine(value: "other host · \(shown)" + (port.map { ":\($0)" } ?? ""),
                                sentence: "Requests may leave this Mac.", caption: caption, problem: nil, showsCloudModelsLink: false)
        case .unknown(let reason):
            return EndpointLine(value: "Unknown", sentence: nil, caption: "\(notVerified) · Couldn't read \(reading.file)",
                                problem: reason, showsCloudModelsLink: false)
        }
    }

    // MARK: Accounts

    struct UsageLine: Equatable {
        let text: String
        let accessibilityLabel: String
    }

    /// What the account part of a tool's summary shows (accounts spec, states table).
    enum AccountBlock: Equatable {
        case none
        case line(String)
        case readings(lines: [UsageLine], caption: String?, warning: String?, details: [String], detailsCaption: String?)
    }

    static func accountBlock(_ account: HarnessAccount, entry: HarnessEntry, now: Date) -> AccountBlock {
        switch account {
        case .notCatalogued: return .none
        case .planInCredentialFile:
            return .line("Plan: not readable. \(shortName(entry)) keeps it in its sign-in file, which AI Switch doesn't open.")
        case .fileMissing: return .line("No account information found")
        case .unreadable(let reason):
            return .readings(lines: [], caption: nil, warning: nil,
                             details: ["Couldn't read account information: \(reason)"], detailsCaption: nil)
        case .read(let reading):
            let differs = reading.identity == .differs
            let lines = reading.usageWindows.map { usageLine($0, fetchedAt: reading.usageFetchedAt, harness: entry.label, differs: differs, now: now) }
            return .readings(lines: lines,
                             caption: lines.isEmpty || differs ? nil : anotherSignIn,
                             warning: differs ? differentAccount : nil,
                             details: details(reading),
                             detailsCaption: reading.profileFetchedAt.map { "Plan fetched by \(entry.label) \(relative($0, now: now))" })
        }
    }

    /// "Codex CLI" keeps it in… reads better as "Codex keeps it in…".
    private static func shortName(_ entry: HarnessEntry) -> String {
        entry.label.hasSuffix(" CLI") ? String(entry.label.dropLast(4)) : entry.label
    }

    /// One usage line, clock-derived at render (D13). Order when states coincide (D22): a passed reset, then an
    /// unknown fetch time, then the normal line; differing caches never present the percentage as current (DR11, DR20).
    static func usageLine(_ window: UsageWindowReading, fetchedAt: Date?, harness: String, differs: Bool, now: Date) -> UsageLine {
        let text: String
        switch window.state {
        case .formatNotRecognized:
            text = "\(window.label): Format not recognized"
        case .value(let utilization, let resetsAt):
            switch window.freshness(fetchedAt: fetchedAt, now: now) {
            case .resetSinceFetch?:
                text = "\(window.label): Window reset since \(harness) fetched this (was \(utilization)%)"
            case .fetchTimeUnknown?, nil:
                text = differs ? "\(window.label): was \(utilization)% · fetch time unknown"
                               : "\(window.label): \(utilization)% · fetch time unknown"
            case .fetched(let fetched)?:
                let amount = differs ? "was \(utilization)%"
                    : usageMeaningConfirmed ? "\(utilization)% used" : "\(utilization)% (meaning not confirmed)"
                text = "\(window.label): \(amount) · resets \(absolute(resetsAt)) · fetched by \(harness) \(relative(fetched, now: now))"
            }
        }
        return UsageLine(text: text, accessibilityLabel: differs ? "\(text). Different account than the cached profile." : text)
    }

    static func details(_ reading: AccountReading) -> [String] {
        var lines: [String]
        switch reading.profile {
        case .formatNotRecognized: lines = ["Plan details: Format not recognized"]
        case .fields(let fields):
            lines = fields.map { field in
                switch field.value {
                case .text(let name): "\(field.label): \(name)"
                case .unrecognizedValue: "\(field.label): Unrecognized value"
                case .flag(let on): "\(field.label): \(on ? "On" : "Off")"
                case .date(let date): "\(field.label): \(date.formatted(date: .abbreviated, time: .omitted))"
                }
            }
        }
        switch reading.identity {
        case .matches: lines.append("Usage cache matches the cached profile. Active sign-in not verified.")
        case .differs: lines.append("Usage cache differs from the cached profile. Active sign-in not verified.")
        case .unknown: lines.append("Usage cache comparison: Unknown. Active sign-in not verified.")
        }
        return lines
    }

    // MARK: Local model servers

    struct ServerRow: Equatable {
        let label: String
        let value: String
        let warning: String?
    }

    static func serverRows(_ scan: ServerScan, servers: [LocalServerSpec] = HarnessPresentation.catalogue.localServers ?? []) -> [ServerRow] {
        scan.distinctListeners.map { listener in
            let documented = servers.first { $0.id == listener.serverID }?.documentationOnly == true
            let scope: String
            var warning: String?
            switch listener.scope {
            case .loopbackOnly: scope = "This Mac only"
            case .allInterfaces: scope = "All interfaces"; warning = "Reachable from other devices on your network"
            case .specific(let address): scope = "Listening on \(address)"
            }
            return ServerRow(label: listener.name,
                             value: "\(listener.port) · \(scope)" + (documented ? " · \(RouteControlPresentation.documentationNote)" : ""),
                             warning: warning)
        }
    }

    static let recognizedServers = "Recognized: Ollama; LM Studio and mlx_lm.server \(RouteControlPresentation.documentationNote). "
        + "mlx_lm.server runs inside Python, so AI Switch can't identify its process and never lists it. Ollama can forward some models to ollama.com."

    static func modelFolderTitle(_ folder: ModelFolderReading) -> String { "Cloud-forwarding model files in \(folder.folder)" }

    // MARK: Times

    static func checkedCaption(_ date: Date?, now: Date) -> String {
        date.map { "Readings checked \(relative($0, now: now))" } ?? "Readings not checked yet"
    }

    static func relative(_ date: Date, now: Date) -> String {
        if abs(now.timeIntervalSince(date)) < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: now)
    }

    static func absolute(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    // MARK: Guidance (R2)

    struct Guidance: Equatable {
        let steps: String
        let example: String
        let undo: String
        let source: String
    }

    /// Publisher-documented text only; sources in docs/THIRD_PARTY_FACTS.md ("Route settings").
    static func guidance(for harnessID: String) -> Guidance? {
        guard harnessID == "claude-code" else { return nil }
        return Guidance(
            steps: "In ~/.claude/settings.json, inside \"env\", set ANTHROPIC_BASE_URL to the local server's address. For Ollama:",
            example: "\"ANTHROPIC_BASE_URL\": \"http://localhost:11434\"",
            undo: "To go back, remove that line. A local model may lack the tool use and context length Claude Code expects.",
            source: "Sources: Claude Code's environment variables reference (ANTHROPIC_BASE_URL); Ollama's API introduction (local Anthropic base URL). "
                + "Ollama also offers `ollama launch claude`, which is Ollama's feature, not AI Switch's; what it changes on disk isn't verified.")
    }
}

/// The routing and account summary under one tool's heading in Harnesses (DR3, DR4).
struct ToolSummaryView: View {
    @ObservedObject var model: AppModel
    let entry: HarnessEntry
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let route = model.routing.harnessRoutes[entry.id], model.routing.takenAt != .distantPast {
                ForEach(Array(ReadingPresentation.endpointLines(route, entry: entry).enumerated()), id: \.offset) { _, line in
                    endpoint(line)
                }
                if route != .notCatalogued {
                    Text(ReadingPresentation.blindSpots).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let guidance = ReadingPresentation.guidance(for: entry.id) { GuidanceView(guidance: guidance) }
                RouteControlView(model: model, entry: entry)
            }
            if let account = model.accounts.harnesses[entry.id], model.accounts.takenAt != .distantPast {
                accountBlock(ReadingPresentation.accountBlock(account, entry: entry, now: now))
            }
        }
    }

    private func endpoint(_ line: ReadingPresentation.EndpointLine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            (Text("Endpoint in settings: ").foregroundStyle(.secondary) + Text(line.value))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if let sentence = line.sentence { Text(sentence).font(.callout).fixedSize(horizontal: false, vertical: true) }
            Text(line.caption + (line.problem.map { " · \($0)" } ?? ""))
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.accessibilityLabel)
        .modifier(CloudLink(show: line.showsCloudModelsLink, model: model))
    }

    @ViewBuilder private func accountBlock(_ block: ReadingPresentation.AccountBlock) -> some View {
        switch block {
        case .none: EmptyView()
        case .line(let text): Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        case .readings(let lines, let caption, let warning, let details, let detailsCaption):
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line.text).monospacedDigit().textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(line.accessibilityLabel)
            }
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if let caption {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            if !details.isEmpty {
                DisclosureGroup("Plan and account details") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(details, id: \.self) { Text($0).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                        if let detailsCaption { Text(detailsCaption).font(.caption).foregroundStyle(.secondary) }
                    }.padding(.top, 4)
                }
            }
        }
    }
}

/// "See cloud-forwarded models in Local AI" under an endpoint that names Ollama (DR7, DR14).
private struct CloudLink: ViewModifier {
    let show: Bool
    let model: AppModel

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            content
            if show {
                Button("See cloud-forwarded models in Local AI") { model.reveal(.cloudModels) }
                    .buttonStyle(.link).font(.callout)
            }
        }
    }
}

/// "Point at a local server…": copyable setting text with its source (R2, DR12).
struct GuidanceView: View {
    let guidance: ReadingPresentation.Guidance

    var body: some View {
        DisclosureGroup("Point at a local server…") {
            VStack(alignment: .leading, spacing: 6) {
                Text(guidance.steps).font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline) {
                    Text(guidance.example).font(.callout.monospaced()).textSelection(.enabled)
                    Spacer(minLength: 12)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(guidance.example, forType: .string)
                    }
                    .accessibilityLabel("Copy setting")
                }
                Text(guidance.undo).font(.callout).fixedSize(horizontal: false, vertical: true)
                Text(guidance.source).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(.top, 4)
        }
    }
}

/// Local AI's "Local model servers" block (DR7, DR12), or only its model-files subsection as a focused task (DR14).
struct LocalServersView: View {
    @ObservedObject var model: AppModel
    var modelFilesOnly = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 12) {
                if !modelFilesOnly {
                    Text("Local model servers").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) { caption(context.date); Spacer(minLength: 12); checkAgain }
                        VStack(alignment: .leading, spacing: 8) { caption(context.date); checkAgain }
                    }
                    servers
                }
                ForEach(Array(model.routing.modelFolders.enumerated()), id: \.offset) { _, folder in modelFiles(folder) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { model.sectionAppeared(.localAI) }
    }

    private func caption(_ now: Date) -> some View {
        Text("Other apps · observed by AI Switch · " + ReadingPresentation.checkedCaption(model.localServersCheckedAt, now: now))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var checkAgain: some View {
        HStack(spacing: 8) {
            if model.routingReading { ProgressView().controlSize(.small) }
            Button(model.routingReading ? "Checking…" : "Check Again") { model.checkLocalServers() }
                .disabled(because: model.routingReading ? "Local model servers are being checked." : nil)
                .help(model.routingReading ? "" : "Re-reads which local model servers are listening. Sends nothing to them.")
        }.fixedSize()
    }

    @ViewBuilder private var servers: some View {
        if model.routing.takenAt != .distantPast {
            if model.routing.servers.someUnreadable {
                Label("Some server details could not be read", systemImage: "questionmark.circle").font(.callout)
            }
            let rows = ReadingPresentation.serverRows(model.routing.servers)
            if rows.isEmpty {
                Text("No recognized local model server found").foregroundStyle(.secondary)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 2) {
                    EvidenceValue(label: row.label, value: row.value)
                    if let warning = row.warning {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text(ReadingPresentation.recognizedServers)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func modelFiles(_ folder: ModelFolderReading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ReadingPresentation.modelFolderTitle(folder)).font(.headline).accessibilityAddTraits(.isHeader)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text("Not linked to a running server or current request. A folder moved with OLLAMA_MODELS isn't detected.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            switch folder.state {
            case .folderNotFound:
                Text("Model folder not found").foregroundStyle(.secondary)
            case .unreadable(let reason):
                Text("Model folder couldn't be read: \(reason)").foregroundStyle(.secondary)
            case .read(let models, let incomplete):
                if !incomplete.isEmpty {
                    DisclosureGroup("Model list incomplete") {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(incomplete, id: \.self) { Text($0).font(.caption) }
                        }
                    }
                }
                if models.isEmpty {
                    Text("No cloud-forwarding model files in \(folder.folder)").foregroundStyle(.secondary)
                } else {
                    ForEach(models, id: \.self) { item in
                        Text("\(item.name) → \(item.remoteHost)").font(.callout.monospaced()).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
