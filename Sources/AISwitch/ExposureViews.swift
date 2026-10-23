import AISwitchCore
import SwiftUI

/// Overview's answer to "what can AI on this Mac reach": each AI source is a node joined to what it
/// reaches. Solid accent reach is active; dashed, dimmed reach is installed while its source reads as
/// off or not enabled. Values are the same observed readings as the change list; nothing is inferred.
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
                    if Self.hasDormantReach(exposure) { legend }
                }
                ForEach(exposure.sections) { section in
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
        HStack(spacing: 16) {
            ReachChip(label: "Active", symbol: "circle.fill", tone: .active)
            ReachChip(label: "Installed, not active", symbol: "circle.dashed", tone: .dormant)
        }
        .controlSize(.small)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Solid reach is active; dashed reach is installed while its source is not on or not enabled.")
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
            case .moreSettings:
                ForEach(section.rows, id: \.label) { row in
                    ExposureRow(label: row.label, value: row.value, changed: changed.contains(row.label))
                }
            case .providers: providers(exposure, changed: changed)
            }
            Text(section.note).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func apple(_ exposure: ExposureState, changed: Set<String>) -> some View {
        ReachConnection(.appleIntelligence(exposure, warning: model.warning), changed: changed.contains("Apple Intelligence"))
        ExposureRow(label: "Siri AI (Beta)", value: ExposureReader.betaLabel(exposure.siriAIBeta, installed: exposure.siriAIAppInstalled),
                    changed: changed.contains("Siri AI (Beta)"))
        let profile = "Restricted by a configuration profile"
        if let blocked = exposure.blockedByProfile, !blocked.isEmpty {
            // A profile is the source of a block, so it is drawn as one: joined to what it blocks.
            ReachConnection(source: .init(name: "Configuration profile", symbol: "lock.shield", state: "Blocks these features",
                                          tone: .blocked, changed: changed.contains(profile)),
                            reachLabel: "Blocked", reach: blocked.map { .init(label: $0, symbol: "nosign", tone: .blocked) },
                            reachChanged: false)
        } else {
            ExposureRow(label: profile, value: exposure.blockedByProfile == nil ? "Unknown" : "None", changed: changed.contains(profile))
        }
    }

    @ViewBuilder
    private func siri(_ exposure: ExposureState, changed: Set<String>) -> some View {
        ReachConnection(.siri(exposure), changed: changed.contains("Siri"), reachChanged: changed.contains("Siri actions installed for"),
                        empty: "No catalogued system extensions")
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
                ReachConnection(source, changed: changed.contains("\(source.name) extension"),
                                reachChanged: changed.contains("\(source.name) can be used in"),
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

/// How a node or reach item is drawn. Words carry the state; tone only reinforces it.
enum ReachTone: Equatable {
    case active, dormant, unknown, warning, blocked, neutral

    var color: Color {
        switch self {
        case .active: .accentColor
        case .warning: .orange
        default: .secondary
        }
    }
    var dashed: Bool { self == .dormant || self == .unknown }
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
    /// What one reach chip counts as, for places that show a count instead of the chips.
    var reachUnit: (one: String, many: String) = ("feature", "features")
    var id: String { name }

    func reachCount(_ count: Int) -> String { "\(count) \(count == 1 ? reachUnit.one : reachUnit.many)" }

    static func appleIntelligence(_ exposure: ExposureState, warning: Bool) -> ReachSource {
        .init(name: "Apple Intelligence", symbol: "sparkles", state: ExposureMapView.state(exposure.appleIntelligence, warning: warning),
              tone: warning ? .warning : ExposureMapView.tone(exposure.appleIntelligence), reachLabel: nil, reach: [])
    }

    static func siri(_ exposure: ExposureState) -> ReachSource {
        let tone = ExposureMapView.tone(exposure.siri)
        return .init(name: "Siri", symbol: "waveform", state: ExposureMapView.onOff(exposure.siri), tone: tone,
                     reachLabel: "Siri actions installed for",
                     reach: exposure.siriDataReach.map { .init(label: $0, symbol: ExposureMapView.symbol(forReach: $0), tone: tone == .active ? .active : .dormant,
                                                               detail: "A Siri action extension for \($0) is installed. Installed does not mean Siri has used it.") },
                     reachNote: "Installed does not mean Siri has used it.", reachUnit: ("area", "areas"))
    }

    static func providers(_ exposure: ExposureState) -> [ReachSource] {
        (exposure.providers ?? []).map { provider in
            let tone: ReachTone = provider.enabled == true ? .active : provider.enabled == false ? .dormant : .unknown
            return .init(name: provider.name, symbol: "bubble.left.and.bubble.right",
                         state: provider.enabled.map { $0 ? "Enabled" : "Installed, not enabled" } ?? "Installed; enabled state Unknown",
                         tone: tone, reachLabel: "\(provider.name) can be used in",
                         reach: (provider.features ?? []).map { .init(label: ExposureReader.featureLabel($0), symbol: ExposureMapView.symbol(forFeature: $0), tone: tone == .active ? .active : .dormant,
                                                              detail: "\(provider.name) lists \(ExposureReader.featureLabel($0)) as a feature it can be used in.") })
        }
    }

    static func all(_ exposure: ExposureState, warning: Bool) -> [ReachSource] {
        [appleIntelligence(exposure, warning: warning), siri(exposure)] + providers(exposure)
    }
}

extension ReachConnection {
    init(_ source: ReachSource, changed: Bool = false, reachChanged: Bool = false, empty: String? = nil) {
        self.init(source: .init(name: source.name, symbol: source.symbol, state: source.state, tone: source.tone, changed: changed),
                  reachLabel: source.reachLabel, reach: source.reach, reachChanged: reachChanged, empty: empty, reachNote: source.reachNote)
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
                                      style: StrokeStyle(lineWidth: 1.2, dash: source.tone.dashed ? [3, 3] : []))
                Image(systemName: source.tone == .warning ? "exclamationmark.triangle.fill" : source.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(source.tone.color)
            }
            .frame(width: Self.node, height: Self.node)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(source.name).font(.body.weight(.semibold))
                    if source.changed { ChangedTag() }
                }
                Text(source.state).font(.callout)
                    .foregroundStyle(source.tone == .active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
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
                        style: StrokeStyle(lineWidth: 1.5, dash: active ? [] : [3, 3]))
                .frame(width: 26, height: 2)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                .foregroundStyle(active ? Color.accentColor : Color.secondary.opacity(0.6))
        }
        .accessibilityHidden(true)
    }

    var spoken: String {
        var text = "\(source.name): \(source.state)\(source.changed ? ", changed since your last review" : "")"
        if let reachLabel {
            text += ". \(reachLabel): " + (reach.isEmpty ? (empty ?? "none") : reach.map(\.label).joined(separator: ", "))
            if !reach.isEmpty, source.tone != .active, source.tone != .blocked { text += ", not active" }
            if reachChanged { text += ", changed since your last review" }
            if !reach.isEmpty, let reachNote { text += ". \(reachNote)" }
        }
        return text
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
                .foregroundStyle(tone == .active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        }
        .font(controlSize == .small ? .caption : .callout)
        .padding(.horizontal, controlSize == .small ? 8 : 10)
        .padding(.vertical, controlSize == .small ? 3 : 5)
        .background(Capsule().fill(tone == .active ? Color.accentColor.opacity(0.12) : .clear))
        .overlay(Capsule().strokeBorder(tone == .active ? .clear : Color.secondary.opacity(0.45),
                                        style: StrokeStyle(lineWidth: 1, dash: tone.dashed ? [3, 2.5] : [])))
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
        .accessibilityLabel(value == ExposureSummary.needsChecking ? "\(label): needs checking; AI Switch can't read this setting"
                            : "\(label): observed \(value)\(changed ? ", changed since your last review" : "")")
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
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                reviewButton(prominent: false)
            } else if let baseline = model.exposureBaseline {
                let changes = model.exposureChanges
                if changes.isEmpty {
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
        .accessibilityElement(children: .contain)
    }

    private var status: String {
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

    private func strip(_ shown: Int) -> some View {
        let active = source.tone == .active
        return HStack(spacing: 5) {
            Path { path in path.move(to: CGPoint(x: 0, y: 1)); path.addLine(to: CGPoint(x: 10, y: 1)) }
                .stroke(active ? Color.accentColor : Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: active ? [] : [2, 2]))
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
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(source.tone == .active || source.tone == .warning ? source.tone.color.opacity(0.16) : .clear)
                Circle().strokeBorder(source.tone.color.opacity(source.tone == .active ? 0 : 0.6),
                                      style: StrokeStyle(lineWidth: 1, dash: source.tone.dashed ? [2.5, 2.5] : []))
                Image(systemName: source.tone == .warning ? "exclamationmark.triangle.fill" : source.symbol)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(source.tone.color)
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(source.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.tail)
                Text(source.state).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 6)
            if !source.reach.isEmpty {
                // A long name keeps its room; the strip shows fewer icons and counts the rest.
                ViewThatFits(in: .horizontal) {
                    strip(7)
                    strip(4)
                    strip(0)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(source.name): \(source.state)" + (source.reach.isEmpty ? "" : ". \(source.reachLabel ?? "Reaches"): \(source.reach.map(\.label).joined(separator: ", "))\(source.tone == .active ? "" : ", not active")" + (source.reachNote.map { ". \($0)" } ?? "")))
        .help(source.reach.isEmpty ? "" : "\(source.reachLabel ?? ""): \(source.reach.map(\.label).joined(separator: ", "))")
    }
}
