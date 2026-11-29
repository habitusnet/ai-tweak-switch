import AISwitchCore
import SwiftUI

/// Overview's answer to "what can AI on this Mac reach": each AI source is a node joined to what it
/// reaches. Solid accent connections reflect On/enabled settings; dashed connections show installed
/// capability with an Off, not-enabled, or Unknown source. Neither depicts observed requests.
/// macOS 27 has one AI settings pane, so the map has one link to it.
struct ExposureMapView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("What AI can reach").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(observed.map { "What AI can reach, observed \($0)" } ?? "What AI can reach")
                if let observed {
                    Text("Observed \(observed)").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                Spacer(minLength: 12)
                SettingsPaneLink(model: model)
            }
            if let exposure = model.exposure {
                let changed = Set(model.exposureChanges.map(\.label))
                VStack(alignment: .leading, spacing: 10) {
                    Text(Self.summary(exposure)).font(.title3).fixedSize(horizontal: false, vertical: true)
                    if model.perspective == .standard {
                        // One line; the topics themselves live in Privacy (design D3/D4).
                        if let line = model.exposureSummary.flatMap(Self.unreadableLine) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(line + " ·").font(.callout).foregroundStyle(.secondary)
                                Button("Check in Privacy") { model.show(.privacy) }.buttonStyle(.link).font(.callout)
                            }
                        }
                    } else if let summary = model.exposureSummary, !summary.text.isEmpty {
                        Text(summary.text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(summary.spoken)
                    }
                    if !model.osVerified {
                        Text("Readings not checked for macOS \(ExposureReader.minorVersion(model.os))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    // One route to Privacy: the Standard unreadable line carries it when shown.
                    if !(model.perspective == .standard && model.exposureSummary.flatMap(Self.unreadableLine) != nil) {
                        Button("See all AI settings in Privacy") { model.show(.privacy) }.buttonStyle(.link)
                    }
                    if Self.hasDormantReach(exposure) { legend }
                }
                // The full settings list lives in Privacy; Overview keeps the reach map.
                ForEach(exposure.sections.filter { $0.id != .moreSettings }) { section in
                    group(section, exposure, changed: changed)
                }
                // A reading that changes, and its tag, fade rather than jump; opacity only, so Reduce Motion keeps it.
                .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.25), value: changed)
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var observed: String? {
        guard model.exposure != nil, let date = model.snapshot?.date else { return nil }
        return date.formatted(date: .omitted, time: .shortened)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout {
                ReachChip(label: "On / enabled", symbol: "circle.fill", tone: .active)
                ReachChip(label: "Off / not enabled", symbol: "circle.dashed", tone: .dormant)
                ReachChip(label: "Unknown", symbol: "questionmark.circle", tone: .unknown)
            }
            Text("Connections show installed capabilities and observed settings, not current requests.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .controlSize(.small)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Solid connections reflect On or enabled settings. Dashed connections show installed capabilities with an Off or not enabled source. Dotted connections with a question mark show a source whose setting is Unknown. Connections do not show current requests.")
    }

    @ViewBuilder
    private func group(_ section: ExposureState.Section, _ exposure: ExposureState, changed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(section.title).font(.headline).accessibilityAddTraits(.isHeader)
                if section.id == .providers, changed.contains("Outside AI providers") { ChangedTag() }
            }
            switch section.id {
            case .apple: apple(exposure, changed: changed)
            case .siriReach: siri(exposure, changed: changed)
            case .moreSettings: EmptyView()
            case .providers: providers(exposure, changed: changed)
            }
            Text(section.note).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func apple(_ exposure: ExposureState, changed: Set<String>) -> some View {
        ReachConnection(.appleIntelligence(exposure, warning: model.warning), changedLabels: changed)
        ExposureRow(label: "Siri AI (Beta)", value: ExposureReader.betaLabel(exposure.siriAIBeta, installed: exposure.siriAIAppInstalled),
                    changed: changed.contains("Siri AI (Beta)"))
        ProfileRestrictions(exposure: exposure, os: model.os, changed: changed)
    }

    @ViewBuilder
    private func siri(_ exposure: ExposureState, changed: Set<String>) -> some View {
        ReachConnection(.siri(exposure), changedLabels: changed, empty: "No catalogued system extensions")
        let hiddenLabel = "Apps hidden from Siri suggestions"
        if let hidden = exposure.hiddenFromSiriSuggestions, !hidden.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(hiddenLabel).foregroundStyle(.secondary)
                    if changed.contains(hiddenLabel) { ChangedTag() }
                }
                FlowLayout { ForEach(hidden.sorted(), id: \.self) { ReachChip(label: $0, symbol: "eye.slash", tone: .neutral) } }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hiddenLabel): \(hidden.sorted().joined(separator: ", "))\(changed.contains(hiddenLabel) ? ", changed since your last review" : "")")
        } else {
            ExposureRow(label: hiddenLabel, value: exposure.hiddenFromSiriSuggestions == nil ? "Unknown" : "None", changed: changed.contains(hiddenLabel))
        }
    }

    @ViewBuilder
    private func providers(_ exposure: ExposureState, changed: Set<String>) -> some View {
        let sources = ReachSource.providers(exposure)
        if !sources.isEmpty {
            ForEach(sources) { source in
                ReachConnection(source, changedLabels: changed,
                                empty: exposure.providers?.first { $0.name == source.name }?.features == nil ? "Features Unknown" : "No features listed")
            }
        } else {
            ExposureRow(label: "Installed providers", value: exposure.providers == nil ? "Unknown" : "None",
                        changed: changed.contains("Outside AI providers"))
        }
    }

    // MARK: Reading the observations

    static func onOff(_ value: Bool?) -> String { value.map { $0 ? "On" : "Off" } ?? "Unknown" }
    /// The warning is part of the state text, so it is read and spoken, not carried by the symbol alone.
    static func state(_ value: Bool?, warning: Bool) -> String { onOff(value) + (warning ? " · warning active" : "") }
    static func tone(_ value: Bool?) -> ReachTone { value.map { $0 ? .active : .dormant } ?? .unknown }

    static func hasDormantReach(_ exposure: ExposureState) -> Bool {
        (exposure.siri != true && !exposure.siriDataReach.isEmpty)
            || (exposure.providers ?? []).contains { $0.enabled != true && $0.features?.isEmpty != true }
    }

    /// Standard's count line: the settings AI Switch can't read, plus readers that failed (Unknown). Both
    /// come from the summary buckets, so Standard and Advanced count the same settings. nil when both are 0.
    static func unreadableLine(_ summary: ExposureSummary) -> String? {
        var parts: [String] = []
        if summary.needsChecking > 0 { parts.append(PrivacyReviewTopic.unreadableCount(summary.needsChecking)) }
        if summary.unknown > 0 { parts.append("\(summary.unknown) Unknown") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// One plain sentence per source, built only from the readings shown below it.
    static func summary(_ exposure: ExposureState) -> String {
        var parts: [String] = []
        switch exposure.appleIntelligence {
        case true?: parts.append("Apple Intelligence is on.")
        case false?: parts.append("Apple Intelligence is off.")
        case nil: parts.append("Apple Intelligence reads as Unknown.")
        }
        let areas = exposure.siriDataReach.count
        switch exposure.siri {
        case true?: parts.append(areas == 0 ? "Siri is on." : "Siri is on, with actions for \(areas) \(areas == 1 ? "area" : "areas").")
        case false?: parts.append("Siri is off.")
        case nil: parts.append("Siri reads as Unknown.")
        }
        switch exposure.providers {
        case nil: parts.append("Outside providers are Unknown.")
        case let list? where list.isEmpty: parts.append("No outside AI provider is installed.")
        case let list?:
            for provider in list {
                switch provider.enabled {
                case true?:
                    if let count = provider.features?.count {
                        parts.append("\(provider.name) is enabled for \(count) \(count == 1 ? "feature" : "features").")
                    } else {
                        parts.append("\(provider.name) is enabled; the features it can be used in are Unknown.")
                    }
                case false?: parts.append("\(provider.name) is installed but not enabled.")
                case nil: parts.append("\(provider.name) is installed; whether it is enabled is Unknown.")
                }
            }
        }
        return parts.joined(separator: " ")
    }

    static func symbol(forReach label: String) -> String {
        switch label {
        case "Messages": "message"
        case "Phone": "phone"
        case "Photos": "photo.on.rectangle"
        case "Notifications": "bell.badge"
        case "Notebook": "book.closed"
        case "Video": "play.rectangle"
        case "Location": "location"
        case "Media playback": "playpause"
        default: "app"
        }
    }

    static func symbol(forFeature feature: String) -> String {
        switch feature {
        case "writingTools": "pencil.line"
        case "imagePlayground": "paintpalette"
        case "visualIntelligence": "eye"
        case "systemAssistant": "waveform"
        case "shortcuts": "square.stack.3d.up"
        default: "sparkles"
        }
    }
}

/// A configuration profile drawn as a source joined to what it restricts (9A), plus the forced download
/// server and the RemoveMacAI marker when either is present. "None" stays the stored value; the display
/// never says "unrestricted".
struct ProfileRestrictions: View {
    let exposure: ExposureState
    let os: String
    let changed: Set<String>
    /// Overview's compact rows for the download server and marker; Privacy passes false and lists them as
    /// SettingRows with visible provenance (design D16).
    var showsRows = true
    private var major: String { os.split(separator: ".").first.map(String.init) ?? os }
    var body: some View {
        let profile = "Restricted by a configuration profile"
        if let restricted = exposure.blockedByProfile, !restricted.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ReachConnection(source: .init(name: "Configuration profile", symbol: "lock.shield", state: "Restricts these features",
                                              tone: .blocked, changed: changed.contains(profile)),
                                reachLabel: "Restricts", reach: restricted.map { .init(label: $0, symbol: "nosign", tone: .restricted) },
                                reachChanged: false, reachNote: "Effect on macOS \(major) isn't verified.")
                Text("Effect on macOS \(major) isn't verified.")
                    .font(.caption).foregroundStyle(.secondary).padding(.leading, 44).accessibilityHidden(true)
            }
        } else {
            ExposureRow(label: profile, value: exposure.blockedByProfile == nil ? "Unknown" : "No forced restrictions found",
                        changed: changed.contains(profile))
        }
        if showsRows, let overrides = exposure.downloadOverrides, !overrides.isEmpty {
            let label = "Download server set by a profile"
            ExposureRow(label: label, value: overrides.map { ExposureReader.assetFolderNames[$0] ?? $0 }.joined(separator: ", "),
                        changed: changed.contains(label), provenance: .profile)
        }
        if showsRows, exposure.removeMacAIMarker != false {
            let found = exposure.removeMacAIMarker == true
            ExposureRow(label: "RemoveMacAI marker", value: found ? "Found" : "Unknown", changed: changed.contains("RemoveMacAI marker"),
                        provenance: found ? .profile : .unknown)
        }
        // Privacy keys a profile forces (0.8): shown when found or Unknown; None stays in Privacy.
        if showsRows, exposure.privacyRestrictions != [] {
            let label = "Privacy restrictions set by a profile"
            ExposureRow(label: label, value: exposure.privacyRestrictions?.joined(separator: ", ") ?? "Unknown",
                        changed: changed.contains(label), provenance: exposure.privacyRestrictions == nil ? .unknown : .profile)
        }
    }
}

