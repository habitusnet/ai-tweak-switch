# AI Switch

See which AI is switched on. AI Switch is a native macOS app that puts Apple Intelligence, Siri and outside AI providers on one map, shows what each can reach and what changed since you last looked, and, of your settings, changes only Siri, with a way to restore it. Advanced adds coding-agent checks, local MLX models, and asking AI helpers to quit (which can’t be undone). A toolman tool, published by Habitusnet Consulting AG.

> **Status: Technical Preview, not yet released.** No signed download is published yet. You can build it from source today. Packaged builds will require a Mac with Apple silicon running macOS 27.0 or later.

<!-- Screenshots: captured from a clean demo account, free of personal data. Added before the first release. -->

## What it does

**Standard view: Overview, Privacy, History**

- **Exposure map.** Shows which Apple AI features are on (Apple Intelligence, Siri, Siri AI enrollment, anything a configuration profile blocks), which outside AI providers are connected, such as the ChatGPT extension, and what Siri can reach.
- **What changed.** Lists every difference from the last time you reviewed, until you choose **Mark as Reviewed**.
- **Guided review.** Walks you through the AI settings macOS doesn't let apps read, and remembers your answers for the current macOS build.
- **Siri, with a way back.** Changing the Siri preference records the original value first, and History lets you restore it.

**Advanced view adds Discover, Local AI, and Harnesses**

- **AI helper processes.** Shows background AI helpers, their memory use, and memory pressure. It can ask allowlisted helpers to quit (SIGTERM, same user only). They may restart.
- **Local AI.** Download or import an MLX model, then load it, chat with it, stop it, and unload it. You can compare measured runs under matching conditions, and optionally keep the Mac awake while generating.
- **Harnesses.** Finds coding-agent tools on your Mac, such as Claude Code, Codex, and Gemini CLI, and checks how trustworthy each installed copy is. It also tracks what changed in their skills, agents, hooks, and MCP entries. It never runs these tools and never changes them.

A menu-bar companion and native Settings (`⌘,`) are always available.

## What it won't do

AI Switch is built to stay honest about what it can and can't know:

- **Unknown stays Unknown.** Most of what it reads comes from undocumented, read-only sources. When a reading isn't available, it says so instead of guessing Off.
- **No promised effects.** It makes no promises about speed or battery. Measured runs are observations, not guarantees.
- **No admin rights.** It has no administrator path, runs no arbitrary commands, and never deletes Apple's protected model files or a model you imported.
- **Nothing leaves the Mac.** There are no analytics and no automatic uploads. Network access happens only when you download a model, or turn on the optional online checks for harnesses, which name every host they contact before you do.
- **Your conversations stay yours.** Prompts and conversations stay in memory and are never written to History or diagnostic exports. They are saved only when you choose **Save Conversation**.

## Build from source

You need Xcode 27 (Swift 6.3 or newer) on a Mac with Apple silicon.

```sh
xcodebuild -downloadComponent MetalToolchain   # only if `xcrun metal` is missing
swift test
./build.sh --no-install
open "build/AI Switch.app"
```

`./build.sh` without `--no-install` also copies the app into `~/Applications`. It refuses to do this while AI Switch is running, so quit the app first. Local builds are ad-hoc signed.

### Optional model check

`scripts/smoke.sh` runs a real model through load, generate, cancel, and unload, using a separate test library. It never touches system settings or your history.

```sh
./scripts/smoke.sh --download             # about 148 MB
./scripts/smoke.sh --quality --download   # about 880 MB
```

## Your data

- History, the reviewed baseline, and your answers live in `~/Library/Application Support/AI Switch/`, readable only by you. Resolved history is removed after 30 days. Changes that still need a decision are kept.
- A pending Siri change is **not** undone automatically when you quit. Open History to restore it or keep it. Deleting the app doesn't restore preferences or remove model files.
- Before updating, stop any generation, check History, and quit. Keep the data folder when you replace the app. A history file that is incompatible or damaged is refused, never overwritten.
- Downloaded models are pinned to exact revisions and checked by hash. Imported model folders are never removed by the app.

## Documentation

- [Changelog](CHANGELOG.md)
- [Security](SECURITY.md)
- Project documents in [`docs/`](docs):
  - [accepted decisions](docs/DECISIONS.md)
  - [requirements](docs/PRD.md)
  - [design system](docs/DESIGN.md)
  - [exposure map](docs/EXPOSURE_MAP.md)
  - [implementation status](docs/IMPLEMENTATION_PLAN.md)
  - [validation evidence](docs/VALIDATION.md)
  - [release process](docs/RELEASING.md)
- Contributor guide: [`AGENTS.md`](AGENTS.md)

## License

The code is licensed under the [Apache License 2.0](LICENSE). The name **AI Switch** and its icon are not covered by the license; see [TRADEMARKS.md](TRADEMARKS.md). Official builds are published by Habitusnet Consulting AG.
