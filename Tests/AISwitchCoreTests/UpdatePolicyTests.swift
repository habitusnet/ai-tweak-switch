@testable import AISwitchCore
import Foundation
import XCTest

final class UpdatePolicyTests: XCTestCase {
    private let validKey = Data(repeating: 7, count: 32).base64EncodedString()
    private var feed: URL { UpdateConfiguration.publishedFeedURL }

    func testPublishedFeedIsTheDecidedHTTPSAddress() {
        XCTAssertEqual(UpdateConfiguration.publishedFeedURL.absoluteString, "https://aiswitch.toolman.ch/appcast.xml")
    }

    func testConfigurationReadsInfoDictionaryKeys() {
        let configuration = UpdateConfiguration(infoDictionary: ["SUFeedURL": feed.absoluteString, "SUPublicEDKey": validKey])
        XCTAssertEqual(configuration.feedURL, feed)
        XCTAssertEqual(configuration.publicKey, validKey)
        XCTAssertNil(configuration.unavailableReason)
        XCTAssertTrue(configuration.isAvailable)
    }

    func testMissingOrMalformedKeyMakesUpdatesUnavailable() {
        for key in [nil, "", "not base64!", Data(repeating: 1, count: 31).base64EncodedString(), Data(repeating: 1, count: 64).base64EncodedString()] {
            let configuration = UpdateConfiguration(feedURL: feed, publicKey: key)
            XCTAssertFalse(configuration.isAvailable, "key \(key ?? "nil")")
            XCTAssertEqual(configuration.unavailableReason, UpdateConfiguration.noKeyReason)
        }
        XCTAssertTrue(UpdateConfiguration.noKeyReason.contains("unavailable in this build"))
        XCTAssertFalse(UpdateConfiguration(infoDictionary: nil).isAvailable)
    }

    func testOnlyThePublishedFeedCounts() {
        for url in ["http://aiswitch.toolman.ch/appcast.xml", "https://example.invalid/appcast.xml", ""] {
            let configuration = UpdateConfiguration(infoDictionary: ["SUFeedURL": url, "SUPublicEDKey": validKey])
            XCTAssertFalse(configuration.isAvailable, url)
            XCTAssertEqual(configuration.unavailableReason, UpdateConfiguration.wrongFeedReason)
        }
    }

    func testNoCheckUntilThePersonAllows() {
        let available = UpdateConfiguration(feedURL: feed, publicKey: validKey)
        for consent in [UpdateConsent.unanswered, .declined] {
            let policy = UpdatePolicy(consent: consent, automaticChecks: true, configuration: available)
            XCTAssertFalse(policy.mayCheck, "\(consent)")
            XCTAssertFalse(policy.checksAutomatically, "\(consent)")
            XCTAssertFalse(policy.shouldStartUpdater, "\(consent)")
            XCTAssertNotNil(policy.checkDisabledReason)
        }
        let allowed = UpdatePolicy(consent: .allowed, automaticChecks: false, configuration: available)
        XCTAssertTrue(allowed.mayCheck)
        XCTAssertTrue(allowed.shouldStartUpdater)
        XCTAssertFalse(allowed.checksAutomatically, "Automatic checks are a separate choice, off by default")
        XCTAssertTrue(UpdatePolicy(consent: .allowed, automaticChecks: true, configuration: available).checksAutomatically)
    }

    func testUnavailableBuildNeverChecksEvenWhenAllowed() {
        let policy = UpdatePolicy(consent: .allowed, automaticChecks: true, configuration: UpdateConfiguration(feedURL: feed, publicKey: nil))
        XCTAssertFalse(policy.mayCheck)
        XCTAssertFalse(policy.checksAutomatically)
        XCTAssertFalse(policy.shouldStartUpdater)
        XCTAssertEqual(policy.checkDisabledReason, UpdateConfiguration.noKeyReason)
    }

    func testPostponementNamesTheWork() {
        XCTAssertNil(UpdatePostponement.reason(busy: false, quitting: false, work: nil))
        let generating = UpdatePostponement.reason(busy: true, quitting: false, work: "Generating")
        XCTAssertNotNil(generating)
        XCTAssertTrue(generating?.contains("generating") == true, generating ?? "")
        XCTAssertNotNil(UpdatePostponement.reason(busy: true, quitting: false, work: nil))
        XCTAssertNotNil(UpdatePostponement.reason(busy: false, quitting: true, work: nil))
    }

    func testInstallGateKeepsTheHandlerWhileBusyAndReleasesItOnlyWhenIdle() {
        var gate = UpdateInstallGate()
        var installs = 0
        XCTAssertFalse(gate.postpone(blocker: nil) { installs += 1 }, "Idle: Sparkle relaunches at once")
        XCTAssertFalse(gate.hasPendingInstall)
        XCTAssertTrue(gate.postpone(blocker: "Busy") { installs += 1 })
        XCTAssertTrue(gate.hasPendingInstall)
        XCTAssertEqual(gate.reason, "Busy")
        XCTAssertNil(gate.takeHandler(blocker: "Still busy"), "Never resumes while work runs")
        XCTAssertTrue(gate.hasPendingInstall)
        gate.takeHandler(blocker: nil)?()
        XCTAssertEqual(installs, 1)
        XCTAssertFalse(gate.hasPendingInstall)
        XCTAssertNil(gate.takeHandler(blocker: nil), "The handler runs once")
    }

    func testPreferencesPersistAndDefaultToUnanswered() throws {
        let suite = "UpdatePolicyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UpdatePreferences(defaults: defaults)
        XCTAssertEqual(store.consent, .unanswered)
        XCTAssertFalse(store.automaticChecks)
        store.consent = .allowed
        store.automaticChecks = true
        let reread = UpdatePreferences(defaults: defaults)
        XCTAssertEqual(reread.consent, .allowed)
        XCTAssertTrue(reread.automaticChecks)
        defaults.set("bogus", forKey: UpdatePreferences.consentKey)
        XCTAssertEqual(UpdatePreferences(defaults: defaults).consent, .unanswered, "An unknown stored value asks again")
    }

    func testDecliningTurnsAutomaticChecksOff() throws {
        let suite = "UpdatePolicyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UpdatePreferences(defaults: defaults)
        store.consent = .allowed; store.automaticChecks = true
        store.consent = .declined
        XCTAssertFalse(store.automaticChecks)
    }

    /// R15 (eng review 2026-11-29): while quitting, the alert says when the update comes back.
    func testPostponedInstallTextWhileQuitting() throws {
        let quitting = try XCTUnwrap(UpdatePostponement.reason(busy: true, quitting: true, work: nil))
        XCTAssertEqual(UpdatePostponement.alertText(reason: quitting),
                       "AI Switch is stopping work before quitting. The update isn't installed now; it will be offered again at the next update check after AI Switch reopens.")
        let busy = try XCTUnwrap(UpdatePostponement.reason(busy: true, quitting: false, work: nil))
        XCTAssertTrue(UpdatePostponement.alertText(reason: busy).hasSuffix(" Install it from Settings or the menu bar once the work finishes."))
    }

}