/// Where a reading comes from (8A). Words carry it; the symbol only reinforces it.
enum Provenance: Equatable {
    case observed, confirmed, profile, needsChecking, unknown

    var symbol: String {
        switch self {
        case .observed: "eye"
        case .confirmed: "checkmark.circle"
        case .profile: "lock.shield"
        case .needsChecking: "magnifyingglass"
        case .unknown: "questionmark.circle"
        }
    }
    var word: String {
        switch self {
        case .observed: "Observed"
        case .confirmed: "You confirmed"
        case .profile: "Set by a profile"
        case .needsChecking: "Needs checking"
        case .unknown: "Unknown"
        }
    }

    static func of(_ row: ExposureState.Section.Row) -> Provenance {
        if row.readerID.needsUserCheck { return .needsChecking }
        if row.isUnknown { return .unknown }
        let profile: Set<ExposureReaderID> = [.profileRestrictions, .downloadOverrides, .removeMacAIMarker, .privacyRestrictions]
        return profile.contains(row.readerID) && row.value != "None" ? .profile : .observed
    }
}

/// How a node or reach item is drawn. Words carry the state; tone only reinforces it.
enum ReachTone: Equatable {
    /// `blocked` marks removed items in What changed (struck through); `restricted` marks what a profile restricts (dashed).
    case active, dormant, unknown, warning, blocked, restricted, neutral

    var color: Color {
        switch self {
        case .active: .accentColor
        case .warning: .orange
        default: .secondary
        }
    }
    /// What a source's reach is drawn as: active and Unknown carry through, anything else reads as inactive.
    /// Unknown reach must never look like Off (the rule that Unknown is never Off).
    var reach: ReachTone { self == .active || self == .unknown ? self : .dormant }

    /// Stroke pattern for a given dash length: Unknown is dotted, other inactive states are dashed, active is solid.
    func dash(_ length: CGFloat) -> [CGFloat] {
        switch self {
        case .unknown: [1, length * 0.8]
        case .dormant, .restricted: [length, length]
        default: []
        }
    }
}

