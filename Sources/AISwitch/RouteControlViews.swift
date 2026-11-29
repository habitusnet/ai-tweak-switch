import AISwitchCore
import SwiftUI

/// "Use Local Server…" / "Restore Original" under a tool's endpoint reading in Harnesses (routing control R3).
struct RouteControlView: View {
    @ObservedObject var model: AppModel
    let entry: HarnessEntry
    @State private var chosen: RouteTarget?

    var body: some View {
        if let setting = AppModel.editableRouteSetting(entry) {
            VStack(alignment: .leading, spacing: 6) {
                if let record = model.pendingRouteRecord(for: entry.id), let edit = record.routeEdit {
                    Text("Changed by AI Switch: " + RouteControlPresentation.change(edit))
                        .font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Restore Original") { model.restoreRoute(record) }
                            .disabled(because: model.mutationDisabledReason)
                            .help("Writes the original back only while the setting still reads what AI Switch wrote.")
                        Button("Review in History") { model.show(.history) }
                    }
                } else {
                    Menu("Use Local Server…") {
                        ForEach(model.routeTargets(for: entry)) { target in
                            Button(RouteControlPresentation.targetTitle(target)) { chosen = target }
                        }
                    }
                    .fixedSize()
                    .disabled(because: model.routeControlDisabledReason(for: entry))
                }
                Text(RouteControlPresentation.caption).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .confirmationDialog("Point \(entry.label) at \(chosen?.serverName ?? "a local server")?",
                                isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                                titleVisibility: .visible, presenting: chosen) { target in
                Button("Change Setting") { model.useLocalServer(target, for: entry); chosen = nil }
                Button("Cancel", role: .cancel) { chosen = nil }
            } message: { target in
                Text(RouteControlPresentation.confirmation(target, setting: setting, harness: entry.label))
            }
        }
    }
}

/// The change and its recovery actions in a History row for a route edit.
struct RouteEditHistoryView: View {
    @ObservedObject var model: AppModel
    let record: OperationRecord

    var body: some View {
        if let edit = record.routeEdit {
            VStack(alignment: .leading, spacing: 8) {
                Text(RouteControlPresentation.change(edit)).font(.callout.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if record.state.needsRecovery {
                    AdaptiveActions {
                        Button("Check and Restore Original") { model.restoreRoute(record) }.buttonStyle(.borderedProminent)
                            .disabled(because: model.mutationDisabledReason)
                        Button("Keep Current; Dismiss Recovery") { model.keepCurrentRoute(record) }
                            .disabled(because: model.mutationDisabledReason)
                    }
                }
            }
        }
    }
}
