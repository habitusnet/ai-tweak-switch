import Foundation
import XCTest

extension XCTestCase {
    /// A defaults suite of the test's own. An absolute suite path keeps its file in the temporary directory,
    /// because cfprefsd writes a removed domain back to ~/Library/Preferences as an empty file after the test.
    func scratchDefaults() -> UserDefaults {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("AISwitchTests-\(UUID().uuidString)").path
        addTeardownBlock {
            UserDefaults.standard.removePersistentDomain(forName: path)
            try? FileManager.default.removeItem(atPath: path + ".plist")
        }
        return UserDefaults(suiteName: path)!
    }
}
