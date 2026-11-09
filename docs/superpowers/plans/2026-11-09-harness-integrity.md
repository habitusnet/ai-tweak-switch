# Harness Integrity and Skills Baseline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** AI Switch inventories coding-agent harnesses on the Mac, judges each copy against its publisher's proof, keeps a redacted text baseline of their skills, agents, hooks and MCP entries, and reports findings with fix steps.

**Architecture:**
- **AISwitchCore** gains a `Harness/` folder holding pure, injectable pieces: catalogue, copy finder, offline evidence, records, baseline capture, baseline findings, report contract and online verifier.
- **`HarnessService`** is an actor that composes them into one check.
- **`AppModel`** runs the check on demand and on a schedule while the app is open.
- **The app target** gains a Harnesses section (Advanced), an Overview line, a menu line, and a notification for a newly Failed copy.

**Tech Stack:** Swift 6.3, Swift 5 language mode, SwiftUI, XCTest, the Security framework (`SecStaticCode`) and Foundation `URLSession`. No new package dependencies.

**Spec:** `docs/superpowers/specs/2026-11-09-harness-integrity-design.md`

**Branch:** `harness-integrity`, in the worktree `/Users/groot/tools/ai-switch-harness`. It stays off `main` until the owner merges it after build 14, because of the preview feature freeze.

## Global Constraints

- **No program is run.** Nothing the scan finds is executed, `--version` included.
- **Subprocesses go through `CommandRunner` only,** with fixed absolute tool paths. The only allowed tool is `/usr/bin/tar`, in the online npm check.
- **Signatures are read with `SecStaticCode`,** never a subprocess.
- **No network unless online checks are on.** The `harnessOnlineChecks` UserDefaults key defaults to `false`. Tests never touch the network or the real home folder: every component takes a `root: URL` / `home: URL` and a `URLSession`.
- **Secrets are never read or stored.** No keychain, no credential store, no secret value from any settings file. Env values, header values, and the userinfo and query parts of URLs become the marker `"<redacted>"`.
- **Skill text stays local.** It never reaches the journal, logs, the diagnostic export or the report files. The export may carry counts and levels.
- **Wording:** the best level's label is exactly `Verified by publisher`. No copy says "safe" or "OK".
- **Evidence levels:** exactly `verifiedByPublisher`, `unchangedSinceFirstSeen`, `unverified` and `failed`.
- **Verified by publisher, offline:** a valid `--strict`-equivalent signature (`kSecCSStrictValidate`) whose team ID equals the catalogue's `teamID`. Notarization only adds evidence when online checks are on.
- **App data:**
  - `AppDataFile` (0600, fail-closed) next to the journal, in `harness-records.json` and `harness-report.json`;
  - the baseline folder `harness-baseline/` (0700).
- **No `OperationRecord`.** A check creates none.
- **Capabilities:** each new entry has kind `.observation`.
- **Schedule:** a check at launch, then every 6 hours, only while AI Switch runs. There is no helper.
- **Bounds:**
  - PATH: 64 entries, 8 symlink hops.
  - Executables: 512 MiB for hashing.
  - Baseline text files: 256 KiB each, 200 files per skill folder, symlink depth 4.
  - History: 5 earlier copies per item.
  - npm tarballs: 64 MiB.

## Review Focus

1. **A settings file holding an API key** next to MCP entries (`~/.claude.json` with `"env": {"ANTHROPIC_API_KEY": "sk-..."}` and an unrelated `"primaryApiKey"` key). Expect no `sk-` substring anywhere in `harness-baseline/`, the report or the export. Test: Task 4, `testSecretsNeverReachTheBaseline`.
2. **A symlink loop or a link to `/etc`** inside `~/.claude/skills`. Expect the scan to finish, list the link and flag it. It never hangs or reads outside home. Test: Task 4, `testSymlinkLoopAndOutsideTargetAreFlaggedNotRead`.
3. **A PATH with a relative entry, a network mount, a missing directory, or 500 entries.** Expect a bounded scan, skipped bad entries, and no crash. Test: Task 2, `testHostilePathEntriesAreBounded`.
4. **A copy replaced between scans while it reports the same version.** Expect `failed`, with the finding "changed while its version stayed the same". Test: Task 3, `testSameVersionDifferentHashFails`.
5. **An online check redirected to an unlisted host, or a tarball above 64 MiB.** Expect the check to stop, the level to stay offline, and the reason to be shown. Test: Task 7, `testRedirectOffAllowlistStops`, `testOversizeTarballKeepsOfflineLevel`.

