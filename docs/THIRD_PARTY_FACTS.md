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

## Route settings (local-inference routing)

Read 2026-11-22 from Anthropic's Claude Code documentation:
- `env` is an ordinary key in a settings file and follows the settings levels (code.claude.com/docs/en/settings, "Settings files and precedence"); `ANTHROPIC_BASE_URL` "Override[s] the API endpoint to route requests through a proxy or gateway" (code.claude.com/docs/en/env-vars). Together: the catalogue key `env.ANTHROPIC_BASE_URL`.
- The user settings file is `~/.claude/settings.json`; project (`.claude/settings.json`) and project-local (`.claude/settings.local.json`) files sit above it and are not read (same page).
- The file-based managed settings path on macOS is `/Library/Application Support/ClaudeCode/managed-settings.json` (code.claude.com/docs/en/managed-settings and /admin-setup). Managed settings can also come from `managed-settings.d/*.json` drop-ins, an MDM profile (`com.anthropic.claudecode`) or the claude.ai console; none of these is read, and the blind-spot caption covers them.

Guidance example value: Ollama's API introduction (docs.ollama.com/api/introduction, read 2026-11-22) gives `http://localhost:11434` as the local "Anthropic client base URL". Ollama's own `ollama launch claude` is listed in its quickstart (docs.ollama.com/quickstart); what it changes on disk is not verified, so the guidance names it without describing it.

Codex is not catalogued for routing: its provider URL sits in a named provider's TOML table, which one key path can't express (routing spec D5).

## Local model servers

Ollama, from its FAQ (docs.ollama.com/faq, read 2026-11-22): "Ollama binds 127.0.0.1 port 11434 by default", changed with `OLLAMA_HOST`; models are stored in `~/.ollama/models` on macOS, moved with `OLLAMA_MODELS` (a moved folder is not detected). The manifest and config-blob layout and the `remote_host` field of cloud models were observed on the owner's Mac on 2026-11-21 (Ollama 0.40.16; `kimi-k2.6:cloud`). The process name `ollama` and the runner layout come from the live probe in `docs/VALIDATION.md` (2026-11-22). LM Studio and `mlx_lm.server` are not recognized until evidence from a Mac running them exists.

## Account cache (harness accounts)

Claude Code's cache format is internal and undocumented, so the source is an observation record, not vendor documentation. On the owner's Mac on 2026-11-21 (Claude Code 2.1.319, key names and types only; no values read):
- `~/.claude.json` (mode 0600) holds `oauthAccount` with `seatTier`, `billingType`, `organizationType`, `userRateLimitTier`, `organizationRateLimitTier` (strings), `subscriptionCreatedAt` (ISO 8601 string with fractional seconds), `hasExtraUsageEnabled` (bool), `profileFetchedAt` (13-digit integer: milliseconds) and `accountUuid`.
- `cachedUsageUtilization` holds `fetchedAtMs` (13-digit integer), `accountUuid`, and `utilization.five_hour` / `utilization.seven_day`, each with `utilization` (integer, observed 0 to 100) and `resets_at` (ISO 8601 with microseconds and a numeric offset).
- The file records no writer version, so each group is shape-checked instead (accounts spec D4, D11).

Display names for string values: none sourced yet. Every plan, billing and tier string reads "Unrecognized value" until a value's meaning has a source here (accounts spec D9, owner gate 4). Codex is believed to keep its plan in `~/.codex/auth.json`, a credential file, and reads "not readable"; no other Codex file has been checked (owner gate 2).

## Not established

- qoder's executable name, `qodercli`, is unconfirmed. It has no official source, so its copies stay Unverified.
- The redirect hosts follow each service's documented download behaviour. If a host is wrong, the online check stops, and the copy keeps its offline level.
