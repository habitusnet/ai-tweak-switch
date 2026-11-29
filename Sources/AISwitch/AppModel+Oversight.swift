import AISwitchCore
import Foundation

extension AppModel {
    /// Oversight re-reads the existing snapshots on a watched change and runs the usual harness check for a change
    /// to a baseline source. It never reads anything the snapshots and the check don't already read.
    func connectOversight() {
        oversight.onReadingsDue = { [weak self] in
            self?.requestRoutingSnapshot()
            self?.requestAccountsSnapshot()
        }
        oversight.onIntegrityDue = { [weak self] in
            Task { await self?.checkHarnesses() }
        }
        oversight.follow($harness)
    }
}