---

### Task 1: The harness catalogue

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessCatalogue.swift`
- Create: `Sources/AISwitchCore/Resources/Harnesses.json`
- Create: `Tests/AISwitchCoreTests/HarnessCatalogueTests.swift`
- Create: `THIRD_PARTY_FACTS.md` (sources for each catalogue fact)

**Interfaces:**
- Produces:
  - `public struct HarnessEntry: Codable, Sendable, Identifiable { id, label: String; executables: [String]; installPlaces: [InstallPlace]; officialSources: [OfficialSource]; teamID: String?; extensionSources: [ExtensionSource] }`
  - `public struct InstallPlace: Codable, Sendable { method: InstallMethod; pattern: String }`, where `pattern` is a home-relative (`~/…`) or absolute glob-free prefix.
  - `public enum InstallMethod: String, Codable, Sendable { homebrew, npmGlobal, applications, nativeInstaller, versionManager, agentOrchestrator, oneOffRunner, unknown }`
  - `public struct OfficialSource: Codable, Sendable { method: InstallMethod; kind: SourceKind; name: String; redirectHosts: [String] }`
  - `public enum SourceKind: String, Codable, Sendable { npm, homebrewCask, homebrewFormula, githubRelease, vendorDownload }`
  - `public struct ExtensionSource: Codable, Sendable { kind: ExtensionKind; path: String }`
  - `public enum ExtensionKind: String, Codable, Sendable { skill, agent, command, plugin, settingsHooksAndMCP }`
  - `public struct HarnessCatalogue: Codable, Sendable { version: Int; harnesses: [HarnessEntry]; static func bundled() throws -> HarnessCatalogue }`

- [ ] **Step 1: Write the failing tests.**
  - `testBundledCatalogueLoadsAll13`: the ids equal `["claude-code","codex-cli","github-copilot","antigravity","cursor","gemini-cli","grok-build","hermes-agent","kiro","opencode","pi-coding-agent","mistral-vibe","qoder"]`.
  - `testEveryRedirectHostIsBareHostname`: no scheme, path or port.
  - `testFirstFiveHaveOfficialSources`: claude-code, codex-cli, gemini-cli, opencode and github-copilot each have at least one `officialSources` entry.
  - `testPatternsAreSafe`: no `..`, no empty component.
- [ ] **Step 2:** Run `swift test --filter HarnessCatalogueTests`. Expected: FAIL, `HarnessCatalogue` undefined.
- [ ] **Step 3: Research and write `Harnesses.json`.** The ids follow SonoYa's `catalogue.yaml` (eth-sonoya @ 3aad10d). Executables, install places, npm and Homebrew names, and redirect hosts come from Agent Orchestrator @ `6f4f9415` (`systeminstall/agentplans.go`, `binaryutil/managed.go`) and vendor docs.
  - **`teamID`:** only from evidence, never from memory. Run `codesign -dv` on an installed vendor copy (owner's Mac) or use the vendor's documentation. Record each source in `THIRD_PARTY_FACTS.md`. Leave it `null` when unproven.
  - **Extension sources:** claude-code, codex-cli and opencode get theirs from SonoYa's `extensions.yaml`. The others get `[]`.
- [ ] **Step 4: Implement `HarnessCatalogue.bundled()`** from `Bundle.module`, as `ModelLibrary` loads `Models.json`, with validation that throws on unsafe patterns.
- [ ] **Step 5:** Run the tests. Expected: PASS.
- [ ] **Step 6:** Commit: `feat(harness): catalogue of 13 harnesses with official sources`.

### Task 2: Finding copies

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessCopyFinder.swift`
- Create: `Tests/AISwitchCoreTests/HarnessCopyFinderTests.swift`

