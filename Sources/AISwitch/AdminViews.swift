import AISwitchCore
import SwiftUI

/// Rows for approved system-owned helpers, each with its own Ask to Quit (needs admin)… action (one PID per action).
struct AdminQuitRows: View {
    @ObservedObject var model: AppModel
    @ObservedObject var admin: AdminActions
    @State private var pending: ProcInfo?

    init(model: AppModel) { self.model = model; admin = model.admin }

    var body: some View {
        let targets = model.adminQuitTargets
        VStack(alignment: .leading, spacing: 8) {
            Text("Helpers owned by macOS").font(.headline).accessibilityAddTraits(.isHeader)
            if admin.allowlist.isEmpty {
                Text("No macOS-owned helper is approved for administrator quit yet. Each one is added only after quitting it has been checked on a recorded Mac.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if targets.isEmpty {
                Text("No approved macOS-owned helper in the current sample.").foregroundStyle(.secondary)
            }
            ForEach(targets) { target in
                HStack {
                    Text(target.name).lineLimit(1).truncationMode(.middle)
                    Text("PID \(String(target.pid))").monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Text(model.footprint(target)).monospacedDigit()
                    Button("Ask to Quit (needs admin)…") { pending = target }
                        .disabled(because: model.adminQuitDisabledReason)
                }
                if let outcome = admin.quitResults[target.pid] {
                    Text(outcome.description).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .confirmationDialog("Ask macOS to quit \(pending?.name ?? "this helper")?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { target in
            Button("Ask for Password and Quit", role: .destructive) { model.askToQuitAsAdmin(target) }
        } message: { _ in
            Text("macOS will ask for an administrator password for this one request. AI Switch checks the process again, then sends it one SIGTERM and keeps no rights afterwards. This may interrupt AI requests and can't be undone; macOS may start the helper again, and memory may not be freed.")
        }
    }
}

/// Privacy › Device management: a user-started, one-shot read of configuration-profile names (in memory only).
struct ProfileNamesPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var admin: AdminActions

    init(model: AppModel) { self.model = model; admin = model.admin }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Show Profile Names…") { Task { await admin.readProfileNames(allowed: model.canRelease) } }
                    .disabled(because: admin.readingProfiles ? "Waiting for the administrator password."
                              : model.canRelease ? nil : "Wait for active work to finish.")
                if case .shown = admin.profileNames {
                    Button("Hide Profile Names") { admin.hideProfileNames() }
                }
                if admin.readingProfiles { ProgressView().controlSize(.small) }
            }
            Text("macOS asks for an administrator password once. AI Switch keeps each profile's name, organization, identifier and install date in memory until you hide them or quit, and never saves or exports them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let message = admin.profileNames.message {
                Text(message).font(.callout)
            }
            if case .shown(let profiles, let date) = admin.profileNames {
                if profiles.isEmpty {
                    Text("No configuration profiles installed.").foregroundStyle(.secondary)
                }
                ForEach(profiles) { profile in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(profile.displayName, systemImage: "lock.shield").font(.body)
                        Text([profile.organization, profile.identifier, profile.scope.rawValue,
                              profile.installDate.map { "Installed \($0.formatted(date: .abbreviated, time: .omitted))" }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if !profile.restricts.isEmpty {
                            Text("Restricts: \(profile.restricts.joined(separator: ", "))").font(.caption)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("Read \(date.formatted(date: .omitted, time: .shortened)). Field names in this output aren't documented by Apple, so a profile may be missing.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
