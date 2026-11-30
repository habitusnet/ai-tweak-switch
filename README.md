# AI Switch

See which AI is switched on. AI Switch is a native macOS app that puts Apple Intelligence, Siri and outside AI providers on one map, shows what each can reach and what changed since you last looked, and, of your settings, changes only Siri, with a way to restore it. Advanced adds coding-agent checks, local MLX models, and asking AI helpers to quit (which can’t be undone). A toolman tool, published by Habitusnet Consulting AG.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/shots/hero-dark.png">
  <img src="site/shots/hero-light.png" alt="AI Switch showing the Overview: which Apple AI features and outside providers are on, and what changed since the last review">
</picture>

> **Technical Preview 0.8.0 (build 21), 29 November 2026.** Needs a Mac with Apple silicon running macOS 27.0 or later. Tested only on macOS 27.2.1 on Apple silicon; see [what was tested](docs/VALIDATION.md).

**[Website](https://aiswitch.toolman.ch)** · **[Download](https://github.com/habitusnet/ai-tweak-switch/releases/latest)** · **[Changelog](CHANGELOG.md)** · **[Support](https://aiswitch.toolman.ch/support)**

## Install

**Download.** Get `AI.Switch-0.8.0.dmg` from the [latest release](https://github.com/habitusnet/ai-tweak-switch/releases/latest). It is signed with a Developer ID (Habitusnet Consulting AG, team B5A5D69S46) and notarized by Apple. Check the file before you open it:

```sh
shasum -a 256 ~/Downloads/AI.Switch-0.8.0.dmg
# c53c4acbab4247f8dc5449383c8f332548fe12b225271a764b0e43038d13711f
```

Open the DMG, drag **AI Switch** to Applications, and open it. The first time, macOS asks you to confirm opening an app downloaded from the internet.

**Homebrew.**

```sh
brew trust --cask habitusnet/tap/ai-switch   # Homebrew 7 and later ask you to trust a cask from a third-party tap first
brew install --cask habitusnet/tap/ai-switch
```

It installs the same signed, notarized DMG and checks the same SHA-256.

**Update.** From 0.8.0, AI Switch can update itself once you allow update checks in Settings › Updates; it asks before every install and waits while a change, download or generation is running. To update by hand instead (and from 0.7.0, which can't update itself): stop any generation in Local AI, open History and decide any pending change, quit, then replace the app (or run `brew upgrade --cask ai-switch`, which works whether or not you allow update checks; if the app has already updated itself, Homebrew may install the same version once more). Keep the data folder; your history, answers and models carry over.

**Remove.** Decide any pending Siri change in History first, because deleting the app doesn’t restore preferences. Turn off Launch at login if you turned it on, quit, and move the app to the Trash (or run `brew uninstall --cask ai-switch`). To remove its data too, delete `~/Library/Application Support/AI Switch/`, or use `brew uninstall --zap --cask ai-switch`, which moves that folder to the Trash.

## What it does

**Standard view: Overview, Privacy, History**

- **Exposure map.** Shows which Apple AI features are on (Apple Intelligence, Siri, Siri AI enrollment, anything a configuration profile blocks), which outside AI providers are connected, such as the ChatGPT extension, and what Siri can reach.
- **What changed.** Lists every difference from the last time you reviewed, until you choose **Mark as Reviewed**.
- **Guided review.** Walks you through the AI settings macOS doesn't let apps read, and remembers your answers for the current macOS build.
- **Siri, with a way back.** Changing the Siri preference records the original value first, and History lets you restore it.
- **Report.** Export Report… saves the settings map as Markdown or PDF for an IT admin, with every caveat and Unknown kept.
- **Updates.** Once you allow it, AI Switch checks aiswitch.toolman.ch for updates and asks before installing one.

**Advanced view adds Discover, Local AI, and Harnesses**

- **AI helper processes.** Shows background AI helpers, their memory use, and memory pressure. It can ask allowlisted helpers to quit (SIGTERM, same user only). They may restart.
- **Local AI.** Download or import an MLX model, then load it, chat with it, stop it, and unload it. You can compare measured runs under matching conditions, and optionally keep the Mac awake while generating.
- **Harnesses.** Finds coding-agent tools on your Mac, such as Claude Code, Codex, and Gemini CLI, and checks how trustworthy each installed copy is. It also tracks what changed in their skills, agents, hooks, and MCP entries. It never runs these tools.
- **Apps and oversight.** Lists the coding agents found on this Mac; turn on Oversee to keep an agent's endpoint, cached usage and check status current, and copy documented commands to run yourself.
- **Local routing.** Points Claude Code at a local model server AI Switch sees running (Ollama, LM Studio), changing only that one setting, recorded so it can be restored.
- **Several changes together.** Plan a Siri change, endpoint changes and helper termination, review them in order, and run them one at a time with each step recorded.

A menu-bar companion and native Settings (`⌘,`) are always available.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/shots/harnesses-dark.png">
  <img src="site/shots/harnesses-light.png" alt="The Harnesses section listing installed coding agents with the evidence for each copy">
</picture>

## What it won't do

AI Switch is built to stay honest about what it can and can't know:

- **Unknown stays Unknown.** Most of what it reads comes from undocumented, read-only sources. When a reading isn't available, it says so instead of guessing Off.
- **No promised effects.** It makes no promises about speed or battery. Measured runs are observations, not guarantees.
- **No admin rights.** It has no administrator path, runs no arbitrary commands, and never deletes Apple's protected model files or a model you imported.
- **Nothing leaves the Mac.** There are no analytics and no automatic uploads. Network access happens only when you download a model, check for updates after allowing it (the request carries AI Switch's version and no system profile), or turn on the optional online checks for harnesses, which name every host they contact before you do.
- **Your conversations stay yours.** Prompts and conversations stay in memory and are never written to History or diagnostic exports. They are saved only when you choose **Save Conversation**.

## Your data

- History, the reviewed baseline, and your answers live in `~/Library/Application Support/AI Switch/`, readable only by you. Resolved history is removed after 30 days. Changes that still need a decision are kept.
- A pending Siri change is **not** undone automatically when you quit. Open History to restore it or keep it.
- A history file that is incompatible or damaged is refused, never overwritten.
- Downloaded models are pinned to exact revisions and checked by hash. Imported model folders are never removed by the app.

## Known limitations

- Most readings come from undocumented, read-only macOS sources and can change with a macOS update. The readings haven't been rechecked on macOS 27.2, and the app says so.
- On macOS 27.2.1, macOS can report notifications as allowed while System Settings shows them off, so Settings labels the status "macOS reports".
- Some settings can't be read by apps at all; the guided review asks you, and an answer applies only to the macOS build you gave it on.
- Coding-agent checks run only while AI Switch is open.

More are listed on the [support page](https://aiswitch.toolman.ch/support) and in [VALIDATION.md](docs/VALIDATION.md).

## Build from source

You need Xcode 27 (Swift 6.3 or newer) on a Mac with Apple silicon.

```sh
xcodebuild -downloadComponent MetalToolchain   # only if `xcrun metal` is missing
swift test
./build.sh --no-install
open "build/AI Switch.app"
```

`./build.sh` without `--no-install` also copies the app into `~/Applications`. It refuses to do this while AI Switch is running, so quit the app first. Local builds are ad-hoc signed; only official builds carry the Developer ID signature.

`scripts/smoke.sh` runs a real model through load, generate, cancel, and unload, using a separate test library. It never touches system settings or your history.

```sh
./scripts/smoke.sh --download             # about 148 MB
./scripts/smoke.sh --quality --download   # about 880 MB
```

How official builds are signed, notarized, packaged as a DMG and Homebrew cask, and published is in [docs/RELEASING.md](docs/RELEASING.md).

## Support and contributing

- Questions and bug reports: [open an issue](https://github.com/habitusnet/ai-tweak-switch/issues/new/choose) or write to support@toolman.ch.
- Security problems: report privately, as described in [SECURITY.md](SECURITY.md).
- Contributing: [CONTRIBUTING.md](CONTRIBUTING.md) and the [code of conduct](CODE_OF_CONDUCT.md). Pull requests run `swift test` on GitHub Actions.

## Documentation

- [Changelog](CHANGELOG.md)
- [Release process](docs/RELEASING.md)
- Project documents in [`docs/`](docs): [accepted decisions](docs/DECISIONS.md), [requirements](docs/PRD.md), [design system](docs/DESIGN.md), [exposure map](docs/EXPOSURE_MAP.md), [implementation status](docs/IMPLEMENTATION_PLAN.md), [validation evidence](docs/VALIDATION.md)

## License

The code is licensed under the [Apache License 2.0](LICENSE). The name **AI Switch** and its icon are not covered by the license; see [TRADEMARKS.md](TRADEMARKS.md). Official builds are published by Habitusnet Consulting AG.
