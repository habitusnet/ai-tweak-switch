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

## Agent commands (Apps screen)

The Apps screen shows a catalogued command (`commands` in `Harnesses.json`) only with an `https` source and the date it was read; AI Switch copies it and never runs it.
- Claude Code, `ollama launch claude`: listed in Ollama's quickstart (`https://docs.ollama.com/quickstart`, read 2026-11-22, the same reading as "Route settings" above). What it changes on disk is not verified.
- Kept as unsourced candidates, so never shown, until a source is read and recorded here: Claude Code's in-agent `/usage`, `ollama launch codex` and `ollama launch opencode`. No source could be read for them in the 2026-11-29 build (no network access).

## Local model servers

Ollama, from its FAQ (docs.ollama.com/faq, read 2026-11-22): "Ollama binds 127.0.0.1 port 11434 by default", changed with `OLLAMA_HOST`; models are stored in `~/.ollama/models` on macOS, moved with `OLLAMA_MODELS` (a moved folder is not detected). The manifest and config-blob layout and the `remote_host` field of cloud models were observed on the owner's Mac on 2026-11-21 (Ollama 0.40.16; `kimi-k2.6:cloud`). The process name `ollama` and the runner layout come from the live probe in `docs/VALIDATION.md` (2026-11-22).

Server APIs (`apis` in `Harnesses.json`, used only by routing control to match a harness's `api`): Ollama's Anthropic base URL is in its API introduction (above); its OpenAI compatibility is documented at docs.ollama.com/api/openai-compatibility (cited, not re-read on 2026-11-29).

LM Studio and `mlx_lm.server` are catalogued with `"documentationOnly": true` (owner decision 2026-11-29, item 8) and every place that names them says "from documentation, not yet checked on this Mac". The pages below were read on 2026-11-29.
- LM Studio: lmstudio.ai/docs/developer/core/server (read 2026-11-29) lists OpenAI-compatible and Anthropic-compatible endpoints, started from the Developer tab or `lms server start`. lmstudio.ai/docs/developer/anthropic-compat (read 2026-11-29) documents `POST /v1/messages`, uses port 1234 in its examples, and shows Claude Code with `ANTHROPIC_BASE_URL=http://localhost:1234` plus `ANTHROPIC_AUTH_TOKEN=lmstudio` (routing control sets only the base URL; a server with Require Authentication on also needs a token, which AI Switch never writes); downloaded models live in `~/.lmstudio/models` (lmstudio.ai/docs/app/advanced/import-model), shown as text and not read. The process name `LM Studio` is the app bundle's executable name; which LM Studio process holds the listening socket (the app, a helper, or a headless daemon) is **not established**.
- `mlx_lm.server`: github.com/ml-explore/mlx-lm/blob/main/mlx_lm/SERVER.md (read 2026-11-29): "a text generation server on port `8080` of the `localhost`", an API "intended to be similar to the OpenAI chat API" (`/v1/chat/completions`, `/v1/models`), and "not recommended for production as it only implements basic security checks". It runs inside the Python interpreter, so its executable name is the interpreter's; AI Switch never reads process arguments, so it is catalogued with no process names and is never listed as listening.

## Account cache (harness accounts)

Claude Code's cache format is internal and undocumented, so the source is an observation record, not vendor documentation. On the owner's Mac on 2026-11-21 (Claude Code 2.1.319, key names and types only; no values read):
- `~/.claude.json` (mode 0600) holds `oauthAccount` with `seatTier`, `billingType`, `organizationType`, `userRateLimitTier`, `organizationRateLimitTier` (strings), `subscriptionCreatedAt` (ISO 8601 string with fractional seconds), `hasExtraUsageEnabled` (bool), `profileFetchedAt` (13-digit integer: milliseconds) and `accountUuid`.
- `cachedUsageUtilization` holds `fetchedAtMs` (13-digit integer), `accountUuid`, and `utilization.five_hour` / `utilization.seven_day`, each with `utilization` (integer, observed 0 to 100) and `resets_at` (ISO 8601 with microseconds and a numeric offset).
- The file records no writer version, so each group is shape-checked instead (accounts spec D4, D11).

Display names for string values: none sourced yet. Every plan, billing and tier string reads "Unrecognized value" until a value's meaning has a source here (accounts spec D9, owner gate 4). Codex is believed to keep its plan in `~/.codex/auth.json`, a credential file, and reads "not readable"; no other Codex file has been checked (owner gate 2).

## When harness items act

`HarnessActivation` gives each item one activation from its own captured text. Each rule below was checked against the publisher's documentation on 2026-11-23; a place or shape the documentation doesn't describe reads Unknown. URLs that redirected are given at the address that served the page.

| Harness | Item | Activation | Source and what it says |
| --- | --- | --- | --- |
| claude-code | `~/.claude/CLAUDE.md` | Always in context | code.claude.com/docs/en/memory: CLAUDE.md files are "loaded at launch"; the user file applies to all projects. |
| codex-cli | `~/.codex/AGENTS.md` | Always in context | learn.chatgpt.com/docs/agent-configuration/agents-md: "Codex builds an instruction chain when it starts (once per run…)", global file included. |
| opencode | `~/.config/opencode/AGENTS.md` | Always in context | opencode.ai/docs/rules: initial instructions include "Global and project AGENTS.md files". |
| claude-code | hook event in `~/.claude/settings.json` or a plugin's `hooks/hooks.json` | On events (that event) | code.claude.com/docs/en/hooks: hooks "execute automatically at specific points in Claude Code's lifecycle", keyed by event under `hooks`; code.claude.com/docs/en/plugins/components, "When plugin hooks fire": registered when the session loads the plugin, they "fire on their events from then on". A `hooks.json` without the top-level `hooks` wrapper "fails to load" (plugins manifest reference), so it gives no entries. |
| claude-code | hooks in `~/.claude.json` | Unknown | Not a documented hooks location. |
| codex-cli | hook event in `~/.codex/hooks.json` or `[hooks.<event>]` / `[[hooks.<event>]]` in `config.toml` | On events, once you trust it (that event) | learn.chatgpt.com/docs/hooks: both places; hooks "enabled by default". Caveat: "Non-managed hooks must be reviewed and trusted before they run" (one trust per hook hash in `/hooks`), which the captured text doesn't show. |
| opencode | hooks | Unknown | opencode.ai/docs/mcp-servers and /config describe no `hooks` key; opencode's plugins are code, not captured. |
| claude-code | MCP server in `~/.claude.json` `mcpServers` (user scope) | When the agent starts | code.claude.com/docs/en/mcp: user scope "available across all projects", stored in `~/.claude.json`; servers have a startup timeout (`MCP_TIMEOUT`). Caveat: a remote server with a cached tool list "connects the first time Claude calls one of the server's tools". |
| claude-code | MCP server in `~/.claude.json` `projects.<path>.mcpServers` (local scope) | When the agent starts in that project | Same page: "A local-scoped server loads only in the project where you added it", stored "under that project's path". |
| claude-code | MCP server in a plugin's `.mcp.json` `mcpServers` | When the agent starts | Same page: "At session startup, Claude Code connects the servers for enabled plugins automatically." The plugins components page allows omitting the `mcpServers` wrapper; such a file is not captured today (see Not established). |
| claude-code | `mcpServers` in `~/.claude/settings.json` | Unknown | code.claude.com/docs/en/settings: MCP configurations live in `~/.claude.json`; settings files are not listed as an MCP place. |
| codex-cli | `[mcp_servers.<name>]` in `config.toml` | When the agent starts; Unknown with `enabled = false` | learn.chatgpt.com/docs/extend/mcp.md and learn.chatgpt.com/docs/config-file/config-reference: one table per server; `startup_timeout_sec`, and "required = true" makes "startup fail" if the server can't initialize. |
| opencode | `mcp.servers.<name>` | When the agent starts; Unknown with `disabled: true` | opencode.ai/docs/mcp-servers: "Servers connect automatically"; "Use `disabled` … to keep one configured without connecting it". Names directly under `mcp` ("V2 does not place server names directly under `mcp`") read Unknown. |
| claude-code | skill (`SKILL.md`) and command file | `disable-model-invocation: true` → When you call it; `user-invocable: false` → When the model picks it; neither → When you or the model call it; both, or a value that isn't `true`/`false` (after quotes and a ` #` comment are removed) → Unknown | code.claude.com/docs/en/skills: "By default, both you and Claude can invoke any skill"; the two fields as quoted; a command file "accepts the same fields except `name` and `paths`". |
| claude-code | agent | When the model starts it | code.claude.com/docs/en/sub-agents: "Claude automatically delegates tasks based on … the `description` field". Naming or @-mentioning one still goes through Claude, "which writes the subagent's task prompt". Running one as the whole session (`claude --agent`) is not shown. |
| opencode | agent | `mode: subagent` → When the model starts it; otherwise Unknown | opencode.ai/docs/agents: a subagent "Runs only in a child session through the `subagent` tool", the description shown "to the model choosing which agent to launch"; `mode` defaults to `primary` ("Runs as the main agent for a session"). |
| codex-cli | skill | When you or the model call it; When you call it with `allow_implicit_invocation: false` under `policy:` in `agents/openai.yaml` (elsewhere in the file it is ignored; a non-boolean value reads Unknown) | learn.chatgpt.com/docs/build-skills: run `/skills` or type `$` to mention one, and Codex "can choose a skill when your task matches the skill `description`"; `policy.allow_implicit_invocation` (default `true`). **Corrects the plan's "When the model picks it".** |
| codex-cli | prompt in `~/.codex/prompts` | Unknown (listed for review, not claimed callable) | learn.chatgpt.com/docs/custom-prompts: "Custom prompts require explicit invocation" (`/prompts:<name>`); the page marks them deprecated. A Codex maintainer wrote they "have been removed completely starting in 0.117.0" (github.com/openai/codex/issues/15941). |
| opencode | command | When you call it | opencode.ai/docs/commands: run from the TUI as `/<name>`; the page describes no way for the model to run one. |
| any | a server under another harness's key (`mcpServers` outside Claude Code's `~/.claude.json` or plugin `.mcp.json`; `mcp` outside opencode) | Unknown | Each key is documented only by its own harness. A name listed under two keys in one file is one entry, the documented listing first. |
| any other harness or kind | — | Unknown | No rule. |
| any | an item of a Claude Code plugin that `enabledPlugins` turns off | "If turned on: …" with the rule above | The plugin's items load only when it is enabled (code.claude.com/docs/en/plugins); the trigger is kept with that condition. |

