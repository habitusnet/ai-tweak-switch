# HarnessIntegrity/v1

A report of the coding-agent harness copies one tool found on this Mac, how strongly each is shown to be what its publisher released, and what looked wrong. The schema is `HarnessIntegrity-v1.schema.json`. This copy is canonical: AI Switch implemented it first, and SonoYa carries a byte-identical copy.

## Who writes it and where

| Producer | Path |
|---|---|
| AI Switch | `~/Library/Application Support/AI Switch/harness-report.json` |
| SonoYa (macOS) | `~/Library/Application Support/SonoYa/harness-report.json` |

Each tool writes only its own file, owner-only (0600). A tool may read the other's file. It never writes there.

## What it holds

- **Labels only.**
  - Places are redacted (`~/…`, a Homebrew or `/Applications` path, or `elsewhere`).
  - Versions are parsed strings.
  - Evidence and findings are sentences or enumerations.
- **Never** an absolute path under the user's home folder, file contents, a secret, a prompt, or a username.
- **`level`** is one of four values:
  - `verifiedByPublisher`: the copy matches the publisher's own proof. Offline, that is a valid Apple signature from the team the catalogue expects. Online, it is registry integrity or a release checksum.
  - `unchangedSinceFirstSeen`: no publisher proof could be checked, but the hash matches the producer's first record of this copy at this version.
  - `unverified`: neither of the above.
  - `failed`: the evidence contradicts the publisher.
- **`baseline`** follows `ExtensionBaseline/v1`.

## Rules for readers

- **Information, never evidence.** Another tool's report is shown as "\<Producer\> also checked this: \<level\>". It never raises the reader's own verdict, because a tampered file could lie.
- **Unknown contracts.** A reader ignores a file whose `contract` it doesn't know. It treats anything it can't parse as absent.
- **Versioning.** Changing a field, a value set or a meaning is a new contract version. The schema's SHA-256 is pinned in each implementation's tests, so the copies can't drift silently.

## Not yet covered

Verifying Sigstore or GitHub attestations. Release checksum files only in v1.