/// The small question-mark badge Unknown sources and reach carry, so Unknown is told apart by shape, not only by words.
struct UnknownBadge: View {
    var size: CGFloat = 9
    var body: some View {
        Image(systemName: "questionmark.circle.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.secondary)
            .background(Circle().fill(.background).padding(1))
            .accessibilityHidden(true)
    }
}

/// One AI source and what it reaches, built once so the map, the menu, and Privacy read alike.
struct ReachSource: Identifiable {
    let name: String
    let symbol: String
    let state: String
    let tone: ReachTone
    let reachLabel: String?
    let reach: [ReachChip]
    /// The caveat the chips' tooltips carry, spoken once for the whole row.
    var reachNote: String? = nil
    /// Evidence limits stay attached to the source when read as one accessibility element.
    var evidenceNote: String? = nil
    var scope: String? = nil
    /// What one reach chip counts as, for places that show a count instead of the chips.
    var reachUnit: (one: String, many: String) = ("feature", "features")
    var id: String { name }

    func reachCount(_ count: Int) -> String { "\(count) \(count == 1 ? reachUnit.one : reachUnit.many)" }

    static func appleIntelligence(_ exposure: ExposureState, warning: Bool) -> ReachSource {
        .init(name: "Apple Intelligence", symbol: "sparkles", state: ExposureMapView.state(exposure.appleIntelligence, warning: warning),
              tone: warning ? .warning : ExposureMapView.tone(exposure.appleIntelligence), reachLabel: nil, reach: [],
              evidenceNote: SettingsMapView.limitation(.appleIntelligence), scope: "Writing and image settings need separate review.")
    }

    static func siri(_ exposure: ExposureState) -> ReachSource {
        let tone = ExposureMapView.tone(exposure.siri)
        return .init(name: "Siri", symbol: "waveform", state: ExposureMapView.onOff(exposure.siri), tone: tone,
                     reachLabel: "Siri actions installed for",
                     reach: exposure.siriDataReach.map { .init(label: $0, symbol: ExposureMapView.symbol(forReach: $0), tone: tone.reach,
                                                               detail: "A Siri action extension for \($0) is installed. Installed does not mean Siri has used it.") },
                     reachNote: "Installed does not mean Siri has used it.",
                     evidenceNote: "Reads the stored Siri preference; it doesn't verify Siri's behavior.", reachUnit: ("area", "areas"))
    }

    static func providers(_ exposure: ExposureState) -> [ReachSource] {
        (exposure.providers ?? []).map { provider in
            let tone: ReachTone = provider.enabled == true ? .active : provider.enabled == false ? .dormant : .unknown
            return .init(name: provider.name, symbol: "bubble.left.and.bubble.right",
                         state: provider.enabled.map { $0 ? "Enabled" : "Installed, not enabled" } ?? "Installed; enabled state Unknown",
                         tone: tone, reachLabel: "\(provider.name) can be used in",
                         reach: (provider.features ?? []).map { .init(label: ExposureReader.featureLabel($0), symbol: ExposureMapView.symbol(forFeature: $0), tone: tone.reach,
                                                              detail: "\(provider.name) lists \(ExposureReader.featureLabel($0)) as a feature it can be used in.") },
                         evidenceNote: SettingsMapView.limitation(.providers))
        }
    }

    static func all(_ exposure: ExposureState, warning: Bool) -> [ReachSource] {
        [appleIntelligence(exposure, warning: warning), siri(exposure)] + providers(exposure)
    }
}

extension ReachSource {
    /// The change labels for a source: its own reading, then what it reaches. Overview and Privacy both use
    /// these, so a change is tagged the same way on each screen.
    static func changeFlags(_ name: String, in changed: Set<String>) -> (source: Bool, reach: Bool) {
        switch name {
        case "Apple Intelligence": (changed.contains(name), false)
        case "Siri": (changed.contains(name), changed.contains("Siri actions installed for"))
        default: (changed.contains("\(name) extension"), changed.contains("\(name) can be used in"))
        }
    }
}

extension ReachConnection {
    init(_ source: ReachSource, changedLabels: Set<String>, empty: String? = nil) {
        let flags = ReachSource.changeFlags(source.name, in: changedLabels)
        self.init(source, changed: flags.source, reachChanged: flags.reach, empty: empty)
    }

    init(_ source: ReachSource, changed: Bool = false, reachChanged: Bool = false, empty: String? = nil) {
        self.init(source: .init(name: source.name, symbol: source.symbol, state: source.state, tone: source.tone, changed: changed),
                  reachLabel: source.reachLabel, reach: source.reach, reachChanged: reachChanged, empty: empty,
                  reachNote: source.reachNote, evidenceNote: source.evidenceNote, scope: source.scope)
    }
}

/// An AI source joined to what it reaches.
struct ReachConnection: View {
    struct Source {
        let name: String
        let symbol: String
        let state: String
        let tone: ReachTone
        let changed: Bool
    }
    let source: Source
    let reachLabel: String?
    let reach: [ReachChip]
    let reachChanged: Bool
    var empty: String? = nil
    var reachNote: String? = nil
    var evidenceNote: String? = nil
    var scope: String? = nil