**Interfaces:**
- Consumes: `HarnessCatalogue`, `HarnessEntry`, `InstallMethod`.
- Produces:
  - `public struct HarnessCopy: Codable, Sendable, Hashable { harnessID: String; originalPath: String; resolvedPath: String; placeLabel: String; method: InstallMethod; version: String?; pathRank: Int?; oneOffTrace: Bool }`. `pathRank` is the 0-based position on PATH; it is nil when the copy was found only in a known place.
  - `public struct HarnessCopyFinder { init(catalogue: HarnessCatalogue, home: URL, path: String, fileManager: FileManager = .default); func find() -> [HarnessCopy] }`
  - `public static func placeLabel(_ path: String, home: URL) -> String`. It maps to `~/…`, `/opt/homebrew/…`, `/usr/local/…` or `/Applications/…`, and otherwise to `elsewhere`.

- [ ] **Step 1: Write the failing tests.** All of them use a temporary home with fixture files.
  - `testFindsCopiesInPathOrderWithRank`: two `claude` files on PATH; the ranks are 0 and 1.
  - `testResolvesSymlinkAndKeepsOriginal`.
  - `testStaticVersionFromPackageJson`: an npm layout `lib/node_modules/@anthropic-ai/claude-code/package.json` with `"version":"2.1.0"` gives version `"2.1.0"`, method `.npmGlobal`.
  - `testStaticVersionFromInfoPlist`: an app bundle `CFBundleShortVersionString`.
  - `testUnknownVersionStaysNil`.
  - `testOneOffRunnerCacheIsTrace`: `~/.npm/_npx/<hash>/node_modules/@openai/codex/package.json` gives `oneOffTrace == true`, method `.oneOffRunner`.
  - `testHostilePathEntriesAreBounded`: relative, missing and 500 entries; the scan reads at most 64, skips relative entries, and doesn't crash.
  - `testNeverExecutes`: a fixture "executable" that would create a marker file when run; the marker never appears.
- [ ] **Step 2:** Run `swift test --filter HarnessCopyFinderTests`. Expected: FAIL.
- [ ] **Step 3: Implement `HarnessCopyFinder.find()`.**
  - Use `lstat` per component, and regular files only after resolution.
  - Skip network volumes via the `URLResourceValues.volumeIsLocal == false` check.
  - Version: walk up at most 4 directories for a `package.json` whose `name` matches an official npm source; otherwise use the enclosing `.app`'s Info.plist.
  - Method: the longest-matching `InstallPlace.pattern`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): find copies on PATH, known places and one-off caches`.

### Task 3: Offline evidence, records and copy findings

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessEvidence.swift`
- Create: `Sources/AISwitchCore/Harness/HarnessRecords.swift`
- Create: `Tests/AISwitchCoreTests/HarnessEvidenceTests.swift`

**Interfaces:**
- Consumes: `HarnessCopy`, `HarnessEntry`, `AppDataFile`.
- Produces:
  - `public enum EvidenceLevel: String, Codable, Sendable { verifiedByPublisher, unchangedSinceFirstSeen, unverified, failed }`
  - `public enum SignatureState: String, Codable, Sendable { valid, invalid, unsigned, unsupported, unknown }`
  - `public struct SignatureReading: Codable, Sendable, Equatable { state: SignatureState; teamID: String? }`
  - `public protocol SignatureReader: Sendable { func read(_ path: String) -> SignatureReading }`
  - `public struct SecStaticCodeReader: SignatureReader`, using `SecStaticCodeCreateWithPath`, `SecStaticCodeCheckValidity` with `kSecCSStrictValidate | kSecCSCheckAllArchitectures`, and the team from `SecCodeCopySigningInformation` `kSecCodeInfoTeamIdentifier`.
  - `public struct CopyFinding: Codable, Sendable, Hashable { kind: CopyFindingKind; detail: String }`
  - `public enum CopyFindingKind: String, Codable, Sendable { signatureInvalid, wrongTeam, changedSameVersion, shadowing, silentUpdate, unexpectedPlace, publisherMismatch }`
  - `public struct CopyVerdict: Codable, Sendable { copy: HarnessCopy; level: EvidenceLevel; evidence: [String]; findings: [CopyFinding]; sha256: String? }`
  - `public struct HarnessRecords: Codable, Sendable { version: Int /* 1 */; uid: UInt32; copies: [String: CopyRecord] /* key: resolvedPath */; static func load(from directory: URL) throws -> HarnessRecords?; func save(to directory: URL) throws }`
  - `public struct CopyRecord: Codable, Sendable { version: String?; sha256: String; firstSeen: Date; methodMarker: String? }`
  - `public enum HarnessEvidence { static func judge(copies: [HarnessCopy], catalogue: HarnessCatalogue, signatures: SignatureReader, records: HarnessRecords?, online: [String: OnlineResult] /* Task 7; [:] offline */) -> (verdicts: [CopyVerdict], records: HarnessRecords) }`
  - `public static func fixSteps(for verdict: CopyVerdict, entry: HarnessEntry) -> [String]`
  - `public struct OnlineResult: Codable, Sendable { outcome: OnlineOutcome; evidence: String }` and `public enum OnlineOutcome: String, Codable, Sendable { matches, differs, unavailable }`. They are defined here so `judge` can take them; Task 7 produces them.