### Loaded into context

`HarnessImpact` estimates how much text each item adds (characters ÷ 4, shown with "≈") and when. Checked against the publisher's documentation on 2026-11-23; every kind and harness not listed here reads Unknown.

| Harness | Item | Loaded | Source and what it says |
| --- | --- | --- | --- |
| claude-code, codex-cli, opencode | user instruction file (rows above) | Every session, whole text | The "Always in context" rows above. |
| claude-code | skill (`SKILL.md`) and command file | Every session: `description` plus `when_to_use`, at most 1,536 characters; without a `description`, the body's first non-empty line. On use: the whole file. With `disable-model-invocation: true`, nothing every session. A value spanning several lines, an unclosed frontmatter block, or an Unknown activation (row above) reads Unknown. | code.claude.com/docs/en/skills: "In a regular session, skill descriptions are loaded into context so Claude knows what's available, but full skill content only loads when invoked."; "When you or Claude invoke a skill, the rendered `SKILL.md` content enters the conversation as a single message"; the invocation table: default and `user-invocable: false` → "Description in context, full skill loads when invoked", `disable-model-invocation: true` → "Description not in context, full skill loads when invoked"; `description`: "If omitted, uses the first non-empty line of the markdown content … the combined `description` and `when_to_use` text is truncated at 1,536 characters in the skill listing"; commands: "Custom commands have been merged into skills." Caveats: the cap is configurable (`skillListingMaxDescChars`), and when many skills overflow the listing budget ("1% of the model's context window") Claude Code "drops some descriptions", so the every-session figure is an upper estimate. The skill's name, always listed, is not counted. |
| claude-code | MCP server (rows above) | At agent start; weight Unknown | The tool lists a server gives are never read. |
| claude-code, codex-cli | hook (rows above) | On its events; weight Unknown | A hook runs a command; what it adds to context is not captured. |

## Not established

- qoder's executable name, `qodercli`, is unconfirmed. It has no official source, so its copies stay Unverified.
- The redirect hosts follow each service's documented download behaviour. If a host is wrong, the online check stops, and the copy keeps its offline level.
- A plugin `.mcp.json` that lists its servers at the top level, without the `mcpServers` wrapper, is valid for Claude Code (code.claude.com/docs/en/plugins/components, checked 2026-11-23) but the capture keeps only the `mcpServers`, `hooks` and `mcp` keys, so such a file is not captured and has no entries.
- Codex's skills page places user skills in `$HOME/.agents/skills`; the catalogue reads `~/.codex/skills`. Whether current Codex still reads that folder is not checked.
