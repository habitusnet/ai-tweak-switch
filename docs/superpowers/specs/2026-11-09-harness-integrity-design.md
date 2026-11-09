# Harness integrity and the skills baseline (design, 9 Nov 2026)

Status: **approved by the owner, 9 Nov 2026.** Post-preview work: the preview's feature freeze (DECISIONS.md, 2026-10-30) stands until build 14 ships, and nothing here is built before then. Adopting it needs a DECISIONS.md amendment (see "Decisions this changes").

A sibling design for SonoYa (`eth-sonoya`, an addendum to `docs/design/standalone-harness-manager.md`) describes the same checks in Python. The two products are independent: AI Switch may ship to a different audience than SonoYa, or alone. Neither needs the other, and neither needs Agent Orchestrator.

## Why

Coding-agent harnesses (Claude Code, Codex, Gemini CLI, OpenCode and others) run with the user's files, keys and shell. There have been attacks that run a tampered build of a harness, for a long time or for a single one-off run, to plant malicious code. Nothing on a typical Mac says whether the `claude` that runs is the one its publisher released. The same holds for the text that steers a harness: skills, agents, commands, hooks and MCP server entries change silently, get installed twice from different places, and can carry prompt injections.

AI Switch already watches AI on the Mac (Siri, Apple Intelligence, local models) with read-only, uncertainty-preserving readings. This extends that to the coding agents.

## Goals (this release)

1. **Harness inventory.** For each catalogued harness: every copy AI Switch can find, where it is, its version (read statically), and how it seems to have been installed.
2. **Integrity against the official source.** For each copy, evidence that it is what its publisher released, judged against that publisher's own proof, not against what the user approved earlier.
3. **The skills baseline.** A managed copy of the text of every skill, agent, command, hook and MCP server entry the harnesses load. The copy is a baseline for change management; the harnesses keep using their own files.
4. **Findings, with fix steps.** Each failed or uncertain check is reported in a plain sentence with how sure it is and the steps to fix it.
5. **A shared, versioned report format** that SonoYa can also write and read (see "Coexistence").

Checks run **on demand** (a Check Now button) and **on a schedule while AI Switch is open**.

## Non-goals (this release)

- **The launcher.** Checking each harness at the moment it starts, which is the only way to stop a one-off tampered run before it runs. Planned for a later release.
- **Quota reading and local-inference routing.** Asking Claude Code and Codex how much of their usage window is left, and pointing harnesses at Ollama or MLX. Planned for the next release.
- **Installing, updating, reinstalling, removing or downgrading a harness**, or editing its settings.
- **Editing, quarantining, disabling or pushing out a skill or agent.** A later release may push an approved copy back out; not this one.
- **A background helper** that runs while AI Switch is closed.

## Anti-goals (a failure even if it works)

- Saying a harness is "safe" or "OK". The best verdict is **Verified by publisher**, which states what was checked.
- Running a program it found, including `--version`. A program with a harness's name can do anything when run.
- Opening a credential store, querying the keychain, or reading a secret value from a settings file.
- Sending skill text, settings or file paths anywhere. Skill text never reaches the journal or the diagnostic export, the same rule that already holds for prompts.
- Contacting the network without the user turning it on.
- Depending on SonoYa or Agent Orchestrator at runtime.

## Constraints carried over from AI Switch

- `CommandRunner` stays the only subprocess path, with fixed tool paths (e.g. `/usr/bin/codesign`) and bounded output. Prefer the Security framework (`SecStaticCode`) over a subprocess where it gives the same answer.
- No admin path, no arbitrary shell executor.
- Unknown stays Unknown; "requested" is not "proven".
- App data uses `AppDataFile` (atomic, owner-only, fail-closed) next to the journal.
- A check creates no `OperationRecord`: it changes nothing on the system.
- Every new capability is listed in `Capabilities` and labelled **Observation**.

## How it works

### The harness catalogue

A pinned, versioned data file in the app bundle (like `Resources/Models.json`). It covers the 13 harnesses SonoYa catalogues, which include the 12 that Agent Orchestrator also covers. For each harness it lists:

- **Id and label.**
- **Executable names.**
- **Known install places.** These include:
  - Homebrew prefixes;
  - the npm global prefix;
  - `/Applications`;
  - the vendor's native installer folder;
  - version-manager shims;
  - Agent Orchestrator's managed-install folder;
  - the caches that one-off runners use: `~/.npm/_npx`, bunx and uvx.
- **Official sources, one entry per install method:**
  - an npm package name;
  - a Homebrew cask or formula name;
  - a GitHub release repository;
  - the vendor's own download location.
- **Expected publisher proof.** Where the vendor signs, this is the Apple Developer team identifier. It also names the checksum or attestation the vendor publishes, if any.
- **Skills and extension sources.** The folders and files where this harness keeps its skills, agents, commands, hooks and MCP entries.

Facts restated from Agent Orchestrator (Apache-2.0, `OrchestratorInc/agent-orchestrator` @ `6f4f9415`) cite that commit, as SonoYa's catalogue already does for its source. Copied tables, if any, carry the licence and a NOTICE.

### Finding copies

The search reads files and file metadata only. It covers:

- every catalogued executable name on the app's `PATH` and in the known install places, in PATH order;
- for each copy, both its original place and the place it resolves to.

The copy that comes first on the PATH is labelled "first on AI Switch's PATH", not "what your shell runs": aliases, shell functions and project environments can differ.

The search is bounded. It takes absolute directories only, a fixed number of entries and links, and regular files only, and it skips network mounts.

**Versions** are read statically, never by running the program. The sources are a `package.json` beside an npm launcher or an app bundle's `Info.plist`. When neither exists, the version is `unknown`.

**Install method** is an inference from the place the copy lives, and is labelled as one.

**Traces of one-off runs.** A harness package found in a one-off runner's cache (npx, bunx, uvx) is listed as one. That reveals one-off runs after the fact; stopping them before they run is the launcher's job.

### Integrity: evidence levels

Each copy gets exactly one level, with the evidence behind it:

| Level | Meaning | Examples of evidence |
|---|---|---|
| **Verified by publisher** | The bytes match the publisher's own proof for this exact version | Apple signature valid (`--strict`) with the catalogue's expected team ID (owner's ruling, 9 Nov: signature and team are enough; notarization, when online checks are on, is added to the evidence); or the files of an npm install match the registry's published integrity for that version (plus its provenance attestation where published); or a release asset matches the vendor's published checksum/attestation |
| **Unchanged since first seen** | No official proof could be checked, but the file's SHA-256 matches what AI Switch recorded the first time it saw this copy at this version | A script launcher with no signature, network checks off |
| **Unverified** | No official proof exists or could be checked, and no earlier record | A harness whose vendor publishes no checksum, first sighting |
| **Failed** | Evidence contradicts the publisher | Invalid signature; valid signature from another team; contents differ from the registry's integrity; the file changed while the reported version stayed the same |

Each copy also gets three further findings, separate from its level:

- **Shadowing.** Two or more copies of one harness, where the first on the PATH has a weaker level than a later one.
- **Silent update.** The version changed since the last check, and no install method AI Switch can see accounts for it.
- **Unexpected place.** The copy lives outside every known install place for that harness.

**Offline and online parts:**
- Offline, with nothing contacting the network: the Apple signature and team check, and "unchanged since first seen". These run by default. Nothing in the default setting asks Apple about notarization, because a Gatekeeper lookup sends the binary's hash to Apple.
- Online, behind one opt-in setting:
  - comparing a copy against the npm registry, GitHub release checksums or attestations, or a vendor checksum;
  - Apple's notarization lookup.
- Turning the online check on lists the hosts it will contact and what they will see. That is a package name and version, or a binary's hash for Apple, never a path or file contents.
- **Redirects:** each official source has a fixed list of hosts it may redirect to, for example GitHub's asset host or ghcr.io for Homebrew. Those hosts are named in the disclosure, and a redirect anywhere else stops the check.
- **What gets compared:**
  - The check prefers published checksum and attestation files.
  - For npm, it downloads the version's tarball within a size bound and compares the installed package tree file by file. The registry's integrity value covers the tarball, not the installed folder.
  - Above the bound, the copy stays at its offline level and the reason is shown.
- The online check is tested with no network.

**Records:** the record of first-seen hashes is app data (`harness-records.json`, `AppDataFile`). Resetting it is an explicit action.

### Fix steps

Every finding carries fix steps written from the catalogue, never a button that changes anything. For example:

- **Failed signature:** "Remove this copy at `~/…/claude` and reinstall Claude Code from its official source, \<the catalogue's official install method\>. Until then, don't run it."
- **Shadowing:** "The `codex` your PATH finds first is an unverified copy in `~/.local/bin`. The verified copy is in the Homebrew prefix. Remove the first one, or put the Homebrew prefix earlier in your PATH."
- **Unverified:** what proof is missing, and that turning on online checks may settle it.

### The skills baseline

For each catalogued harness, AI Switch reads that harness's sources at user scope. Agent Orchestrator writes hooks into some harnesses' settings; those hooks are captured like any other. The sources are:

- skills, agents and commands;
- hooks in settings files;
- MCP server entries;
- the skills, agents and commands inside installed plugins.

For each one, it stores:

- **A text copy** of the file. Files are bounded in size, and only these types are copied: `.md`, `.json`, `.toml`, `.yaml`, `.yml` and `.txt`.
- **A SHA-256** of the copy.
- **Its place**, as a redacted label.
- **Which harness and kind** it belongs to.
- **First seen, last changed, and a short history of earlier copies.**

**What a captured item is:**
- **A skill or plugin skill** is every text file in its folder, scripts included (`.sh`, `.py`, `.js` and so on), bounded in count and size. A script inside a skill can do more harm than its `SKILL.md`.
- **An agent or command** is its file.
- **Settings files that hold hooks or MCP entries** (`~/.claude.json`, Codex `config.toml`, Gemini `settings.json` and others) are never copied whole: they can hold API keys and account data. The tool parses the file and keeps only the hook and MCP entries, redacted as below. Every other key is ignored, and its value is never stored.

**Symlinks:** skills are often installed as symlinks.
- The baseline follows them, with a fixed depth and a guard against loops.
- It records both the link's place and its target's place.
- A link that points outside the user's home folder is listed and flagged, not read.

**MCP entries and hooks are captured without secrets:**
- Environment values, header values, and the userinfo and query parts of URLs are replaced by a fixed marker before anything is stored.
- Variable names stay, so a finding can say "an API key variable is set".

**Baseline findings:**
- **Changed since last check:** shows a text diff of the stored copies.
- **New, and removed.**
- **Duplicate:** the same content in several places.
- **Same name, different content:** a skill or agent with one name that has different text in different places.
- **Looks risky:** pattern matches, each one naming the line and the rule that fired. A flag means "worth reading", never a verdict. The rules look for:
  - invisible or direction-changing Unicode;
  - instructions to ignore earlier or system instructions;
  - piping a download into a shell;
  - reading `~/.ssh`, keychains or credential files;
  - sending data to a URL;
  - long encoded blobs;
  - hooks that run a command;
  - MCP servers launched from an unpinned package (`npx pkg` without a version).

**Storage:**
- **Where:** an owner-only folder next to the journal (`harness-baseline/`).
- **What leaves it:** the text never appears in the journal, logs or the diagnostic export. The export may include counts and levels.

**Scope:**
- This release reads user scope only.
- Project folders the user adds explicitly come later. When they do, each is its own keyed baseline, so switching projects never reads as "new" or "removed".

### Where it appears

**Advanced view: a new Harnesses section.** It has three parts:
1. **Copies:** one row per copy, grouped by harness. The columns are place, version, install method, evidence level, and findings.
2. **Skills & agents:** the baseline, grouped by harness, with the change, duplicate and risk findings.
3. **Status:** when the last check ran, Check Now, the schedule, the online-checks setting, and Reset records.

**Standard view:**
- There is no new section.
- Overview gets one line when any copy is **Failed** or shadowed, or when a baselined item changed or newly looks risky. The line links to the details.
- When nothing needs attention, Overview stays calm, as it does since PR #18.

**Menu bar:**
- A failed harness check uses the same line Overview shows.

The copy follows DESIGN.md. It doesn't claim more than was checked: it says "Verified by publisher (Apple signature, team …)", never "safe".

### The schedule

- The check runs while AI Switch is open: at launch, then every few hours. The interval is the builder's call, with daily as the floor.
- It never runs while the user isn't using AI Switch, which keeps the "no always-on helper" decision.

## Coexistence

### Shared format

Two independent engines write one shared, versioned format. AI Switch's engine is in Swift and SonoYa's is in Python. The format has two contracts, and each repo carries its own copy of their definition:

- **`HarnessIntegrity/v1`:** the copies, their levels and evidence, and the findings, all as labels.
- **`ExtensionBaseline/v1`:** item metadata, hashes and findings. Never the text.

The rules:
- **Versioning:** a change to either contract bumps its version, and each tool reads the versions it knows.
- **Who writes what:** AI Switch writes only its own report file, and reads SonoYa's if it exists. SonoYa does the same in reverse.
- **Where:**
  - AI Switch writes `~/Library/Application Support/AI Switch/harness-report.json`.
  - SonoYa writes `~/Library/Application Support/SonoYa/harness-report.json` on macOS.
- **Who defines it:** the contract text and a JSON Schema live in `docs/contracts/` in each repo, as byte-identical copies.
  - Whichever product implements first writes the canonical text, and the other copies it.
  - A test in each repo checks that the schema's hash matches the version it claims, so the two cannot drift silently.
- **Another tool's report is information, never evidence.** It is shown as "SonoYa also checked this: \<level\>". It never raises AI Switch's own verdict, because a tampered report file could lie.

### Agent Orchestrator

- It is not required. When it is present, its managed-install folder is a known install place, and the copies there are checked like any other.
- Its launcher takes precedence over the PATH. AI Switch notes that Agent Orchestrator runs its own copy.
- AI Switch reads nothing from Agent Orchestrator's database or daemon.

### Local AI and Siri

AI Switch's existing features are unchanged:
- Siri;
- the exposure map;
- local MLX models.

The next release's local-inference routing will build on the Local AI section.

## Decisions this changes

A DECISIONS.md amendment, dated when the owner accepts it, covering:
- The product's scope widens to coding-agent harnesses.
- New app data files are added.
- An opt-in network check is added.
- The schedule runs only while the app is open.

The "no always-on helper" decision stands.

## Calls made after review (owner to check)

These came from the builder check and were settled by Claude, not the owner:
- **Settings files:** only hook and MCP entries are kept from them.
- **Skill contents:** a skill is every text file in its folder.
- **Symlinks:** followed, within bounds.
- **Redirects:** each source has its own list of allowed redirect hosts.
- **npm:** the tarball is compared within a size bound.
- **Report location:** fixed paths for each tool's report.
- **Contract copies:** the contract is copied byte for byte into each repo, with a hash test.
- **Catalogue coverage:** all 13 harnesses are catalogued. Publisher proof is researched first for Claude Code, Codex, Gemini CLI, OpenCode and GitHub Copilot; the rest show Unverified until their entries gain proof.
- **Notifications:** a scheduled check posts a macOS notification only for a newly **Failed** copy, through the existing warnings setting, once per finding.
- **Silent update:** a version change counts as accounted for when the install method's own record changed with it. Examples are a Homebrew receipt, an npm package folder's metadata, or a native installer's versions folder. Which records to read per method is the builder's call.

## Left to the builder

- Module boundaries. A suggestion: a new `HarnessIntegrity` area in AISwitchCore, plus views in AISwitch.
- How each evidence check is implemented.
- Exact size and count bounds.
- The schedule interval.
- The risk-rule list beyond the classes above.
- How much history to keep.
- The layout within DESIGN.md.
- Test fixtures. Tests use a fake filesystem root and recorded registry answers, and nothing in the test suite touches the network or the real home folder.