- [ ] **Step 1: Write the failing tests.** They use a fake `SignatureReader` and fixture files.
  - `testOnlineResultsApply`:
    - `matches` raises an unsigned copy to `.verifiedByPublisher`.
    - `differs` gives `.failed` with `.publisherMismatch`.
    - `unavailable` keeps the offline level and adds its evidence.
  - `testValidSignatureExpectedTeamIsVerified`: level `.verifiedByPublisher`, and evidence contains `"Apple signature valid, team <ID>"`.
  - `testValidSignatureOtherTeamFails`: `.failed` with `.wrongTeam`.
  - `testInvalidSignatureFails`.
  - `testUnsignedFirstSightingIsUnverified`, and the record is written.
  - `testUnsignedSameHashLaterIsUnchangedSinceFirstSeen`.
  - `testSameVersionDifferentHashFails`: `.failed` with `.changedSameVersion`.
  - `testVersionChangeWithoutMethodMarkerChangeIsSilentUpdate`. `methodMarker` is the modification date of the method's own record: the Homebrew `INSTALL_RECEIPT.json`, the npm package folder `package.json`, or the native installer's versions folder.
  - `testShadowingWhenFirstOnPathIsWeaker`.
  - `testUnexpectedPlace`: method `.unknown`.
  - `testNoLevelEverSaysSafe`: no evidence or fix string contains "safe" or "OK" (case-sensitive word match).
  - `testRecordsRoundTripAndFailClosed`: a symlinked file throws.
- [ ] **Step 2:** Run `swift test --filter HarnessEvidenceTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The SHA-256 uses `CryptoKit`, streaming, with files over 512 MiB getting `sha256 = nil` and the evidence note "too large to hash".
  - A failed record cannot become first seen: a copy that is `failed` is never written to records.
  - `fixSteps` follows the spec's examples, built from the catalogue's official source.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): offline evidence levels, first-seen records and fix steps`.

### Task 4: Baseline capture

**Files:**
- Create: `Sources/AISwitchCore/Harness/ExtensionBaseline.swift`
- Create: `Sources/AISwitchCore/Harness/SettingsExtractor.swift`
- Create: `Tests/AISwitchCoreTests/ExtensionBaselineTests.swift`

**Interfaces:**
- Consumes: `HarnessCatalogue.extensionSources`.
- Produces:
  - `public struct BaselineItem: Codable, Sendable, Hashable { id: String /* harness|kind|placeLabel */; harnessID: String; kind: ExtensionKind; name: String; placeLabel: String; linkTargetLabel: String?; files: [BaselineFile]; sha256: String /* over sorted file hashes */ }`
  - `public struct BaselineFile: Codable, Sendable, Hashable { relativePath: String; sha256: String; text: String }`
  - `public struct BaselineCapture { init(catalogue: HarnessCatalogue, home: URL); func capture() -> (items: [BaselineItem], flags: [BaselineFlag]) }`
  - `public struct BaselineFlag: Codable, Sendable, Hashable { placeLabel: String; reason: String }`, used for links outside home, loops, oversize files and unreadable files.
  - `public enum SettingsExtractor { static func extractJSON(_ data: Data) -> String?; static func extractTOML(_ text: String) -> String? }` Each returns only the hook and MCP entries, redacted, as stable text, or nil when there are none.
  - `public struct BaselineStore { init(directory: URL); func load() throws -> StoredBaseline?; func save(_ items: [BaselineItem], at: Date) throws }`
  - `public struct StoredBaseline: Codable, Sendable { version: Int; uid: UInt32; items: [String: StoredItem] }`
  - `public struct StoredItem: Codable, Sendable { current: BaselineItem; firstSeen: Date; lastChanged: Date; history: [BaselineItem] /* ≤5 */ }`

