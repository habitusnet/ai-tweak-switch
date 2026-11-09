# Sources for the harness catalogue

`Sources/AISwitchCore/Resources/Harnesses.json` records facts about third-party coding-agent harnesses. Each is restated in AI Switch's own format; no code or data table was copied. Where a fact came from:

## Harness ids

From SonoYa's `src/harness/packs/harness-registry/catalogue.yaml` (eth-sonoya @ 3aad10d, HarnessDiscovery/v1).

## Package names, casks, formulae, installer URLs and release repositories

From Agent Orchestrator, `OrchestratorInc/agent-orchestrator` @ 6f4f9415 (Apache-2.0), `backend/internal/service/systeminstall/agentplans.go`:
- the documentation URLs, lines 17-53;
- the install plans, lines 60-283.

Agent Orchestrator's managed-install root, `~/.ao/data/harnesses`, comes from `backend/internal/daemon/version_refresh.go:103-108` (`DataDir` plus `harnesses`).

## Developer team identifiers

Each was read with `codesign -dv --verbose=2` from a vendor-signed copy installed on the owner's Mac on 2026-11-09:

| Harness | Team | Signing authority | Copy read |
|---|---|---|---|
| claude-code | Q6L2SF6YDW | Developer ID Application: Anthropic PBC | native installer, 2.1.319 |
| codex-cli | 2DC432GLL2 | Developer ID Application: OpenAI OpCo, LLC | Homebrew cask, 0.167.0 |
| github-copilot | VEKTX9H2N7 | Developer ID Application: GitHub | Homebrew cask copilot-cli, 1.0.107 |
| antigravity | EQHXZ8M8AV | Developer ID Application: Google LLC | native installer, `~/.local/bin/agy` |
| grok-build | 5Y6N3AJ54S | Developer ID Application: X.AI Corporation | native download, 1.0.77 |
| opencode | 5NZ4Q7NXJ4 | Developer ID Application: Anomaly Innovations, Inc. | Homebrew opencode-v2, 2.2.6 |

Every other harness has `teamID: null`, for one of two reasons:
- No signed copy was available to read: cursor, hermes-agent, kiro and qoder.
- The harness ships as JavaScript or Python, with no Apple signature: gemini-cli, pi-coding-agent and mistral-vibe.

Readings from the owner's Mac, 2026-11-09, behind two catalogue choices:
- The Homebrew/core `opencode` bottle (`/opt/homebrew/Cellar/opencode/2.2.6/bin/opencode`) has an ad-hoc signature: `Signature=adhoc`, `TeamIdentifier=not set`. Its install receipt says `built_as_bottle`. A valid signature without a team therefore reads as "no publisher signature", never as a wrong team. Only the `opencode-v2` cask carries Anomaly's team.
- Hermes Agent's installer puts a 116-byte bash launcher at `~/.local/bin/hermes`. It ends `exec "$HOME/.hermes/hermes-agent/venv/bin/hermes" "$@"`, so that path is a native-installer place.

## Not established

- qoder's executable name, `qodercli`, is unconfirmed. It has no official source, so its copies stay Unverified.
- The redirect hosts follow each service's documented download behaviour. If a host is wrong, the online check stops, and the copy keeps its offline level.
