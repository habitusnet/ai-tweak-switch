# Contributing to AI Switch

Thanks for helping. AI Switch is a small app with firm limits, so a short read first saves everyone time.

## Before you start

- **Bugs:** [open an issue](https://github.com/habitusnet/ai-tweak-switch/issues/new/choose) with the form. Include the version and build and your macOS version, and leave out prompts, conversations, personal paths and account details.
- **Security problems:** never in a public issue. Follow [SECURITY.md](SECURITY.md).
- **Larger changes or new readings:** open a suggestion first, so we can agree on the source and the wording before you write code. Accepted product decisions live in [docs/DECISIONS.md](docs/DECISIONS.md).

## Limits a change must keep

These are part of the design, and a pull request that crosses one will be declined:

- Siri is the only system setting AI Switch writes, always with the original value recorded first and a way to restore it.
- No administrator or elevated path, no general command runner, no deleting Apple's protected model files or a model the user imported.
- Readings are read-only, and a reading that isn't available stays **Unknown**, never Off.
- Coding-agent checks never run a program they find, never read a credential and never store a secret value.
- Prompts and conversations never reach History, logs or the diagnostic export. Nothing leaves the Mac except model downloads and the opt-in online checks, which name their hosts.
- Copy states what is observed and avoids promising effects on speed, battery or privacy.

[AGENTS.md](AGENTS.md) has the full set, with the code organisation and testing guidance.

## Building and testing

You need Xcode 27 (Swift 6.3 or newer) on a Mac with Apple silicon.

```sh
xcodebuild -downloadComponent MetalToolchain   # only if `xcrun metal` is missing
swift test                                     # both test targets
swift test --filter SafetyTests                # one suite
./build.sh --no-install                        # packages build/AI Switch.app, ad-hoc signed
```

`./scripts/smoke.sh --download` runs a real model through its whole lifecycle in a separate test library. Run it when you touch model loading or inference.

## Pull requests

- Keep one change per pull request, with a test that fails without it. Behaviour that depends on macOS is injected so tests stay deterministic.
- Record user-visible changes under `## Unreleased` in [CHANGELOG.md](CHANGELOG.md), in plain words. Label a pull request `skip-changelog` when it has none.
- `swift test` runs on every pull request on GitHub's Apple silicon runner and must pass.
- No linter or formatter is configured; follow the style of the surrounding code.

Contributions are accepted under the [Apache License 2.0](LICENSE). The name **AI Switch** and its icon are not covered by the license; see [TRADEMARKS.md](TRADEMARKS.md).

Everyone taking part is expected to follow the [code of conduct](CODE_OF_CONDUCT.md).