- [ ] **Step 1: Write the failing tests.**
  - `testSkillCapturesEveryTextFileIncludingScripts`: `SKILL.md` plus `scripts/run.sh`, with a `.png` skipped.
  - `testFileOverLimitIsFlaggedNotCopied`.
  - `testSymlinkedSkillIsFollowedWithBothLabels`.
  - `testSymlinkLoopAndOutsideTargetAreFlaggedNotRead`.
  - `testSecretsNeverReachTheBaseline`:
    - The input is a `.claude.json` with `mcpServers.x.env.KEY = "sk-live-123"`, `headers.Authorization = "Bearer abc"`, `url = "https://u:p@h/x?token=t"`, plus `primaryApiKey = "sk-other"` and `oauthAccount{…}`.
    - Expected after capture and save:
      - Every file under the store directory, read as bytes, contains none of `sk-live-123`, `abc`, `u:p`, `token=t` or `sk-other`.
      - The extracted text contains `"KEY"` and `"<redacted>"`.
  - `testTOMLKeepsOnlyMcpAndHooksTables`: Codex `config.toml` with `[mcp_servers.x]` and `[mcp_servers.x.env]` keeps those tables, with env values redacted, and drops `model = …` and `[profiles.y]`.
  - `testHistoryKeepsFiveEarlierCopies`.
  - `testStoreIsOwnerOnly`: the directory is 0700 and files are 0600.
- [ ] **Step 2:** Run `swift test --filter ExtensionBaselineTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Text types:** `.md .json .toml .yaml .yml .txt .sh .bash .zsh .py .js .mjs .cjs .ts`. Anything else is skipped.
  - **JSON:** the extractor keeps the `mcpServers`, `hooks` and per-project `mcpServers` keys only, then redacts `env.*` values, `headers.*` values, and URL userinfo and query.
  - **TOML:** the extractor is line-based. It keeps a table header matching `^\[(mcp_servers|hooks)(\..+)?\]$` and its key lines up to the next header, and redacts values in `env`/`headers`/`http_headers` tables and URL parts. This is not a general TOML parser, and the comment says so.
  - **Storage:** the store writes one `AppDataFile` per harness under `harness-baseline/`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): redacted skills/agents/hooks baseline with history`.

### Task 5: Baseline findings

**Files:**
- Create: `Sources/AISwitchCore/Harness/BaselineFindings.swift`
- Create: `Tests/AISwitchCoreTests/BaselineFindingsTests.swift`

**Interfaces:**
- Consumes: `StoredBaseline`, `[BaselineItem]`.
- Produces:
  - `public enum BaselineFindingKind: String, Codable, Sendable { changed, new, removed, duplicate, sameNameDifferentContent, looksRisky }`
  - `public struct BaselineFinding: Codable, Sendable, Hashable { kind: BaselineFindingKind; itemIDs: [String]; rule: String?; line: Int?; detail: String }`
  - `public enum BaselineFindings { static func compare(previous: StoredBaseline?, current: [BaselineItem]) -> [BaselineFinding]; static func risks(in item: BaselineItem) -> [BaselineFinding]; static func diff(_ old: String, _ new: String) -> [DiffLine] }`
  - `public enum DiffLine: Equatable, Sendable { same(String), added(String), removed(String) }`

- [ ] **Step 1: Write the failing tests.** There is one test per risk rule, each with a positive and a negative fixture.
  - Rule ids: `invisible-unicode` (U+200B–U+200F, U+202A–U+202E, U+2066–U+2069, U+E0000–U+E007F), `ignore-instructions`, `pipe-to-shell` (`curl|wget … | (ba|z)?sh`), `credential-read` (`~/.ssh`, `security find-`, `Keychains`, `.aws/credentials`), `send-to-url` (`curl -d`/`--data`/`fetch(` with a URL), `encoded-blob` (a base64 run of 200 or more characters), `hook-runs-command`, `unpinned-mcp-package` (`npx` package without `@version`).
  - Comparison tests: `testChangedNewRemoved`, `testDuplicateByContent`, `testSameNameDifferentContent`.
  - `testRiskFindingNamesLineAndRule`.
  - `testDiffIsLineBased`.
