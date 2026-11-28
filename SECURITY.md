# Security

AI Switch reads system state, writes one macOS preference (Siri), can send SIGTERM to allowlisted helper processes owned by the same user, downloads and loads local models, and inspects coding-agent tools installed on the Mac. Security reports about any of these paths are welcome.

## Reporting a vulnerability

Please report privately through GitHub: open the **Security** tab of this repository and choose **Report a vulnerability**. If you can't use GitHub, write to **security@toolman.ch** instead. Do not open a public issue for a security problem.

Include what you ran, what happened, and the macOS version and AI Switch version and build (select the app in Finder and choose Get Info). We'll acknowledge the report and keep you informed while we look into it.

## Supported versions

Only the latest published release receives fixes. AI Switch is a technical preview for Macs with Apple silicon running macOS 27.0 or later.

## What AI Switch is designed not to do

These boundaries are part of the design, so a way around any of them is a security bug:

- It has no administrator or elevated execution path, and no general command runner.
- It terminates only helpers on its allowlist, owned by the same user, after re-checking the process identity just before the request.
- It never deletes protected Apple model assets, and never removes a model folder you imported.
- It never runs a coding-agent program it finds, and never reads or stores credential values.
- Prompts and conversations are never written to its operation history or diagnostic export.
