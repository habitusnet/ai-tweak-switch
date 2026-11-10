import AISwitchCore
import SwiftUI

extension Feature {
    var symbol: String { self == .intelligence ? "sparkles" : "waveform" }
    var tint: Color { self == .intelligence ? .teal : .indigo }
}

/// One observation drawn from the current sample, with a symbol for scanning.
struct MemoryInsight: Equatable, Identifiable {
    let symbol: String
    let text: String
    var id: String { text }
}

func memoryText(_ bytes: UInt64) -> String { Int64(bytes).formatted(.byteCount(style: .memory)) }
private func share(_ part: UInt64, of whole: UInt64) -> String {
    (Double(part) / Double(max(whole, 1))).formatted(.percent.precision(.fractionLength(0...1)))
}

/// The same availability-aware wording is used in legends, compact summaries, and spoken readings.
struct HelperMemorySummary {
    let measuredBytes: UInt64
    let count: Int
    let unmeasured: Int

    init(_ groups: [HelperGroup]) {
        measuredBytes = groups.map(\.bytes).reduce(0, +)
        count = groups.map(\.count).reduce(0, +)
        unmeasured = groups.map(\.unmeasured).reduce(0, +)
    }

    var bytes: UInt64? { count > 0 && unmeasured == count ? nil : measuredBytes }
    var reading: String {
        if count == 0 { return "No catalogued helpers" }
        if bytes == nil { return "Unavailable · \(unmeasured) unmeasured" }
        return memoryText(measuredBytes) + (unmeasured > 0 ? " measured · \(unmeasured) unmeasured" : "")
    }
    var caption: String { count == 0 ? "No catalogued AI helpers" : "AI helpers: \(reading)" }
    var chartCaption: String {
        if count == 0 { return "No catalogued AI helpers" }
        if bytes == nil { return "AI helper memory unavailable" }
        return "AI helpers, \(unmeasured > 0 ? "measured portion" : "enlarged") · \(memoryText(measuredBytes))"
    }
}