    private static let node: CGFloat = 34

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            sourceNode.frame(width: 200, alignment: .leading)
            if reachLabel != nil {
                connector.padding(.top, Self.node / 2 - 1).padding(.trailing, 10)
                VStack(alignment: .leading, spacing: 6) {
                    if reach.isEmpty, let empty {
                        Text(empty).foregroundStyle(.secondary)
                    } else {
                        FlowLayout { ForEach(reach, id: \.label) { $0 } }
                    }
                    if reachChanged { ChangedTag() }
                }
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let scope {
                Text(scope).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            } else {
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var sourceNode: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle().fill(source.tone == .active || source.tone == .warning ? source.tone.color.opacity(0.16) : .clear)
                Circle().strokeBorder(source.tone.color.opacity(source.tone == .active ? 0 : 0.6),
                                      style: StrokeStyle(lineWidth: 1.2, dash: source.tone.dash(3)))
                Image(systemName: source.tone == .warning ? "exclamationmark.triangle.fill" : source.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(source.tone.color)
            }
            .frame(width: Self.node, height: Self.node)
            .overlay(alignment: .bottomTrailing) { if source.tone == .unknown { UnknownBadge(size: 11).offset(x: 3, y: 3) } }
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(source.name).font(.body.weight(.semibold))
                    if source.changed { ChangedTag() }
                }
                Text(source.state).font(.callout)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The line from a source to its reach: solid when the reach is active, dashed when it is not.
    private var connector: some View {
        let active = source.tone == .active
        return HStack(spacing: -2) {
            Path { path in path.move(to: CGPoint(x: 0, y: 1)); path.addLine(to: CGPoint(x: 26, y: 1)) }
                .stroke(active ? Color.accentColor : Color.secondary.opacity(0.6),
                        style: StrokeStyle(lineWidth: 1.5, dash: active ? [] : source.tone.reach.dash(3)))
                .frame(width: 26, height: 2)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                .foregroundStyle(active ? Color.accentColor : Color.secondary.opacity(0.6))
        }
        .accessibilityHidden(true)
    }

    var spoken: String {
        var parts: [String?] = ["\(source.name): \(source.state)\(source.changed ? ", changed since your last review" : "")", scope]
        if let reachLabel {
            parts.append("\(reachLabel): " + (reach.isEmpty ? (empty ?? "none") : reach.map(\.label).joined(separator: ", "))
                + (reachChanged ? ", changed since your last review" : ""))
            if !reach.isEmpty { parts.append(reachNote) }
        }
        parts.append(evidenceNote)
        return AccessibilityText.sentences(parts)
    }
}

/// One place an AI source reaches.
struct ReachChip: View {
    let label: String
    let symbol: String
    let tone: ReachTone
    /// What the chip stands for, shown on hover so the chip answers a pointer rather than looking inert.
    var detail: String? = nil
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        HStack(spacing: 5) {
            // Accent marks active reach on the icon and fill; the text stays primary for contrast.
            Image(systemName: symbol).imageScale(.small)
                .foregroundStyle(tone == .active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            Text(label).strikethrough(tone == .blocked, color: .secondary)
            if tone == .unknown, symbol != "questionmark.circle" { UnknownBadge(size: controlSize == .small ? 8 : 9) }
        }
        .font(controlSize == .small ? .caption : .callout)
        .padding(.horizontal, controlSize == .small ? 8 : 10)
        .padding(.vertical, controlSize == .small ? 3 : 5)
        .background(Capsule().fill(tone == .active ? Color.accentColor.opacity(0.12) : .clear))
        .overlay(Capsule().strokeBorder(tone == .active ? .clear : Color.secondary.opacity(0.45),
                                        style: StrokeStyle(lineWidth: 1, dash: tone.dash(3))))
        .fixedSize()
        .help(detail ?? "")
    }
}

private struct ChangedTag: View {
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color.accentColor).frame(width: 6, height: 6)
            Text("Changed").font(.caption.weight(.semibold))
        }
        .transition(.opacity)
    }
}

/// One observed reading that has no reach to draw. Long values sit under their label.
private struct ExposureRow: View {
    let label: String
    let value: String
    let changed: Bool
    var provenance: Provenance = .observed
    private var stacked: Bool { value.count > 28 }

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 3) {
                    title
                    Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    title
                    Spacer(minLength: 12)
                    Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
                }
            }
        }
        .padding(.leading, 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value), \(provenance.word.lowercased())\(changed ? ", changed since your last review" : "")")
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if changed { ChangedTag() }
        }
    }
}

/// Lays chips left to right, wrapping to new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(width: proposal.width ?? .infinity, subviews)
        let width = frames.map(\.maxX).max() ?? 0
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (frame, subview) in zip(arrange(width: bounds.width, subviews), subviews) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing; line = max(line, size.height)
        }
        return frames
    }
}

