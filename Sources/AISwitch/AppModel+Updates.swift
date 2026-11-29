import AISwitchCore

extension AppModel {
    /// Why an update may not quit and replace AI Switch now; nil when nothing is in progress. `busy` covers
    /// every journaled operation (Siri change or restore, reclamation, model download, load and generation)
    /// and the other work that sets it (validation, unload, clear, login registration).
    var updateInstallBlocker: String? {
        UpdatePostponement.reason(busy: busy, quitting: availability.quitting,
                                  work: inferencePhase.isWorking ? inferencePhase.rawValue : nil)
    }
}
