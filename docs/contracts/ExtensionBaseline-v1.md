# ExtensionBaseline/v1

Metadata, hashes and findings for the skills, agents, commands, hook entries and MCP entries a tool captured from the harnesses on this Mac. The schema is `ExtensionBaseline-v1.schema.json`, and it is embedded as the `baseline` member of a `HarnessIntegrity/v1` report. This copy is canonical: AI Switch implemented it first.

## What it holds

- **Items.** Each has:
  - `id`: harness, kind and place label;
  - harness, kind and name;
  - a redacted place label;
  - the SHA-256 over its files' hashes.
- **Findings.** A finding is one of these kinds:
  - `changed`;
  - `new`;
  - `removed`;
  - `duplicate`: the same content in several places;
  - `sameNameDifferentContent`;
  - `looksRisky`: a pattern rule matched, with `rule` and `line`. It means worth reading, never a verdict.

## What it never holds

The captured text. Each tool keeps its text copies in its own owner-only folder, and they never appear in a report. The tool removes secret values (environment values, header values, URL userinfo and queries, and strings shaped like credentials) before storing anything.

## Risk rule identifiers in v1

`invisible-unicode`, `ignore-instructions`, `pipe-to-shell`, `credential-read`, `send-to-url`, `encoded-blob`, `hook-runs-command`, `unpinned-mcp-package`.

The same reader rules as `HarnessIntegrity/v1` apply.