/// Advanced Overview's memory picture: the AI helpers' share of this Mac, zoomed into the helpers that
/// make it up, so a total shows what it is made of. Every value is a sampled footprint; none is a
/// saving or a cost estimate.
struct MemoryMapView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Memory").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if let snapshot = model.snapshot {
                    Text("Sampled \(snapshot.date.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary)
                    if let helpers = AppModel.helperSampleCaption(snapshot) {
                        Text(helpers).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                if let pressure = model.snapshot?.pressure {
                    Label("Pressure: \(pressure.rawValue)", systemImage: Self.gauge(pressure))
                        .foregroundStyle(pressure == .warning || pressure == .critical ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
            if let snapshot = model.snapshot, snapshot.systemFootprints {
                let groups = MemoryComposition.groups(snapshot.processes)
                let list = Self.insights(snapshot: snapshot, groups: groups)
                // The share leads as a sentence; the bars then show it, and the rest of the insights follow.
                if let lead = list.first { Text(lead.text).font(.title3).fixedSize(horizontal: false, vertical: true) }
                VStack(alignment: .leading, spacing: 10) {
                    MacMemoryBars(snapshot: snapshot, groups: groups)
                    legend(snapshot, groups: groups)
                }
                insights(Array(list.dropFirst()))
                helpers(groups)
            } else {
                ProgressView("Measuring helper memory…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func legend(_ snapshot: SystemSnapshot, groups: [HelperGroup]) -> some View {
        let parts = Self.parts(snapshot, groups: groups)
        return FlowLayout(spacing: 18) {
            ForEach(parts, id: \.label) { part in
                HStack(spacing: 6) {
                    Circle().fill(part.color).frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(Color.secondary.opacity(part.outlined ? 0.6 : 0), lineWidth: 1))
                    Text(part.label).foregroundStyle(.secondary)
                    Text(part.reading).monospacedDigit()
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @State private var showAll = false

    private func helpers(_ groups: [HelperGroup]) -> some View {
        let shown = showAll ? groups : Array(groups.prefix(6))
        return VStack(alignment: .leading, spacing: 8) {
            Text("By helper").font(.headline).accessibilityAddTraits(.isHeader)
            helperRows(shown, largest: groups.map(\.bytes).max() ?? 1)
            if groups.count > 6 {
                Button(showAll ? "Show Fewer" : "Show All \(groups.count) Helpers") { showAll.toggle() }
                    .buttonStyle(.link).font(.callout)
            }
        }
    }

    private func helperRows(_ groups: [HelperGroup], largest: UInt64) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(groups) { group in
                HStack(spacing: 10) {
                    Image(systemName: group.feature.symbol).foregroundStyle(group.feature.tint).frame(width: 18)
                        .accessibilityHidden(true)
                    HStack(spacing: 4) {
                        Text(group.name).lineLimit(1).truncationMode(.middle)
                        if group.count > 1 { Text("×\(group.count)").foregroundStyle(.secondary).monospacedDigit() }
                    }
                    if group.reclaimable {
                        Label("Reclaimable", systemImage: "power").font(.caption).foregroundStyle(.secondary)
                            .help("AI Switch can ask this helper to quit. macOS may start it again.")
                    }
                    Spacer(minLength: 12)
                    Capsule().fill(group.feature.tint.opacity(0.75))
                        .frame(width: max(3, 140 * CGFloat(group.bytes) / CGFloat(max(largest, 1))), height: 6)
                        .frame(width: 140, alignment: .leading)
                        .accessibilityHidden(true)
                    Text(HelperMemorySummary([group]).reading)
                        .monospacedDigit().frame(width: 84, alignment: .trailing)
                }
                .font(.callout)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(group.name)\(group.count > 1 ? ", \(group.count) copies" : ""), \(group.feature.rawValue): \(group.unmeasured == group.count ? model.footprintGroupText(group) : memoryText(group.bytes))\(group.unmeasured > 0 && group.unmeasured < group.count ? ", \(group.unmeasured) not measured" : "")\(group.reclaimable ? ", reclaimable" : "")")
            }
        }
    }

    private func insights(_ list: [MemoryInsight]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(list) { insight in
                Label {
                    Text(insight.text).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: insight.symbol).foregroundStyle(.secondary)
                }
            }
        }
    }

    struct Part: Equatable {
        let label: String
        let bytes: UInt64?
        let color: Color
        var outlined = false
        var detail: String? = nil
        var reading: String { detail ?? bytes.map(memoryText) ?? "Unavailable" }
    }

    /// The Mac's memory split into what AI Switch can attribute. "Other apps and macOS" is the in-use
    /// remainder; without an in-use reading it is not drawn.
    static func parts(_ snapshot: SystemSnapshot, groups: [HelperGroup]) -> [Part] {
        let intelligence = HelperMemorySummary(groups.filter { $0.feature == .intelligence })
        let siri = HelperMemorySummary(groups.filter { $0.feature == .siri })
        let app = snapshot.appFootprint
        var parts = [Part(label: "Apple Intelligence helpers", bytes: intelligence.bytes, color: Feature.intelligence.tint, detail: intelligence.reading),
                     Part(label: "Siri helpers", bytes: siri.bytes, color: Feature.siri.tint, detail: siri.reading),
                     Part(label: "AI Switch", bytes: app, color: .gray)]
        if let used = snapshot.memoryInUse, used <= snapshot.physicalMemory {
            let attributed = intelligence.measuredBytes + siri.measuredBytes + (app ?? 0)
            let incomplete = app == nil || intelligence.unmeasured + siri.unmeasured > 0
            parts.append(Part(label: incomplete ? "Other or unmeasured" : "Other apps and macOS", bytes: used > attributed ? used - attributed : 0, color: .secondary.opacity(0.35)))
            parts.append(Part(label: "Not in use", bytes: snapshot.physicalMemory - used, color: .clear, outlined: true))
        }
        return parts
    }

    static func gauge(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: "gauge.with.dots.needle.33percent"
        case .warning: "gauge.with.dots.needle.67percent"
        case .critical: "gauge.with.dots.needle.100percent"
        case .unknown: "gauge.with.dots.needle.bottom.0percent"
        }
    }

    /// Plain observations from one sample. Wording states what was measured, never a saving or a cause.
    static func insights(snapshot: SystemSnapshot, groups: [HelperGroup]) -> [MemoryInsight] {
        var list: [MemoryInsight] = []
        let ai = groups.map(\.bytes).reduce(0, +)
        let helpers = groups.map(\.count).reduce(0, +)
        let summary = HelperMemorySummary(groups)
        if summary.unmeasured > 0 || helpers == 0 {
            list.append(.init(symbol: "info.circle", text: summary.caption + "."))
        } else if ai > 0 {
            var text = "\(helpers) AI helper\(helpers == 1 ? "" : "s") hold \(memoryText(ai)), \(share(ai, of: snapshot.physicalMemory)) of this Mac's \(memoryText(snapshot.physicalMemory))"
            if let used = snapshot.memoryInUse, used > 0 { text += " and \(share(ai, of: used)) of the memory in use" }
            list.append(.init(symbol: "chart.pie", text: text + "."))
        }
        if let top = groups.first, top.bytes > 0, ai > 0 {
            list.append(.init(symbol: "chart.bar", text: "\(top.name) has the largest measured footprint, at \(memoryText(top.bytes)) (\(share(top.bytes, of: ai)) of the measured AI total)."))
        }
        if let repeated = groups.filter({ $0.count > 1 }).max(by: { $0.bytes < $1.bytes }), repeated.bytes > 0 {
            list.append(.init(symbol: "square.stack.3d.up", text: "\(repeated.count) copies of \(repeated.name) are running, \(HelperMemorySummary([repeated]).reading) together."))
        }
        let reclaimable = groups.filter(\.reclaimable).map(\.bytes).reduce(0, +)
        if reclaimable > 0 {
            list.append(.init(symbol: "power", text: "Helpers AI Switch can ask to quit hold \(memoryText(reclaimable)) measured. macOS may start them again, so this is not a lasting saving."))
        }
        let unmeasured = groups.map(\.unmeasured).reduce(0, +)
        if unmeasured > 0 {
            list.append(.init(symbol: "questionmark.circle", text: "\(unmeasured) helper\(unmeasured == 1 ? "" : "s") could not be measured; the totals leave \(unmeasured == 1 ? "it" : "them") out."))
        }
        switch snapshot.pressure {
        case .normal: list.append(.init(symbol: gauge(.normal), text: "macOS reports normal memory pressure: it is not short of memory right now."))
        case .warning: list.append(.init(symbol: gauge(.warning), text: "macOS reports elevated memory pressure: memory is getting short."))
        case .critical: list.append(.init(symbol: gauge(.critical), text: "macOS reports critical memory pressure: memory is short."))
        case .unknown: break
        }
        return list
    }
}

/// This Mac's memory as one bar, and the AI slice of it zoomed out into the helpers that make it up.
private struct MacMemoryBars: View {
    let snapshot: SystemSnapshot
    let groups: [HelperGroup]
    private let caption: CGFloat = 18, top: CGFloat = 16, gap: CGFloat = 34, bottom: CGFloat = 24

    var body: some View {
        let parts = MemoryMapView.parts(snapshot, groups: groups)
        let total = CGFloat(max(snapshot.physicalMemory, parts.compactMap(\.bytes).reduce(0, +), 1))
        let summary = HelperMemorySummary(groups)
        let aiBytes = CGFloat(groups.map(\.bytes).reduce(0, +))
        Canvas { context, size in
            let width = size.width
            let label = { (text: String) in Text(text).font(.caption).foregroundStyle(.secondary) }
            context.draw(label("This Mac · \(memoryText(snapshot.physicalMemory))"), at: CGPoint(x: 0, y: 0), anchor: .topLeading)
            context.translateBy(x: 0, y: caption)
            // Mac bar: each part in order, the AI helpers first so the zoom starts at the left edge.
            var x: CGFloat = 0
            let barRect = CGRect(x: 0, y: 0, width: width, height: top)
            context.fill(Path(roundedRect: barRect, cornerRadius: 4), with: .color(.secondary.opacity(0.08)))
            for part in parts {
                guard let bytes = part.bytes, bytes > 0 else { continue }
                let w = max(part.label.hasSuffix("helpers") ? 2 : 0, width * CGFloat(bytes) / total)
                let rect = CGRect(x: x, y: 0, width: min(w, width - x), height: top)
                if part.outlined {
                    context.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(.secondary.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                } else {
                    context.fill(Path(rect), with: .color(part.color))
                }
                x += w
            }
            let aiWidth = width * aiBytes / total
            // The zoom: a soft wedge from the AI slice to the full-width helper bar below.
            var wedge = Path()
            wedge.move(to: CGPoint(x: 0, y: top)); wedge.addLine(to: CGPoint(x: aiWidth, y: top))
            wedge.addLine(to: CGPoint(x: width, y: top + gap)); wedge.addLine(to: CGPoint(x: 0, y: top + gap)); wedge.closeSubpath()
            if aiBytes > 0 { context.fill(wedge, with: .color(Feature.intelligence.tint.opacity(0.10))) }
            context.draw(label(summary.chartCaption), at: CGPoint(x: 0, y: top + gap - 4), anchor: .bottomLeading)
            // Helper bar: every group in proportion to the AI total, separated by hairlines.
            x = 0
            let y = top + gap
            for (index, group) in groups.enumerated() where group.bytes > 0 {
                let w = width * CGFloat(group.bytes) / max(aiBytes, 1)
                let rect = CGRect(x: x, y: y, width: w, height: bottom)
                // Teal alternates shades under dark labels; indigo stays opaque under white labels (both ≥ 5:1 measured).
                let opacity = group.feature == .intelligence ? (index % 2 == 0 ? 1 : 0.75) : 1
                context.fill(Path(rect), with: .color(group.feature.tint.opacity(opacity)))
                if x > 0 { context.fill(Path(CGRect(x: x, y: y, width: 1, height: bottom)), with: .color(.white.opacity(0.7))) }
                // Name a segment when its name fits inside it.
                let name = context.resolve(Text(group.count > 1 ? "\(group.name) ×\(group.count)" : group.name).font(.caption2.weight(.medium))
                    .foregroundStyle(group.feature == .intelligence ? Color.black.opacity(0.85) : .white))
                if name.measure(in: CGSize(width: .infinity, height: bottom)).width + 12 < w {
                    context.draw(name, at: CGPoint(x: x + 6, y: y + bottom / 2), anchor: .leading)
                }
                x += w
            }
        }
        .frame(height: caption + top + gap + bottom)
        .accessibilityElement()
        .accessibilityLabel("Memory bar. \(summary.caption). This Mac has \(memoryText(snapshot.physicalMemory)); the lower bar splits measured memory into helpers, listed below.")
    }
}

/// The menu panel's memory line: this Mac's memory with the AI helpers' share, and the pressure.
struct MiniMemoryBar: View {
    let snapshot: SystemSnapshot

    var body: some View {
        let groups = MemoryComposition.groups(snapshot.processes)
        let parts = MemoryMapView.parts(snapshot, groups: groups)
        let summary = HelperMemorySummary(groups)
        let total = CGFloat(max(snapshot.physicalMemory, 1))
        VStack(alignment: .leading, spacing: 5) {
            Canvas { context, size in
                var x: CGFloat = 0
                context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3), with: .color(.secondary.opacity(0.08)))
                for part in parts where !part.outlined {
                    guard let bytes = part.bytes, bytes > 0 else { continue }
                    let w = max(part.label.hasSuffix("helpers") ? 2 : 0, size.width * CGFloat(bytes) / total)
                    context.fill(Path(CGRect(x: x, y: 0, width: min(w, size.width - x), height: size.height)), with: .color(part.color))
                    x += w
                }
            }
            .frame(height: 6)
            Text(summary.caption).font(.caption)
                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text("This Mac: \(memoryText(snapshot.physicalMemory))").monospacedDigit()
                Spacer(minLength: 6)
                Label {
                    Text(snapshot.pressure.rawValue)
                } icon: {
                    Image(systemName: MemoryMapView.gauge(snapshot.pressure))
                        .foregroundStyle(snapshot.pressure == .warning || snapshot.pressure == .critical ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
            .font(.caption)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory. \(summary.caption). This Mac has \(memoryText(snapshot.physicalMemory)). Memory pressure \(snapshot.pressure.rawValue).")
    }
}