- [ ] **Step 2:** Run `swift test --filter BaselineFindingsTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** The diff is a line-based LCS, capped at 2,000 lines per side; above that it gives one `removed` and one `added` summary line.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): baseline change, duplicate and risk findings`.

### Task 6: The shared report contracts

**Files:**
- Create: `docs/contracts/HarnessIntegrity-v1.md`
- Create: `docs/contracts/HarnessIntegrity-v1.schema.json`
- Create: `docs/contracts/ExtensionBaseline-v1.md`
- Create: `docs/contracts/ExtensionBaseline-v1.schema.json`
- Create: `Sources/AISwitchCore/Harness/HarnessReport.swift`
- Create: `Tests/AISwitchCoreTests/HarnessReportTests.swift`

**Interfaces:**
- Consumes: `CopyVerdict`, `BaselineFinding`, `BaselineItem`.
- Produces:
  - `public struct HarnessReport: Codable, Sendable { contract: String /* "HarnessIntegrity/v1" */; producer: String /* "AI Switch <version>" */; generatedAt: Date; copies: [ReportCopy]; baseline: BaselineReport }`
  - `ReportCopy` holds labels only: `harnessID`, `placeLabel`, `method`, `version`, `level`, `evidence`, and `findings` kinds.
  - `BaselineReport` has `contract: "ExtensionBaseline/v1"` and items as `{harnessID, kind, name, placeLabel, sha256}` plus findings. It carries no text, and no `text` key exists in the schema.
  - `public static func write(_ r: HarnessReport, to directory: URL) throws`, which writes `harness-report.json` via `AppDataFile`.
  - `public static func readPeer(at url: URL) -> HarnessReport?`, which is read-only, fail-soft (nil on anything unexpected), and accepts only known contract strings.
  - `public static let sonoyaReportURL: URL`, which is `~/Library/Application Support/SonoYa/harness-report.json`.

- [ ] **Step 1: Write the failing tests.**
  - `testReportHasNoTextOrAbsolutePaths`: the encoded JSON has no `"text"` key and no string starting with `/Users/`.
  - `testSchemaMatchesEncoder`: a hand-checked required-keys walk of the schema against an encoded sample.
  - `testSchemaHashMatchesVersion`: the SHA-256 of each `.schema.json` equals the constant `HarnessReport.schemaHashes[...]`, so a drift fails the build.
  - `testPeerReportNeverRaisesOwnLevel`: the UI model combines a peer `verifiedByPublisher` with our `unverified`, and our level stays `unverified`; the peer is shown as "SonoYa also checked this: Verified by publisher".
  - `testPeerUnknownContractIgnored`.
- [ ] **Step 2:** Run `swift test --filter HarnessReportTests`. Expected: FAIL.
- [ ] **Step 3: Write the contract docs and schemas.** AI Switch implements first, so these copies are canonical. Each `.md` states the rules from the spec's Coexistence section. Implement `HarnessReport`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): HarnessIntegrity/v1 and ExtensionBaseline/v1 report contracts`.

### Task 7: Online checks (opt-in)

**Files:**
- Create: `Sources/AISwitchCore/Harness/OnlineVerifier.swift`
- Create: `Tests/AISwitchCoreTests/OnlineVerifierTests.swift`

**Interfaces:**
- Consumes: `HarnessCopy`, `OfficialSource`.
- Consumes also: `OnlineResult`, `OnlineOutcome` (Task 3).
- Produces:
  - `public struct OnlineVerifier { init(session: URLSession, tar: String = "/usr/bin/tar"); func verify(_ copy: HarnessCopy, source: OfficialSource) async -> OnlineResult; static func disclosure(for catalogue: HarnessCatalogue) -> [String] /* "registry.npmjs.org: package name and version" … */ }`
