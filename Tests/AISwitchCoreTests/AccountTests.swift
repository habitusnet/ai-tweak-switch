import Darwin
import XCTest
@testable import AISwitchCore

final class AccountTests: XCTestCase {
    // MARK: Fixtures

    private static let email = "person@example.com"
    private static let fullName = "Avery Example"
    private static let displayName = "avery"
    private static let profileUUID = "3f2c8a10-1111-4abc-9def-0123456789ab"
    private static let otherUUID = "9a7b6c5d-2222-4abc-9def-ba9876543210"
    private static let token = "sk-ant-oat01-AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"
    private static let codenameValue = "codename-value-should-never-appear"
    private static let fetchedMs: Int64 = 1_795_255_200_000      // 2026-11-21T10:00:00Z
    private static let fetchedDate = Date(timeIntervalSince1970: 1_795_255_200)
    private static let fiveHourReset = "2026-11-21T15:30:00.123456+00:00"
    private static let sevenDayReset = "2026-11-25T09:00:00.000Z"

    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories { try? FileManager.default.removeItem(at: directory) }
        directories = []
        super.tearDown()
    }

    private func makeHome() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AccountTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        directories.append(url)
        return url
    }

    /// A `~/.claude.json` shaped like the 21 Nov 2026 observation, with personal data and codename keys present.
    private func fixture() -> [String: Any] {
        [
            "oauthAccount": [
                "accountUuid": Self.profileUUID,
                "organizationUuid": Self.otherUUID,
                "emailAddress": Self.email,
                "displayName": Self.displayName,
                "fullName": Self.fullName,
                "organizationName": "Example Org",
                "billingType": "stripe_subscription",
                "seatTier": "max_20x",
                "organizationType": "claude_max",
                "userRateLimitTier": "default_claude_max_20x",
                "organizationRateLimitTier": "default_claude_max_20x",
                "subscriptionCreatedAt": "2025-03-04T12:34:56.789012Z",
                "hasExtraUsageEnabled": false,
                "profileFetchedAt": Self.fetchedMs,
            ] as [String: Any],
            "cachedUsageUtilization": [
                "fetchedAtMs": Self.fetchedMs,
                "accountUuid": Self.profileUUID,
                "utilization": [
                    "five_hour": ["utilization": 42, "resets_at": Self.fiveHourReset],
                    "seven_day": ["utilization": 18, "resets_at": Self.sevenDayReset],
                    "tangelo": Self.codenameValue,
                ] as [String: Any],
                "iguana_necktie": Self.codenameValue,
                "amber_cistern": ["nested": Self.codenameValue],
            ] as [String: Any],
            "primaryApiKey": Self.token,
            "hasAvailableSubscription": true,
        ]
    }

    private func write(_ object: Any, to home: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        try data.write(to: home.appendingPathComponent(".claude.json"))
    }

    private func setting(_ object: inout [String: Any], _ keyPath: String, _ value: Any?) {
        let keys = keyPath.split(separator: ".").map(String.init)
        func apply(_ dict: inout [String: Any], _ keys: ArraySlice<String>) {
            guard let first = keys.first else { return }
            if keys.count == 1 { dict[first] = value; return }
            var child = dict[first] as? [String: Any] ?? [:]
            apply(&child, keys.dropFirst())
            dict[first] = child
        }
        apply(&object, keys[...])
    }

    private func bundled() throws -> HarnessCatalogue { try HarnessCatalogue.bundled() }

    private func claude(_ snapshot: AccountSnapshot, file: StaticString = #filePath, line: UInt = #line) -> AccountReading? {
        guard case .read(let reading) = snapshot.harnesses["claude-code"] else {
            XCTFail("Claude Code not read: \(String(describing: snapshot.harnesses["claude-code"]))", file: file, line: line)
            return nil
        }
        return reading
    }

    private func readFixture(_ mutate: (inout [String: Any]) -> Void = { _ in }, catalogue: HarnessCatalogue? = nil) throws -> AccountSnapshot {
        let home = makeHome()
        var object = fixture()
        mutate(&object)
        try write(object, to: home)
        return AccountSnapshot.read(catalogue: try catalogue ?? bundled(), home: home, now: Self.fetchedDate)
    }

    /// One harness whose plan field has a sourced display name.
    private func allowlistCatalogue() throws -> HarnessCatalogue {
        let json = #"""
        {"version":1,"oneOffRunnerRoots":[],"harnesses":[{"id":"claude-code","label":"Claude Code","executables":["claude"],
         "installPlaces":[],"officialSources":[],"teamID":null,"extensionSources":[],
         "accountState":{"path":"~/.claude.json",
          "profile":[{"keyPath":"oauthAccount.seatTier","type":"string","label":"Plan","displayNames":{"max_20x":"Max 20x"}},
                     {"keyPath":"oauthAccount.billingType","type":"string","label":"Billing","displayNames":{"apple":"Apple"}}],
          "profileFetchedAt":{"keyPath":"oauthAccount.profileFetchedAt","unit":"milliseconds"},
          "usageFetchedAt":{"keyPath":"cachedUsageUtilization.fetchedAtMs","unit":"milliseconds"},
          "usageWindows":[{"id":"five_hour","label":"5-hour window","utilizationPath":"cachedUsageUtilization.utilization.five_hour.utilization","resetsAtPath":"cachedUsageUtilization.utilization.five_hour.resets_at"}],
          "profileIdentityPath":"oauthAccount.accountUuid","usageIdentityPath":"cachedUsageUtilization.accountUuid"}}]}
        """#
        return try HarnessCatalogue.decode(Data(json.utf8))
    }

    private func assertNoSecrets(_ snapshot: AccountSnapshot, extra: [String] = [], file: StaticString = #filePath, line: UInt = #line) {
        var texts = [String(describing: snapshot), String(reflecting: snapshot)]
        texts += snapshot.harnesses.values.flatMap { [$0.exportState, $0.exportState(now: Self.fetchedDate)] }
        let secrets = [Self.email, Self.fullName, Self.displayName, Self.profileUUID, Self.otherUUID, Self.token, Self.codenameValue,
                       "tangelo", "iguana_necktie", "amber_cistern", "Example Org", "max_20x", "stripe_subscription", "claude_max",
                       "person@", "sk-ant"] + extra
        for text in texts {
            for secret in secrets {
                XCTAssertFalse(text.contains(secret), "snapshot text contains \(secret)", file: file, line: line)
            }
        }
    }

    private func date(_ text: String) -> Date { AccountValues.date(text)! }

    // MARK: Field extraction

    func testEveryListedFieldPresent() throws {
        let snapshot = try readFixture()
        let reading = try XCTUnwrap(claude(snapshot))
        guard case .fields(let fields) = reading.profile else { return XCTFail("profile not read") }
        XCTAssertEqual(fields.map(\.label), ["Plan", "Billing", "Account type", "Your rate-limit tier", "Organization rate-limit tier",
                                             "Subscribed since", "Extra usage"])
        // The bundled allowlist is empty: every string reads Unrecognized value (D9, owner gate 4).
        XCTAssertEqual(fields[0..<5].map(\.value), Array(repeating: .unrecognizedValue, count: 5))
        XCTAssertEqual(fields[5].value, .date(date("2025-03-04T12:34:56.789012Z")))
        XCTAssertEqual(fields[6].value, .flag(false))
        XCTAssertEqual(reading.profileFetchedAt, Self.fetchedDate)
        XCTAssertEqual(reading.usageFetchedAt, Self.fetchedDate)
        XCTAssertEqual(reading.identity, .matches)
        XCTAssertEqual(reading.usageWindows, [
            UsageWindowReading(id: "five_hour", label: "5-hour window", state: .value(utilization: 42, resetsAt: date(Self.fiveHourReset))),
            UsageWindowReading(id: "seven_day", label: "7-day window", state: .value(utilization: 18, resetsAt: date(Self.sevenDayReset))),
        ])
        XCTAssertEqual(snapshot.harnesses["claude-code"]?.exportState,
                       "read: profile ok; usage windows 2/2; identity matches")
        XCTAssertEqual(snapshot.takenAt, Self.fetchedDate)
        assertNoSecrets(snapshot)
    }

    func testEachMissingProfileFieldFailsOnlyTheProfileGroup() throws {
        let spec = try XCTUnwrap(bundled().harnesses.first { $0.id == "claude-code" }?.accountState)
        for field in spec.profile {
            let snapshot = try readFixture { self.setting(&$0, field.keyPath, nil) }
            let reading = try XCTUnwrap(claude(snapshot))
            XCTAssertEqual(reading.profile, .formatNotRecognized, field.keyPath)
            XCTAssertEqual(reading.usageWindows.filter { $0.state == .formatNotRecognized }.count, 0, field.keyPath)
            XCTAssertEqual(reading.identity, .matches, field.keyPath)
        }
    }

    func testWrongTypesFailTheirGroup() throws {
        let wrong: [(String, Any)] = [
            ("oauthAccount.seatTier", 3),
            ("oauthAccount.hasExtraUsageEnabled", "yes"),
            ("oauthAccount.hasExtraUsageEnabled", 1),          // a number is not a flag
            ("oauthAccount.subscriptionCreatedAt", 1_741_091_696),
            ("oauthAccount.subscriptionCreatedAt", "March 2025"),
        ]
        for (path, value) in wrong {
            let reading = try XCTUnwrap(claude(try readFixture { self.setting(&$0, path, value) }))
            XCTAssertEqual(reading.profile, .formatNotRecognized, path)
            XCTAssertEqual(reading.usageWindows.filter { $0.state != .formatNotRecognized }.count, 2, path)
        }
        let windowWrong: [(String, Any)] = [
            ("cachedUsageUtilization.utilization.five_hour.utilization", "42"),
            ("cachedUsageUtilization.utilization.five_hour.utilization", true),
            ("cachedUsageUtilization.utilization.five_hour.utilization", 42.5),
            ("cachedUsageUtilization.utilization.five_hour.resets_at", 1_795_273_800),
            ("cachedUsageUtilization.utilization.five_hour.resets_at", "Sat 15:30"),
        ]
        for (path, value) in windowWrong {
            let reading = try XCTUnwrap(claude(try readFixture { self.setting(&$0, path, value) }))
            XCTAssertEqual(reading.usageWindows.map(\.state).first, .formatNotRecognized, path)
            XCTAssertNotEqual(reading.usageWindows.map(\.state).last, .formatNotRecognized, path)
            XCTAssertNotEqual(reading.profile, .formatNotRecognized, path)
        }
        // The profile fetch time is not part of the profile group's shape.
        let reading = try XCTUnwrap(claude(try readFixture { self.setting(&$0, "oauthAccount.profileFetchedAt", "soon") }))
        XCTAssertNil(reading.profileFetchedAt)
        XCTAssertNotEqual(reading.profile, .formatNotRecognized)
    }

    func testNonObjectTopLevelReadsFormatNotRecognized() throws {
        let home = makeHome()
        try write([1, 2, 3], to: home)
        let reading = try XCTUnwrap(claude(AccountSnapshot.read(catalogue: try bundled(), home: home, now: Self.fetchedDate)))
        XCTAssertEqual(reading.profile, .formatNotRecognized)
        XCTAssertEqual(reading.identity, .unknown)
        XCTAssertEqual(reading.usageWindows.map(\.state), [.formatNotRecognized, .formatNotRecognized])
    }

    // MARK: Non-disclosure and the allowlist

    func testPersonalDataTokensAndCodenamesNeverReachTheSnapshot() throws {
        let snapshot = try readFixture { object in
            self.setting(&object, "oauthAccount.organizationType", Self.email)
            self.setting(&object, "oauthAccount.userRateLimitTier", Self.token)
        }
        assertNoSecrets(snapshot)
        XCTAssertNotNil(claude(snapshot))
    }

    func testSensitiveValuesInsideAllowlistedFieldsReadUnrecognized() throws {
        let snapshot = try readFixture({ object in
            self.setting(&object, "oauthAccount.seatTier", Self.email)
            self.setting(&object, "oauthAccount.billingType", Self.token)
        }, catalogue: try allowlistCatalogue())
        let reading = try XCTUnwrap(claude(snapshot))
        XCTAssertEqual(reading.profile, .fields([ProfileField(label: "Plan", value: .unrecognizedValue),
                                                 ProfileField(label: "Billing", value: .unrecognizedValue)]))
        assertNoSecrets(snapshot)
    }

    func testAllowlistedValueShowsItsDisplayName() throws {
        let snapshot = try readFixture(catalogue: try allowlistCatalogue())
        let reading = try XCTUnwrap(claude(snapshot))
        XCTAssertEqual(reading.profile, .fields([ProfileField(label: "Plan", value: .text("Max 20x")),
                                                 ProfileField(label: "Billing", value: .unrecognizedValue)]))
        XCTAssertEqual(reading.usageWindows.count, 1)
    }

    // MARK: Account match

    func testAccountMatchEqualDifferentAndMissing() throws {
        XCTAssertEqual(try claude(readFixture())?.identity, .matches)
        let differs = try readFixture { self.setting(&$0, "cachedUsageUtilization.accountUuid", Self.otherUUID) }
        XCTAssertEqual(claude(differs)?.identity, .differs)
        XCTAssertEqual(differs.harnesses["claude-code"]?.exportState, "read: profile ok; usage windows 2/2; identity differs")
        assertNoSecrets(differs)
        XCTAssertEqual(try claude(readFixture { self.setting(&$0, "cachedUsageUtilization.accountUuid", nil) })?.identity, .unknown)
        XCTAssertEqual(try claude(readFixture { self.setting(&$0, "oauthAccount.accountUuid", nil) })?.identity, .unknown)
        XCTAssertEqual(try claude(readFixture { self.setting(&$0, "oauthAccount.accountUuid", 7) })?.identity, .unknown)
    }

    // MARK: Independent groups (D11)

    func testMissingSubscriptionDateStillShowsUsage() throws {
        let reading = try XCTUnwrap(claude(try readFixture { self.setting(&$0, "oauthAccount.subscriptionCreatedAt", nil) }))
        XCTAssertEqual(reading.profile, .formatNotRecognized)
        XCTAssertEqual(reading.usageWindows.map(\.state), [.value(utilization: 42, resetsAt: date(Self.fiveHourReset)),
                                                           .value(utilization: 18, resetsAt: date(Self.sevenDayReset))])
    }

    func testMissingUsageCacheStillShowsProfile() throws {
        let snapshot = try readFixture { $0["cachedUsageUtilization"] = nil }
        let reading = try XCTUnwrap(claude(snapshot))
        guard case .fields(let fields) = reading.profile else { return XCTFail("profile not read") }
        XCTAssertEqual(fields.count, 7)
        XCTAssertEqual(reading.usageWindows.map(\.state), [.formatNotRecognized, .formatNotRecognized])
        XCTAssertNil(reading.usageFetchedAt)
        XCTAssertEqual(reading.identity, .unknown)
        XCTAssertEqual(snapshot.harnesses["claude-code"]?.exportState, "read: profile ok; usage windows 0/2; identity unknown")
    }

    func testMissingFetchTimeKeepsBothWindows() throws {
        let reading = try XCTUnwrap(claude(try readFixture { self.setting(&$0, "cachedUsageUtilization.fetchedAtMs", nil) }))
        XCTAssertNil(reading.usageFetchedAt)
        XCTAssertEqual(reading.usageWindows.filter { $0.state == .formatNotRecognized }.count, 0)
        for window in reading.usageWindows {
            XCTAssertEqual(window.freshness(fetchedAt: reading.usageFetchedAt, now: Self.fetchedDate), .fetchTimeUnknown)
        }
    }

    // MARK: Bounded reads

    func testFIFOWithNoWriterIsRefusedWithinADeadline() throws {
        let home = makeHome()
        let path = home.appendingPathComponent(".claude.json").path
        XCTAssertEqual(mkfifo(path, 0o600), 0)
        let catalogue = try bundled()
        let done = expectation(description: "FIFO refused")
        let box = ResultBox()
        DispatchQueue.global().async {
            box.value = AccountSnapshot.read(catalogue: catalogue, home: home, now: Self.fetchedDate).harnesses["claude-code"]
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(box.value, .unreadable(reason: "Not a regular file"))
    }

    func testSymbolicLinkIsRefused() throws {
        let home = makeHome()
        let target = home.appendingPathComponent("real.json")
        try JSONSerialization.data(withJSONObject: fixture()).write(to: target)
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent(".claude.json"), withDestinationURL: target)
        let snapshot = AccountSnapshot.read(catalogue: try bundled(), home: home, now: Self.fetchedDate)
        XCTAssertEqual(snapshot.harnesses["claude-code"], .unreadable(reason: "A symbolic link; not followed"))
        XCTAssertEqual(snapshot.harnesses["claude-code"]?.exportState, "unreadable")
    }

    func testFileOverTheCapReadsFileTooLarge() throws {
        let home = makeHome()
        let url = home.appendingPathComponent(".claude.json")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(AccountSnapshot.fileCap + 1))
        try handle.close()
        let snapshot = AccountSnapshot.read(catalogue: try bundled(), home: home, now: Self.fetchedDate)
        XCTAssertEqual(snapshot.harnesses["claude-code"], .unreadable(reason: "File too large"))
    }

    func testMissingFileReadsFileMissingWithoutRetry() throws {
        var pauses = 0
        let snapshot = AccountSnapshot.read(catalogue: try bundled(), home: makeHome(), now: Self.fetchedDate,
                                            readFile: { BoundedFile.read($0, cap: AccountSnapshot.fileCap) }, pause: { pauses += 1 })
        XCTAssertEqual(snapshot.harnesses["claude-code"], .fileMissing)
        XCTAssertEqual(snapshot.harnesses["claude-code"]?.exportState, "file missing")
        XCTAssertEqual(pauses, 0)
    }

    func testTildeExpandsAgainstTheInjectedHome() throws {
        var paths: [String] = []
        let home = URL(fileURLWithPath: "/nonexistent-home")
        _ = AccountSnapshot.read(catalogue: try bundled(), home: home, now: Self.fetchedDate,
                                 readFile: { paths.append($0); return .failure(.missing) }, pause: {})
        XCTAssertEqual(paths, ["/nonexistent-home/.claude.json"])
    }

    // MARK: Retry (D5)

    func testTruncatedThenValidYieldsTheValidReading() throws {
        let valid = try JSONSerialization.data(withJSONObject: fixture())
        var reads = 0, pauses = 0
        let snapshot = AccountSnapshot.read(catalogue: try bundled(), home: makeHome(), now: Self.fetchedDate, readFile: { _ in
            reads += 1
            return .success(reads == 1 ? valid.prefix(valid.count / 2) : valid)
        }, pause: { pauses += 1 })
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(pauses, 1)
        XCTAssertEqual(claude(snapshot)?.identity, .matches)
    }

    func testTwoTruncatedReadsReadUnreadable() throws {
        let valid = try JSONSerialization.data(withJSONObject: fixture())
        var reads = 0, pauses = 0
        let snapshot = AccountSnapshot.read(catalogue: try bundled(), home: makeHome(), now: Self.fetchedDate, readFile: { _ in
            reads += 1
            return .success(valid.prefix(valid.count / 2))
        }, pause: { pauses += 1 })
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(pauses, 1)
        XCTAssertEqual(snapshot.harnesses["claude-code"], .unreadable(reason: "Not valid JSON"))
    }

    // MARK: Freshness (D6, D13, D22)

    private func window(resetsAt: Date) -> UsageWindowReading {
        UsageWindowReading(id: "five_hour", label: "5-hour window", state: .value(utilization: 87, resetsAt: resetsAt))
    }

    func testFreshnessRows() {
        let fetched = Self.fetchedDate
        let reset = fetched.addingTimeInterval(3 * 3600)
        let now = fetched.addingTimeInterval(3600)
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: fetched, now: now), .fetched(fetched))
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: fetched, now: fetched), .fetched(fetched))
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: nil, now: now), .fetchTimeUnknown)
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: now.addingTimeInterval(60), now: now), .fetchTimeUnknown)
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: fetched, now: reset.addingTimeInterval(1)), .resetSinceFetch)
        // Stale exactly when now is past resets_at, not at it.
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: fetched, now: reset), .fetched(fetched))
        XCTAssertNil(UsageWindowReading(id: "x", label: "X", state: .formatNotRecognized).freshness(fetchedAt: fetched, now: now))
    }

    func testResetPassedOutranksUnknownFetchTime() {
        let reset = Self.fetchedDate
        let now = reset.addingTimeInterval(60)
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: nil, now: now), .resetSinceFetch)
        XCTAssertEqual(window(resetsAt: reset).freshness(fetchedAt: now.addingTimeInterval(3600), now: now), .resetSinceFetch)
    }

    func testOneSnapshotTurnsStaleAsTheClockCrossesTheReset() throws {
        let snapshot = try readFixture()
        let reading = try XCTUnwrap(claude(snapshot))
        let fiveHour = reading.usageWindows[0]
        let resetsAt = date(Self.fiveHourReset)
        XCTAssertEqual(fiveHour.freshness(fetchedAt: reading.usageFetchedAt, now: resetsAt.addingTimeInterval(-60)), .fetched(Self.fetchedDate))
        XCTAssertEqual(fiveHour.freshness(fetchedAt: reading.usageFetchedAt, now: resetsAt.addingTimeInterval(60)), .resetSinceFetch)
        XCTAssertEqual(snapshot.harnesses["claude-code"]?.exportState(now: resetsAt.addingTimeInterval(60)),
                       "read: profile ok; usage windows 2/2; identity matches; freshness reset since fetch, fetched")
    }

    // MARK: Dates and timestamps (D2, D3)

    func testDateFormats() {
        let base = Date(timeIntervalSince1970: 1_795_255_200)
        XCTAssertEqual(AccountValues.date("2026-11-21T10:00:00Z"), base)
        XCTAssertEqual(AccountValues.date("2026-11-21T10:00:00+00:00"), base)
        XCTAssertEqual(AccountValues.date("2026-11-21T12:00:00+02:00"), base)
        XCTAssertEqual(AccountValues.date("2026-11-21T10:00:00.123Z")!.timeIntervalSince1970, 1_795_255_200.123, accuracy: 0.0005)
        XCTAssertEqual(AccountValues.date("2026-11-21T10:00:00.123456+00:00")!.timeIntervalSince1970, 1_795_255_200.123, accuracy: 0.001)
        XCTAssertEqual(AccountValues.date("2026-11-21T10:00:00.000000Z"), base)
        for other in ["2026-11-21", "2026-11-21 10:00:00Z", "21 Nov 2026", "1795255200", "", "2026-11-21T10:00:00"] {
            XCTAssertNil(AccountValues.date(other), other)
        }
    }

    func testIntegerTimestampsUseTheUnitAndYearRange() throws {
        XCTAssertEqual(AccountValues.timestamp(NSNumber(value: Self.fetchedMs), unit: .milliseconds), Self.fetchedDate)
        XCTAssertEqual(AccountValues.timestamp(NSNumber(value: 1_795_255_200), unit: .seconds), Self.fetchedDate)
        XCTAssertNil(AccountValues.timestamp(NSNumber(value: 1_795_255_200), unit: .milliseconds))   // 1970
        XCTAssertNil(AccountValues.timestamp(NSNumber(value: Self.fetchedMs), unit: .seconds))       // far future
        XCTAssertNil(AccountValues.timestamp(NSNumber(value: true), unit: .milliseconds))
        XCTAssertNil(AccountValues.timestamp("1795255200000", unit: .milliseconds))
        let reading = try XCTUnwrap(claude(try readFixture { self.setting(&$0, "cachedUsageUtilization.fetchedAtMs", 1_795_255_200) }))
        XCTAssertNil(reading.usageFetchedAt)
        XCTAssertEqual(reading.profileFetchedAt, Self.fetchedDate)
        // A future fetch time is kept; the app judges it against its clock.
        let future = try XCTUnwrap(claude(try readFixture { self.setting(&$0, "oauthAccount.profileFetchedAt", Self.fetchedMs + 86_400_000) }))
        XCTAssertEqual(future.profileFetchedAt, Self.fetchedDate.addingTimeInterval(86_400))
    }

    // MARK: Catalogue

    func testCatalogueRejectsUnsafeAccountStatePath() {
        for path in ["~/../.claude.json", ".claude.json", "relative/.claude.json", "*/.claude.json"] {
            let json = """
            {"version":1,"oneOffRunnerRoots":[],"harnesses":[{"id":"x","label":"X","executables":["x"],"installPlaces":[],
             "officialSources":[],"teamID":null,"extensionSources":[],
             "accountState":{"path":"\(path)","profile":[],
              "profileFetchedAt":{"keyPath":"a","unit":"milliseconds"},"usageFetchedAt":{"keyPath":"b","unit":"milliseconds"},
              "usageWindows":[],"profileIdentityPath":"c","usageIdentityPath":"d"}}]}
            """
            XCTAssertThrowsError(try HarnessCatalogue.decode(Data(json.utf8)), path)
        }
    }

    func testCodexReadsPlanInCredentialFileAndOthersNotCatalogued() throws {
        let catalogue = try bundled()
        let snapshot = AccountSnapshot.read(catalogue: catalogue, home: makeHome(), now: Self.fetchedDate)
        XCTAssertEqual(Set(snapshot.harnesses.keys), Set(catalogue.harnesses.map(\.id)))
        XCTAssertEqual(snapshot.harnesses["codex-cli"], .planInCredentialFile)
        XCTAssertEqual(snapshot.harnesses["codex-cli"]?.exportState, "plan in credential file")
        XCTAssertEqual(snapshot.harnesses["gemini-cli"], .notCatalogued)
        XCTAssertEqual(snapshot.harnesses["gemini-cli"]?.exportState, "not catalogued")
    }

    func testBundledCatalogueHasClaudeCodeAccountState() throws {
        let spec = try XCTUnwrap(bundled().harnesses.first { $0.id == "claude-code" }?.accountState)
        XCTAssertEqual(spec.path, "~/.claude.json")
        XCTAssertEqual(spec.usageWindows.map(\.id), ["five_hour", "seven_day"])
        XCTAssertEqual(spec.profileFetchedAt.unit, .milliseconds)
        XCTAssertEqual(spec.usageFetchedAt.unit, .milliseconds)
    }

    func testEmptySnapshot() {
        XCTAssertEqual(AccountSnapshot.empty.takenAt, .distantPast)
        XCTAssertTrue(AccountSnapshot.empty.harnesses.isEmpty)
    }
}

private final class ResultBox: @unchecked Sendable {
    var value: HarnessAccount?
}
