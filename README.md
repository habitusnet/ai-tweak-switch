# AI Switch

A menu-bar app for macOS that shows what Siri and Apple Intelligence cost in memory
and lets you switch them down.

| Control | What it really does |
|---|---|
| **Siri enabled** | Writes `Assistant Enabled` in `com.apple.assistant.support` (the preference System Settings uses) and restarts the Siri agent. |
| **Apple Intelligence: On / Off / Unknown** | Read from the numeric feature keys in `com.apple.CloudSubscriptionFeatures.optIn`. That format is undocumented, so the app reads it but never writes it. **Open Settings…** opens the right page to change it. |
| **Keep off — warn me…** | When ticked, the icon turns into a warning whenever Apple Intelligence reads On, with one notification per macOS version, because updates can opt you back in (`auto_opt_in`). |
| **Free memory now** | Sends SIGTERM to idle inference helpers (see `Catalog.reclaimable`). macOS relaunches them when something asks, so the saving is temporary. |
| **Quit as admin…** | Appears when a helper runs as the `_modelmanagerd` system user. Same SIGTERM, run through the standard macOS password prompt. Only process ids are passed, never strings. |

What it cannot do: delete the model files. They live under the SIP-protected
`/System/Library/AssetsV2`. Turning Apple Intelligence off makes macOS purge them itself.

Memory is the physical footprint (resident + compressed, what Activity Monitor calls Memory).
Processes owned by a system user are read through `top(1)`.

## Build

```sh
swift test          # core: catalog, opt-in parsing, guard, top parsing, live probe
./build.sh          # release build → build/AI Switch.app → ~/Applications
open ~/Applications/"AI Switch.app"
```

Process names come from macOS 27.0.1. After an OS update, check that the Apple Intelligence and
Siri processes still show up under "Show processes", and add any new ones to `Catalog.swift`.
