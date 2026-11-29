import AISwitchCore
import SwiftUI

/// Settings › Updates: the consent question, the automatic-check choice and Check for Updates.
struct UpdatePreferencesView: View {
    @ObservedObject var updater: SoftwareUpdater
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reason = updater.configuration.unavailableReason {
                Label(reason, systemImage: "info.circle").fixedSize(horizontal: false, vertical: true)
            } else {
                switch updater.consent {
                case .unanswered:
                    Text("Check for updates from aiswitch.toolman.ch?").font(.headline)
                    Text(Self.disclosure).font(.callout).foregroundStyle(.secondary)
                    AdaptiveActions {
                        Button("Allow Update Checks") { updater.setConsent(.allowed) }
                        Button("Don't Allow") { updater.setConsent(.declined) }
                    }
                case .allowed, .declined:
                    Toggle("Allow update checks", isOn: Binding(get: { updater.consent == .allowed },
                                                                set: { updater.setConsent($0 ? .allowed : .declined) }))
                    Toggle("Check automatically", isOn: Binding(get: { updater.automaticChecks }, set: updater.setAutomaticChecks))
                        .disabled(because: updater.consent == .allowed ? nil : UpdatePolicy.consentReason)
                    Text(Self.disclosure).font(.callout).foregroundStyle(.secondary)
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(because: updater.checkDisabledReason)
                }
            }
            PostponedUpdateNotice(updater: updater, model: model)
        }.fixedSize(horizontal: false, vertical: true)
    }

    static let disclosure = "A check downloads the list of releases from aiswitch.toolman.ch; the request carries AI Switch's version and no system profile. Nothing is downloaded or installed until you agree, and an update waits while a change, download or generation is in progress."
}

/// Shown when an agreed install was postponed because work was in progress.
struct PostponedUpdateNotice: View {
    @ObservedObject var updater: SoftwareUpdater
    @ObservedObject var model: AppModel

    var body: some View {
        if updater.hasPostponedInstall {
            VStack(alignment: .leading, spacing: 6) {
                Label("Update ready", systemImage: "arrow.down.circle").font(.headline)
                if let reason = model.updateInstallBlocker {
                    Text(reason).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Button("Install and Relaunch") { updater.installPostponedUpdate() }
                    .disabled(because: model.updateInstallBlocker)
            }.accessibilityElement(children: .contain)
        }
    }
}

/// The menu-bar panel's update line: Check for Updates…, or a postponed install.
struct MenuUpdateRow: View {
    @ObservedObject var updater: SoftwareUpdater
    @ObservedObject var model: AppModel

    var body: some View {
        if updater.hasPostponedInstall {
            PostponedUpdateNotice(updater: updater, model: model).font(.callout)
        } else {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(because: updater.checkDisabledReason)
        }
    }
}