/// Differences from the last reviewed observation; they stay listed until Mark as Reviewed.
struct WhatChangedView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var acknowledged = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What changed").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let problem = model.exposureBaselineProblem {
                Label { Text(problem) } icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
                    .fixedSize(horizontal: false, vertical: true)
                reviewButton(prominent: false)
            } else if let baseline = model.exposureBaseline {
                let changes = model.exposureChanges
                if changes.isEmpty, !model.uncomparedLabels.isEmpty {
                    // New readings replace the checkmark until a review includes them (4A).
                    enrollment
                    Text(caption(baseline)).font(.caption).foregroundStyle(.secondary)
                    AdaptiveActions { reviewButton(prominent: model.nextStep == .reviewChanges) }
                } else if changes.isEmpty {
                    Label {
                        Text(status)
                    } icon: {
                        // One acknowledgement when a review settles the list, not on later visits.
                        Image(systemName: "checkmark.circle").symbolEffect(.bounce, options: .nonRepeating, value: acknowledged)
                    }
                    .transition(.opacity)
                    .onAppear {
                        guard !reduceMotion, model.reviewedThisSession,
                              let reviewed = model.exposureBaseline?.reviewed, Date().timeIntervalSince(reviewed) < 2 else { return }
                        acknowledged += 1
                    }
                    // "Reviewed just now" already says when; the date line would repeat it.
                    if !model.reviewedThisSession {
                        Text(caption(baseline)).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(caption(baseline)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(model.exposureChangeGroups, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.title).font(.headline).accessibilityAddTraits(.isHeader)
                                ForEach(group.items, id: \.change.label) { item in
                                    row(item.change, group: group.title).padding(.leading, item.nested ? 18 : 0)
                                        .transition(.opacity)
                                }
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(changes.count == 1 ? "1 change" : "\(changes.count) changes")
                    // With a real diff, the diff comes first, then the new readings.
                    if !model.uncomparedLabels.isEmpty { enrollment }
                    Text("To limit what changed, use System Settings. Marking as reviewed changes no settings; it only updates what AI Switch compares with.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    AdaptiveActions {
                        // Prominent only when reviewing is the next step, so recovery keeps the lead when both are pending.
                        reviewButton(prominent: model.nextStep == .reviewChanges)
                        SettingsPaneLink(model: model, asButton: true)
                    }
                }
            } else {
                ProgressView("Reading your last review…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The list grows and settles in place; Reduce Motion swaps it without movement.
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.exposureChanges)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.uncomparedLabels)
        .accessibilityElement(children: .contain)
    }

    private var enrollment: some View {
        let labels = model.uncomparedLabels
        return VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("\(labels.count) new \(labels.count == 1 ? "reading isn't" : "readings aren't") compared yet. Marking as reviewed includes them in future comparisons; no settings change.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
            DisclosureGroup("Show them") {
                VStack(alignment: .leading, spacing: 4) { ForEach(labels, id: \.self) { Text($0) } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
            .padding(.leading, 28)
        }
    }

    private var status: String {
        if model.reviewedThisSession, model.enrolledThisSession > 0 {
            let count = model.enrolledThisSession
            return "Reviewed just now. \(count) \(count == 1 ? "reading" : "readings") included in future comparisons."
        }
        if model.reviewedThisSession { return "Reviewed just now. Later changes will be listed here." }
        if model.baselineRecordedThisSession { return "Baseline recorded. Later changes will be listed here." }
        return "No changes since your last review."
    }

    private func caption(_ baseline: ExposureBaseline) -> String {
        let reference = model.baselineRecordedThisSession && !model.reviewedThisSession ? "the baseline recorded" : "your review on"
        var text = "Compared with \(reference) \(baseline.reviewed.formatted(date: .abbreviated, time: .shortened)), macOS \(baseline.osVersion)."
        if baseline.osVersion != model.os { text += " macOS has been updated since then." }
        return text
    }

    private func row(_ change: ExposureChange, group: String) -> some View {
        let symbol = switch change.kind { case .added: "plus.circle"; case .removed: "minus.circle"; case .changed: "arrow.triangle.2.circlepath" }
        let before = change.before ?? "", after = change.after ?? ""
        // A move to or from Unknown is worded as readability, never as On or Off.
        let detail: Text = switch (change.kind, change.transition) {
        case (.changed, .couldNoLongerBeRead): Text("Could no longer be read (was \(before))")
        case (.changed, .canNowBeRead): Text("Can now be read: \(after)")
        case (.added, _): Text("New: \(after)")
        case (.removed, _): Text("No longer observed (was \(before))")
        case (.changed, _): Text("\(before) \(Image(systemName: "arrow.right")) \(after)")
        }
        let spoken = switch (change.kind, change.transition) {
        case (.changed, .couldNoLongerBeRead): "could no longer be read, was \(before)"
        case (.changed, .canNowBeRead): "can now be read, \(after)"
        case (.added, _): "new, \(after)"
        case (.removed, _): "no longer observed, was \(before)"
        case (.changed, _): "changed from \(before) to \(after)"
        }
        let delta = Self.listDelta(change)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(change.label).fontWeight(.medium)
                if let delta {
                    // A list change shows only what it added or removed, in the map's own chips.
                    FlowLayout(spacing: 6) {
                        ForEach(delta.added, id: \.self) { ReachChip(label: $0, symbol: "plus", tone: .active) }
                        ForEach(delta.removed, id: \.self) { ReachChip(label: $0, symbol: "minus", tone: .blocked) }
                    }
                } else {
                    detail.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group), \(change.label): " + (delta.map { delta in
            [delta.added.isEmpty ? nil : "added " + delta.added.joined(separator: ", "),
             delta.removed.isEmpty ? nil : "removed " + delta.removed.joined(separator: ", ")].compactMap { $0 }.joined(separator: "; ")
        } ?? spoken))
    }

    /// Labels whose values are comma-separated lists; other values (such as "Installed, not enabled")
    /// contain commas but are one reading.
    static func isList(_ label: String) -> Bool {
        label.hasSuffix(" can be used in") || ["Siri actions installed for", "Restricted by a configuration profile", "Download server set by a profile",
                                                "Apps hidden from Siri suggestions", "Outside AI providers"].contains(label)
    }

    /// Items a list change added and removed. Unknown on either side keeps the plain wording, so
    /// an unreadable source is never shown as everything being removed.
    static func listDelta(_ change: ExposureChange) -> (added: [String], removed: [String])? {
        guard isList(change.label), change.before != "Unknown", change.after != "Unknown" else { return nil }
        let empty: Set<String> = ["None", "No catalogued system extensions", ""]
        func items(_ value: String?) -> [String] {
            guard let value, !empty.contains(value) else { return [] }
            return value.components(separatedBy: ", ")
        }
        let before = items(change.before), after = items(change.after)
        let delta = (added: after.filter { !before.contains($0) }, removed: before.filter { !after.contains($0) })
        return delta.added.isEmpty && delta.removed.isEmpty ? nil : delta
    }

    private var disabledReason: String? {
        if model.exposure == nil { return "AI settings have not been read yet." }
        if !model.canWrite { return "Recovery storage is not writable, so the review cannot be saved." }
        return nil
    }

    @ViewBuilder private func reviewButton(prominent: Bool) -> some View {
        let button = Button("Mark as Reviewed") { model.markExposureReviewed() }
            .disabled(disabledReason != nil)
            // One tooltip: the reason when disabled, otherwise what the button does.
            .help(disabledReason ?? "Saves what AI Switch observes now as the state later changes are compared with.")
            .accessibilityHint(disabledReason ?? "")
        if prominent { button.buttonStyle(.borderedProminent) } else { button }
    }
}

/// Familiar review topics are actions; their explanations identify why the setting may matter.
struct PrivacyReviewTopics: View {
    let exposure: ExposureState
    var excluding: Set<ExposureReaderID> = []
    let reveal: (SettingsPane) -> Void

