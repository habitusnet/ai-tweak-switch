import AISwitchCore
import SwiftUI

/// Apple Intelligence features named in Apple's documented restriction keys (`ExposureReader.restrictionKeys`).
/// They show what the Apple Intelligence setting covers; their behavior on this Mac is not verified.
enum IntelligenceFeatures {
    static let list: [(label: String, symbol: String)] = [
        ("Writing Tools", "pencil.line"), ("Genmoji", "face.smiling"), ("Image Playground", "paintpalette"),
        ("Mail summaries", "envelope"), ("Mail smart replies", "arrowshape.turn.up.left"), ("Safari summaries", "safari"),
        ("Notes transcription", "mic"), ("Notes transcription summaries", "note.text"),
    ]

    static func source(_ enabled: Bool?, warning: Bool) -> ReachSource {
        let tone = ExposureMapView.tone(enabled)
        return .init(name: "Apple Intelligence", symbol: "sparkles", state: ExposureMapView.onOff(enabled),
                     tone: warning ? .warning : tone, reachLabel: "Apple Intelligence features",
                     reach: list.map { .init(label: $0.label, symbol: $0.symbol, tone: tone == .active ? .active : .dormant) })
    }
}

/// One kind of data AI Switch handles, joined to where it goes and for how long.
struct DataFlowRow: View {
    let symbol: String
    let item: String
    let destinationSymbol: String
    let destination: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20)
            Text(item).fontWeight(.medium).frame(width: 170, alignment: .leading)
            Image(systemName: "arrow.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                Label(destination, systemImage: destinationSymbol)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item): \(destination). \(detail)")
    }
}

/// A preference value drawn as a small state chip: solid when On, dashed when Off or Unknown.
struct StateChip: View {
    let value: Bool?
    var body: some View {
        let tone = ExposureMapView.tone(value)
        ReachChip(label: ExposureMapView.onOff(value), symbol: value == true ? "power.circle.fill" : value == false ? "power.circle" : "questionmark.circle", tone: tone)
    }
}

/// History's timeline marker: a symbol for the kind of change, on a rail joining the entries.
struct TimelineMarker: View {
    let capability: String
    let state: OperationRecord.State?
    var last = false

    static func symbol(_ capability: String) -> String {
        switch capability {
        case "siri.preference": "waveform"
        case "helpers.reclaim": "power"
        case "mlx.download": "arrow.down.circle"
        case "mlx.load": "cpu"
        case "mlx.generation": "text.bubble"
        default: "circle"
        }
    }

    var body: some View {
        let attention = state?.needsRecovery == true || state == .failed
        let tint: Color = state == .failed ? .red : attention ? .orange : .secondary
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(tint.opacity(attention ? 0.16 : 0.10))
                Image(systemName: Self.symbol(capability)).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            }
            .frame(width: 28, height: 28)
            Rectangle().fill(last ? .clear : Color.secondary.opacity(0.25)).frame(width: 1.5).frame(maxHeight: .infinity)
        }
        .frame(width: 28)
        .accessibilityHidden(true)
    }
}