- `HarnessEvidence.judge` (Task 3) consumes `[resolvedPath: OnlineResult]`:
  - `matches` raises an unsigned copy to `verifiedByPublisher`.
  - `differs` sets `failed` with `.publisherMismatch`.
  - `unavailable` leaves the level as it is, and adds its reason to the evidence.

- [ ] **Step 1: Write the failing tests.** They use a `URLProtocol` stub; no real network.
  - `testNpmTarballMatchesInstalledTree`: the stub serves registry JSON with `dist.tarball` and `dist.integrity`, plus the tarball. The installed fixture tree is equal, so the result is `matches`.
  - `testNpmTarballDiffers`: one file changed, so `differs` names the file's relative path.
  - `testIntegrityMismatchOnDownloadIsUnavailable`: the tarball doesn't match `dist.integrity`.
  - `testRedirectOffAllowlistStops`.
  - `testRedirectToListedHostFollows`.
  - `testOversizeTarballKeepsOfflineLevel`: `Content-Length` over 64 MiB gives `unavailable` with "larger than the 64 MiB check limit".
  - `testChecksumFileMatch`: a GitHub release `SHA256SUMS` matched against the copy's SHA-256.
  - `testDisclosureListsEveryHostIncludingRedirects`.
- [ ] **Step 2:** Run `swift test --filter OnlineVerifierTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Redirects:** a `URLSessionTaskDelegate` `willPerformHTTPRedirection` refuses any host not in the source's `redirectHosts`.
  - **Extraction:** the tarball goes to a fresh temporary directory, via `CommandRunner.run("/usr/bin/tar", ["-xzf", tgz, "-C", dir])` with a 30 s timeout. The extracted tree is compared by SHA-256 per file, ignoring npm's added `package.json` fields only if the vendor tarball lacks them (`_resolved`, `_integrity`, `_from`).
  - **Notarization:** if a dependable API exists for bare binaries on macOS 27, add it as evidence only. Otherwise the evidence says "notarization not checked", and a code comment explains why. Research this in the step and record the result in `THIRD_PARTY_FACTS.md`.
  - **GitHub attestations:** checksum files only in this release. Sigstore attestation verification is noted as later in the contract doc.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): opt-in online verification with redirect allowlist`.

### Task 8: HarnessService and AppModel integration

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessService.swift`
- Modify: `Sources/AISwitchCore/Capabilities.swift`. Add `harness.integrity` (Observation, destination "Harnesses") and `harness.baseline` (Observation).
- Modify: `Sources/AISwitch/AppModel.swift`:
  - the section enum;
  - the published state;
  - the schedule;
  - the notification;
  - the diagnostic export near `:1394`;
  - `nextStep` (when harness attention is needed, Overview is not calm).
- Test: `Tests/AISwitchCoreTests/HarnessServiceTests.swift`, `Tests/AISwitchTests/HarnessModelTests.swift`

**Interfaces:**
- Consumes: Tasks 1–7.
- Produces:
  - `public struct HarnessCheckResult: Sendable { verdicts: [CopyVerdict]; baselineItems: [BaselineItem]; baselineFindings: [BaselineFinding]; flags: [BaselineFlag]; peer: HarnessReport?; checkedAt: Date; problems: [String] }`
  - `public actor HarnessService { init(catalogue: HarnessCatalogue, home: URL, path: String, dataDirectory: URL, signatures: SignatureReader, online: OnlineVerifier?); func check() async -> HarnessCheckResult }`. Online checks are on only when `online != nil`.
  - `AppModel`:
    - `@Published private(set) var harness: HarnessCheckResult?`
    - `@Published private(set) var harnessChecking = false`
    - `func checkHarnesses()`
    - `var harnessAttention: HarnessAttention?`
    - `enum HarnessAttention { case failed(count: Int), shadowed(count: Int), baselineChanged(count: Int), looksRisky(count: Int) }`
    - `static func harnessOverviewLine(_ a: HarnessAttention) -> String`
  - `WorkspaceSection.harnesses = "Harnesses"`, symbol `"checkmark.shield"`, Advanced only.

- [ ] **Step 1: Write the failing tests.**
  - `testCheckWritesRecordsBaselineAndReport`: a fixture home; all three files exist afterwards. The report file contains no fixture skill text.
  - `testCheckCreatesNoOperationRecord`: the journal is unchanged.
  - `testOfflineByDefaultMakesNoRequest`: a stub session counts 0 requests when `harnessOnlineChecks` is false.
  - `testStandardShowsNoHarnessSection`: `Perspective.standard.sections` doesn't contain `.harnesses`.
  - `testAdvancedSectionsIncludeHarnesses`. Update any test asserting five sections to six.
  - `testOverviewLineOnlyWhenAttention`: nil keeps `nextStep == .nothingPending`.
  - `testNotificationOncePerNewFailedCopy`: two checks with the same failed copy produce one post. The gate requires `automaticMonitoring`, `notificationsEnabled` and `canDeliver`, mirroring `notifyExposureChanges`.
  - `testExportHasCountsNotText`.
- [ ] **Step 2:** Run `swift test --filter "HarnessServiceTests|HarnessModelTests"`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Schedule:** a `Task` loop started where monitoring starts (respecting `automaticMonitoring: false` in tests). It checks at launch, then every 6 h, and cancels on quit.
  - **Notifications:** "Notified" ids persist in UserDefaults `harnessNotifiedFailures` (resolved path plus sha256).
  - **Diagnostic export:** gains a `harnesses` object with copy counts per level and finding-kind counts only.
- [ ] **Step 4:** Run the tests. Expected: PASS. Then run the full `swift test`. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(harness): service, schedule, notification and Overview attention`.