    var body: some View {
        let topics = PrivacyReviewTopic.pending(in: exposure, excluding: excluding)
        if !topics.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                let count = topics.reduce(0) { $0 + $1.count(in: exposure, excluding: excluding) }
                Text(PrivacyReviewTopic.unreadableCount(count)).font(.callout.weight(.medium))
                Text("AI Switch can't read these settings. Choose a topic for guidance in Apple's controls.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), alignment: .leading)], alignment: .leading, spacing: 12) {
                    ForEach(topics) { topic in
                        VStack(alignment: .leading, spacing: 4) {
                            let count = topic.count(in: exposure, excluding: excluding)
                            Button { reveal(topic.pane) } label: {
                                Label(count > 1 ? "\(topic.title) (\(count))" : topic.title, systemImage: topic.symbol)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .buttonStyle(.link)
                            .accessibilityHint("\(topic.purpose) Shows where to check it in Privacy.")
                            Text(topic.purpose).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// Privacy's full list of AI settings, grouped by the pane where each is changed (13A). Every row says
/// where its reading comes from (8A); settings AI Switch can't read say so instead of guessing.
struct SettingsMapView: View {
    @ObservedObject var model: AppModel
    var focusedPane: SettingsPane? = nil
    @State private var showPrimaryEvidence = false
    @State private var showMoreSettings = false
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !model.osVerified {
                // Read before the rows; it can't be dismissed (10A).
                Label {
                    Text("macOS \(ExposureReader.minorVersion(model.os)) hasn't been checked with AI Switch; some readings may be incomplete.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("AI settings on this Mac").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(observed.map { "AI settings on this Mac, observed \($0)" } ?? "AI settings on this Mac")
                if let observed { Text("Observed \(observed)").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true) }
            }
            if focusedPane == nil, model.perspective == .standard, let exposure = model.exposure {
                // Each reading appears once, in its pane group below (design D5).
                PrivacyReviewTopics(exposure: exposure, excluding: model.confirmedReaderSet) { model.reveal(.settingsPane($0)) }
            } else if focusedPane == nil, let summary = model.exposureSummary, !summary.text.isEmpty {
                Text(summary.text).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(summary.spoken)
            }
            if let exposure = model.exposure {
                let changed = Set(model.exposureChanges.map(\.label))
                if let focusedPane {
                    let rows = exposure.rows.filter { $0.readerID.pane == focusedPane }
                    let manual = rows.filter { $0.readerID.needsUserCheck }
                    group(focusedPane, rows: model.perspective == .standard && !manual.isEmpty ? manual : rows,
                          exposure: exposure, changed: changed)
                } else if model.perspective == .standard {
                    group(.intelligenceAndSiri, rows: exposure.rows.filter { $0.readerID.pane == .intelligenceAndSiri }, exposure: exposure, changed: changed)
                    // A forced or unreadable profile restriction overrides the user's own settings, so it isn't folded away (D7).
                    if Self.promotesDeviceManagement(exposure) {
                        group(.deviceManagement, rows: exposure.rows.filter { $0.readerID.pane == .deviceManagement }, exposure: exposure, changed: changed)
                    }
                    DisclosureGroup("More AI settings on this Mac", isExpanded: $showMoreSettings) {
                        paneGroups(exposure, panes: Self.morePanes(exposure), changed: changed)
                            .padding(.top, 16)
                    }
                    .help("Review writing and image limits, notifications, Mail, Safari, and profile restrictions.")
                } else {
                    paneGroups(exposure, panes: SettingsPane.allCases, changed: changed)
                }
                if focusedPane == nil {
                    // App preferences follow the observed OS settings instead of sitting among them (D6).
                    VStack(alignment: .leading, spacing: 12) {
                        Text("AI Switch warnings").font(.headline).accessibilityAddTraits(.isHeader)
                        warning
                    }
                }
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var observed: String? {
        guard model.exposure != nil, let date = model.snapshot?.date else { return nil }
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func settingRow(for row: ExposureState.Section.Row, in model: AppModel, changed: Bool,
                           showsLimitation: Bool = true) -> SettingRow {
        let observed = observedValue(for: row)
        let resolution = model.confirmation(for: row.readerID, observed: observed)
        let directlyObservedManualSetting = row.readerID.needsUserCheck && observed != nil
        let provenance: Provenance
        if resolution.confirmedValue != nil {
            provenance = .confirmed
        } else if directlyObservedManualSetting {
            provenance = .observed
        } else {
            provenance = Provenance.of(row)
        }
        var confirmationDate: Date?
        if case .confirmed(_, let answered) = resolution { confirmationDate = answered }
        var conflictDate: Date?
        if case .conflict(let answered) = resolution { conflictDate = answered }
        return SettingRow(label: row.label,
                          value: resolution.confirmedValue.map { $0 ? row.readerID.answerLabels.yes : row.readerID.answerLabels.no } ?? row.value,
                          provenance: provenance, changed: changed,
                          limitation: directlyObservedManualSetting ? nil : limitation(row.readerID),
                          showsLimitation: showsLimitation, detailValue: isListReading(row),
                          confirmationDate: confirmationDate, conflictDate: conflictDate)
    }

    private static func observedValue(for row: ExposureState.Section.Row) -> Bool? {
        switch row.value {
        case row.readerID.answerLabels.yes: true
        case row.readerID.answerLabels.no: false
        default: nil
        }
    }

    /// Standard shows Device Management outside the More disclosure when a restriction is forced or unreadable.
    static func promotesDeviceManagement(_ exposure: ExposureState) -> Bool { exposure.blockedByProfile?.isEmpty != true }

    /// The panes Standard folds under More: not the primary pane, not Keyboard (its only reading, Dictation,
    /// already appears in the primary group), and not a promoted Device Management.
    static func morePanes(_ exposure: ExposureState) -> [SettingsPane] {
        SettingsPane.allCases.filter {
            $0 != .intelligenceAndSiri && $0 != .keyboard && !($0 == .deviceManagement && promotesDeviceManagement(exposure))
        }
    }

    private func paneGroups(_ exposure: ExposureState, panes: [SettingsPane], changed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(panes, id: \.self) { pane in
                let rows = exposure.rows.filter { $0.readerID.pane == pane }
                if !rows.isEmpty { group(pane, rows: rows, exposure: exposure, changed: changed) }
            }
        }
    }

    @ViewBuilder
    private func group(_ pane: SettingsPane, rows: [ExposureState.Section.Row], exposure: ExposureState, changed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: pane.symbol).font(.title3).foregroundStyle(.secondary)
                    .frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(pane.title).font(.headline).accessibilityAddTraits(.isHeader)
                    if model.perspective == .standard {
                        Text(pane.purpose).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(pane.path).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            link(pane)
            if pane == .intelligenceAndSiri, model.perspective == .standard, focusedPane == nil {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(ReachSource.all(exposure, warning: model.warning)) { source in
                        VStack(alignment: .leading, spacing: 6) {
                            ReachConnection(source, changedLabels: changed,
                                            empty: source.name == "Siri" ? "No catalogued system extensions"
                                                : exposure.providers?.first(where: { $0.name == source.name })?.features == nil ? "Features Unknown" : "No features listed")
                            if let note = source.reachNote {
                                Text(note).font(.callout).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if exposure.providers?.isEmpty != false {
                        SettingRow(label: "Outside AI providers", value: exposure.providers == nil ? "Unknown" : "None",
                                   provenance: exposure.providers == nil ? .unknown : .observed,
                                   changed: changed.contains("Outside AI providers"))
                    }
                    // Dictation is changed in Keyboard, so it keeps that path and its own link (D5, D19).
                    if let dictation = exposure.rows.first(where: { $0.readerID == .dictation }) {
                        VStack(alignment: .leading, spacing: 4) {
                            SettingRow(label: dictation.label, value: dictation.value, provenance: Provenance.of(dictation),
                                       changed: changed.contains(dictation.label))
                            Text(SettingsPane.keyboard.path).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            link(.keyboard)
                        }
                    }
                }
                if exposure.providers?.isEmpty == false {
                    Text(Self.limitation(.providers) ?? "").font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Text("Stored preferences do not verify feature behavior or network privacy.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                DisclosureGroup("All settings and evidence", isExpanded: $showPrimaryEvidence) {
                    readings(pane, rows: rows, exposure: exposure, changed: changed).padding(.top, 8)
                }
            } else {
                readings(pane, rows: rows, exposure: exposure, changed: changed)
            }
            Divider().padding(.top, 8)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func readings(_ pane: SettingsPane, rows: [ExposureState.Section.Row], exposure: ExposureState, changed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if pane == .deviceManagement {
                if let restricted = exposure.blockedByProfile, !restricted.isEmpty {
                    ProfileRestrictions(exposure: exposure, os: model.os, changed: changed, showsRows: false)
                } else {
                    let label = "Restricted by a configuration profile"
                    SettingRow(label: label, value: exposure.blockedByProfile == nil ? "Unknown" : "No forced restrictions found",
                               provenance: exposure.blockedByProfile == nil ? .unknown : .observed, changed: changed.contains(label))
                }
                // Set by a profile only for a positive reading; Unknown stays Unknown (Provenance.of).
                ForEach(rows.filter { $0.readerID != .profileRestrictions && $0.value != "None" }, id: \.label) { row in
                    SettingRow(label: row.label, value: row.value, provenance: Provenance.of(row), changed: changed.contains(row.label))
                }
                // An Unknown reading (folders not listable) is shown with the other rows above.
                if exposure.downloadOverrides?.isEmpty == true {
                    let label = "Download server set by a profile"
                    SettingRow(label: label, value: "None", provenance: .observed, changed: changed.contains(label))
                }
                if exposure.privacyRestrictions?.isEmpty == true {
                    let label = "Privacy restrictions set by a profile"
                    SettingRow(label: label, value: "None", provenance: .observed, changed: changed.contains(label))
                }
                if exposure.removeMacAIMarker == false {
                    let label = "RemoveMacAI marker"
                    SettingRow(label: label, value: "None", provenance: .observed, changed: changed.contains(label))
                } else if exposure.removeMacAIMarker == true {
                    Text("The marker names RemoveMacAI's own profile; it doesn't show who installed it.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ProfileNamesPanel(model: model)
            } else {
                ForEach(rows, id: \.label) { row in
                    Self.settingRow(for: row, in: model, changed: changed.contains(row.label),
                                    showsLimitation: row.readerID != .providers || row.label == rows.first(where: { $0.readerID == .providers })?.label)
                        .padding(.leading, row.nested ? 18 : 0)
                        .padding(.top, (row.readerID == .providers && !row.nested) || row.readerID == .siri ? 8 : 0)
                }
            }
            let sources = Array(Set(rows.compactMap(\.readerID.source))).sorted()
            if !sources.isEmpty {
                DisclosureGroup("Where these readings come from") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(sources, id: \.self) { Text($0).font(.caption.monospaced()).textSelection(.enabled) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }
                .font(.caption)
            }
        }
    }

    /// The keep-off warning preference, beside the setting it watches.
    @ViewBuilder private var warning: some View {
        if model.warning {
            Label { Text("Your warning preference is active") } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
        SettingRow(label: "Warn when preferences read as On", value: model.keepOff ? "On" : "Off", provenance: nil, changed: false,
                   limitation: "An AI Switch preference")
        SettingRow(label: "Notification delivery", value: model.notificationStatus, provenance: nil, changed: false)
        SettingsLink { Text("Change in Settings…") }
    }

    @ViewBuilder
    private func link(_ pane: SettingsPane) -> some View {
        if pane.inSystemSettings {
            // An unverified pane opens System Settings; the path above names the pane (decision 2A).
            Button(Self.linkTitle(pane)) { model.openPane(pane) }
                .buttonStyle(.link)
                .help(pane.url == nil ? "Opens System Settings. Follow the path above to reach \(pane.title)." : "Opens \(pane.path).")
        }
    }

    /// A verified pane opens directly; any other opens System Settings, so the label says so and still
    /// names the pane (design D15), which keeps every link distinct for VoiceOver.
    static func linkTitle(_ pane: SettingsPane) -> String {
        pane.url == nil ? "Open System Settings for \(pane.title)…" : "Open \(pane.title) Settings…"
    }

    /// A material limitation of a reading, shown after its provenance.
    static func limitation(_ reader: ExposureReaderID) -> String? {
        switch reader {
        case .providers: "Enabled state comes from a system metrics snapshot that can lag System Settings."
        case .siriActions: "Installed system capabilities, not proof that Siri has used them."
        case .siriDataSharing: "What this number means isn't documented."
        case .appleIntelligence: "Read from an undocumented preference; it doesn't verify feature behavior."
        case _ where reader.needsUserCheck: "AI Switch can't read this setting; check it in the pane above."
        default: nil
        }
    }

    /// Lists read beneath their label instead of spanning the page as a trailing value.
    static func isListReading(_ row: ExposureState.Section.Row) -> Bool {
        switch row.readerID {
        case .siriActions, .hiddenFromSuggestions, .downloadOverrides: return true
        case .providers: return !row.nested || row.label.hasSuffix(" can be used in")
        default: return false
        }
    }
}

/// Familiar destinations explain the setting's relevance while preserving Apple's pane names.
private extension SettingsPane {
    var symbol: String {
        switch self {
        case .intelligenceAndSiri: "sparkles"
        case .screenTime: "hourglass"
        case .keyboard: "keyboard"
        case .notifications: "bell"
        case .analytics: "chart.bar.xaxis"
        case .privacy: "doc.text.magnifyingglass"
        case .mail: "envelope"
        case .safari: "safari"
        case .deviceManagement: "lock.shield"
        }
    }

    var purpose: String {
        switch self {
        case .intelligenceAndSiri: "Review built-in AI, Siri, and outside AI providers."
        case .screenTime: "Review limits for writing and image features."
        case .keyboard: "Review voice input with Dictation."
        case .notifications: "Review AI summaries of notifications."
        case .analytics: "Review the stored Siri and Dictation sharing status."
        case .privacy: "Find Apple's report for AI activity."
        case .mail: "Review summaries and smart replies in Mail."
        case .safari: "Review webpage summaries in Safari."
        case .deviceManagement: "Check whether a profile sets restrictions or download servers."
        }
    }
}

/// One setting: its name and reading on the first line, where the reading comes from on the second (8A).
struct SettingRow: View {
    let label: String
    let value: String
    /// nil for AI Switch's own preferences, which aren't readings of this Mac.
    let provenance: Provenance?
    let changed: Bool
    var limitation: String? = nil
    /// Repeated reader limitations remain in each row's accessibility description.
    var showsLimitation = true
    var detailValue = false
    var confirmationDate: Date? = nil
    var conflictDate: Date? = nil

    var spoken: String {
        "\(label): \(value)\(provenanceSpoken.map { ", \($0)" } ?? "")\(conflictCaption.map { ". \($0)" } ?? "")\(limitation.map { ". \($0)" } ?? "")\(changed ? ", changed since your last review" : "")"
    }

    private var provenanceWord: String? {
        guard let provenance, value != provenance.word else { return nil }
        if provenance == .confirmed, let confirmationDate {
            return "\(provenance.word) on \(Self.answerDate(confirmationDate))"
        }
        return provenance.word
    }

    private var provenanceSpoken: String? {
        provenanceWord.map { String($0.prefix(1)).lowercased() + String($0.dropFirst()) }
    }

    private var conflictCaption: String? {
        conflictDate.map {
            "Observed reading differs from your answer saved on \(Self.answerDate($0)). The observed reading stays primary."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if detailValue, value.count > 28 {
                stackedReading
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        name.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 12)
                        Text(value).fixedSize().textSelection(.enabled)
                    }
                    stackedReading
                }
            }
            let visibleLimitation = showsLimitation ? limitation : nil
            let caption = [conflictCaption ?? provenanceWord, visibleLimitation].compactMap { $0 }.joined(separator: " · ")
            if !caption.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let provenance { Image(systemName: provenance.symbol).imageScale(.small) }
                    Text(caption).fixedSize(horizontal: false, vertical: true)
                }
                .font(visibleLimitation == nil && conflictCaption == nil ? .caption : .callout)
                .foregroundStyle(visibleLimitation == nil && conflictCaption == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private static func answerDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private var stackedReading: some View {
        VStack(alignment: .leading, spacing: 4) {
            name
            Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).fixedSize(horizontal: false, vertical: true)
            if changed { ChangedTag() }
        }
    }
}

/// AI asset folders on disk (3A): a count, a measured total that never looks complete, and the folders.
struct AssetFoldersView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI asset folders on disk").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let exposure = model.exposure {
                if let folders = exposure.assetFolders {
                    Text(summary(folders)).fixedSize(horizontal: false, vertical: true)
                    if let sizes = model.assetSizes {
                        let time = sizes.measured.formatted(date: .omitted, time: .shortened)
                        Text(model.assetSizesStale ? "Sizes from \(time) · folders changed since; Refresh to measure" : "Measured \(time)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Presence on disk doesn't show whether a feature is on or in use.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !folders.isEmpty {
                        DisclosureGroup("Show folders") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(folders, id: \.self) { folder in folderRow(folder) }
                            }
                            .padding(.top, 4)
                        }
                    }
                } else {
                    Label("Folders couldn't be listed", systemImage: "questionmark.circle").foregroundStyle(.secondary)
                }
                AdaptiveActions {
                    let reason = model.measuringAssets ? "Measuring now."
                        : exposure.assetFolders == nil ? "The folders couldn't be listed, so there is nothing to measure." : nil
                    Button(model.measuringAssets ? "Measuring…" : "Refresh") { model.measureAssets(force: true) }
                        .disabled(reason != nil)
                        // One tooltip: the reason when disabled, otherwise what the button does.
                        .help(reason ?? "Measures the folders again. Ordinary refreshes update only the count.")
                        .accessibilityHint(reason ?? "")
                }
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .onAppear { model.measureAssets() }
        .onChange(of: model.exposure?.assetFolderCount) { _, _ in model.measureAssets() }
    }

    private func summary(_ folders: [String]) -> String {
        var parts = ["\(folders.count) \(folders.count == 1 ? "folder" : "folders")"]
        if let sizes = model.assetSizes {
            let measured = ByteCountFormatter.string(fromByteCount: sizes.measuredBytes, countStyle: .file)
            parts.append("at least \(measured) measured")
            if sizes.unmeasured > 0 { parts.append("\(sizes.unmeasured) can't be measured") }
        } else if model.measuringAssets {
            parts.append("Measuring…")
        }
        return parts.joined(separator: " · ")
    }

    private func folderRow(_ folder: String) -> some View {
        let short = ExposureReader.assetShortName(folder)
        let bytes = model.assetSizes?.folders.first { $0.name == folder }.map { $0.bytes }
        let size: String = switch bytes {
        case .some(.some(let value)): ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
        case .some(.none): "Can't be measured"
        case .none: model.measuringAssets ? "Measuring…" : "Not measured"
        }
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(ExposureReader.assetFolderNames[short] ?? short)
                Text(short).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(size).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ExposureReader.assetFolderNames[short] ?? short), \(short): \(size)")
    }
}

/// The one Apple Intelligence & Siri pane that exists on macOS 27; deeper panes are unverified.
struct SettingsPaneLink: View {
    @ObservedObject var model: AppModel
    var asButton = false
    var body: some View {
        let button = Button("Open Apple Intelligence & Siri Settings…") { model.openSettings() }
            .help("Opens Apple Intelligence & Siri in System Settings, where these features, extensions, and App Access are managed.")
        if asButton { button } else { button.buttonStyle(.link) }
    }
}

/// The menu panel's compact map row: a source, its state, and a strip of what it reaches.
struct MiniReachRow: View {
    let source: ReachSource

    var spoken: String {
        var parts: [String?] = ["\(source.name): \(source.state)", source.scope]
        if !source.reach.isEmpty {
            parts.append("\(source.reachLabel ?? "Reaches"): \(source.reach.map(\.label).joined(separator: ", "))")
        }
        parts.append(source.reachNote)
        parts.append(source.evidenceNote)
        return AccessibilityText.sentences(parts)
    }

    private func stateAndReach(_ shown: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(source.state).font(.caption).fixedSize()
            Spacer(minLength: 0)
            strip(shown)
        }
    }

    private func strip(_ shown: Int) -> some View {
        let active = source.tone == .active
        return HStack(spacing: 5) {
            Path { path in path.move(to: CGPoint(x: 0, y: 1)); path.addLine(to: CGPoint(x: 10, y: 1)) }
                .stroke(active ? Color.accentColor : Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: active ? [] : source.tone.reach.dash(2)))
                .frame(width: 10, height: 2)
            ForEach(source.reach.prefix(shown), id: \.label) { chip in
                Image(systemName: chip.symbol).font(.system(size: 10))
                    .foregroundStyle(active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            }
            if source.reach.count > shown {
                Text(shown == 0 ? source.reachCount(source.reach.count) : "+\(source.reach.count - shown)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                Circle().fill(source.tone == .active || source.tone == .warning ? source.tone.color.opacity(0.16) : .clear)
                Circle().strokeBorder(source.tone.color.opacity(source.tone == .active ? 0 : 0.6),
                                      style: StrokeStyle(lineWidth: 1, dash: source.tone.dash(2.5)))
                Image(systemName: source.tone == .warning ? "exclamationmark.triangle.fill" : source.symbol)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(source.tone.color)
            }
            .frame(width: 24, height: 24)
            .overlay(alignment: .bottomTrailing) { if source.tone == .unknown { UnknownBadge(size: 8).offset(x: 2, y: 2) } }
            .padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if source.reach.isEmpty {
                    Text(source.state).font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // State stays readable; shrink the supporting icon strip before stacking it.
                    ViewThatFits(in: .horizontal) {
                        stateAndReach(7)
                        stateAndReach(4)
                        stateAndReach(0)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.state).font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                            strip(0)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .help("\(source.name): \(source.state)" + (source.reach.isEmpty ? "" : ". \(source.reachLabel ?? ""): \(source.reach.map(\.label).joined(separator: ", "))"))
    }
}