### Task 9: The Harnesses section, menu line, and documents

**Files:**
- Create: `Sources/AISwitch/HarnessViews.swift`
- Modify: `Sources/AISwitch/WorkspaceView.swift` (`:69-73` routing; `:155-161` subtitle "See which coding agents are on this Mac, whether each matches its publisher, and what changed in their skills and agents.")
- Modify: `Sources/AISwitch/WorkloadViews.swift` (Overview attention line), and the menu view in `AISwitchApp.swift`.
- Modify: `Sources/AISwitch/AppSettingsView.swift` (the online-checks toggle with the disclosure list).
- Modify: `DESIGN.md`, `CHANGELOG.md` (Unreleased), `DECISIONS.md` (the amendment), `CLAUDE.md` and `AGENTS.md` (architecture and rules lines for `Harness/`).
- Test: `Tests/AISwitchTests/HarnessViewTests.swift`

**Interfaces:**
- Consumes: the `AppModel` harness state and `checkHarnesses()` (Task 8); `HarnessEvidence.fixSteps` and `BaselineFindings.diff`.

- [ ] **Step 1: Write the failing tests.** They are presentation-model tests in the style of `WorkspacePresentationTests`.
  - `testLevelLabels`: exactly "Verified by publisher", "Unchanged since first seen", "Unverified" and "Failed".
  - `testCopyRowsGroupedByHarnessInPathOrder`.
  - `testPeerShownAsAlsoChecked`.
  - `testDisclosureShownBeforeEnablingOnline`.
  - `testNoCopyContainsSafe`: scan every static string in `HarnessViews`.
- [ ] **Step 2:** Run `swift test --filter HarnessViewTests`. Expected: FAIL.
- [ ] **Step 3: Implement the section's three parts** from the spec: Copies, Skills & agents (diff via `DisclosureGroup`), and Status (last check, Check Now, schedule text, online toggle, Reset Records with confirmation). Follow DESIGN.md: `SplitActions` and `disabled(because:)`, and Unknown wording. The Overview line and menu line use `AppModel.harnessOverviewLine`.
- [ ] **Step 4: Update the documents.**
  - **DECISIONS.md amendment**, dated 2026-11-09, owner-approved spec. It covers:
    - the widened scope;
    - the new app data files;
    - the opt-in network check;
    - the schedule only while open.

    It states that "no always-on helper" stands and that this ships after the preview.
  - **CHANGELOG.md:** one bullet per user-visible piece.
- [ ] **Step 5:** Run the full `swift test`, then `./build.sh --no-install`. Expected: all pass, and the package is verified.
- [ ] **Step 6: Capture the section** at 840 and 1060 pt in both themes with the scratchpad capture harness (not committed). Check the screen lock first.
- [ ] **Step 7:** Commit: `feat(harness): Harnesses section, Overview and menu lines, docs`.
