# AI Switch brand brief

The one source for how AI Switch names itself, describes itself and sounds, in the app, on the website (`site/`), in the README and in the Homebrew cask. `docs/DESIGN.md` (app), `docs/website/DESIGN.md` (site) and `docs/PRODUCT.md` follow it. Decided with the owner on 2026-11-19, from `docs/BRAND_AUDIT_2026-11-19.md`.

## The line

**See which AI is switched on.**

What it stands for, in one sentence that may follow it: Apple Intelligence, Siri and outside AI providers each keep their settings somewhere else; AI Switch puts them on one map, shows what each can reach and what changed, and, of your settings, changes only Siri, with a way to restore it.

Where length is fixed, use the descriptive form. The Homebrew `desc` is "Shows what Apple Intelligence, Siri and coding agents can reach": `brew audit` doesn't allow the app name or a sentence-ending period. Every other short description uses the line.

Never say it shows what AI is *doing*, *sending* or *using*. AI Switch reads configuration, not activity.

## Who makes it

**AI Switch, a toolman tool, published by Habitusnet Consulting AG.**

- **AI Switch**: the product. Always two words, capital A, I and S. Never "AISwitch" (that's the executable only) or "AI-Switch".
- **toolman**: the family of tools and the home online (toolman.ch, aiswitch.toolman.ch, support@toolman.ch). Always lower case.
- **Habitusnet Consulting AG**: the publisher and signer. Used in full where a legal name belongs (Get Info copyright, site footer, signing).
- `ai-tweak-switch` is only the repository name and never appears as a product name.

Copyright line (`NSHumanReadableCopyright`, shown in Finder's Get Info; the app has no About panel because it has no menu bar of its own): "© 2026 Habitusnet Consulting AG. A toolman tool. Technical Preview."

## Voice

1. **Say what is known, and what isn't.** Unknown stays Unknown, never Off. Configured isn't the same as used, and installed isn't the same as active.
2. **Name the way back, or say there isn't one.** Siri changes can be restored. Stopping a helper can't be undone. Don't imply either beyond what `docs/VALIDATION.md` supports.
3. **No promised effects.** No claims about speed, battery or privacy gains. Measurements are observations.
4. **Standard reads like the website.** Use plain sentences and everyday words. Technical terms (SIGTERM, readback, allowlist, PID) belong in Advanced and in documentation.
5. **Short and calm.** No exclamation marks, no "simply", no fear words ("spying", "secretly").
6. **British spelling in our own words** (colour, recognise, notarised, organisation, licence as a noun). Apple's and other publishers' names stay as they write them ("Siri AI (Beta)", "Privacy & Security", "Color" in a macOS menu).

## Vocabulary

Use these names exactly, in the app and on the site.

| Use | Meaning | Not |
|-----|---------|-----|
| Overview, Privacy, History, Discover, Local AI, Harnesses | the six sections | other capitalisations |
| Standard, Advanced | the two perspectives | Simple/Pro, Basic/Expert |
| Harnesses (coding agents) | Claude Code, Codex, Gemini CLI and similar tools. On the site, pair the two the first time they appear on a page | "agents" alone |
| What changed | differences since the last review | Alerts, Diff |
| Mark as Reviewed | make today's readings the new starting point | Accept, Approve |
| guided review | asking about settings macOS hides (button: Start Guided Review…) | questionnaire |
| Unknown | a reading the app can't take | Off, N/A, Disabled |
| restore, keep | the two choices for a recorded Siri change. The site quotes the real buttons | undo, revert |
| ask a helper to quit | helper reclamation in plain words (Advanced) | kill, free memory, optimise |
| Technical Preview | the current release stage, capitalised | beta, alpha (outside owner documents) |

## Look

The native Mac look is the brand: the system font, system colours and controls, and the real app as the proof. The identity is the icon (`Icon/AppIcon.svg`, which is also the site's icon), the name and the voice. No custom palette or typeface is added. The site's tokens in `docs/website/DESIGN.md` stay Apple-neutral with one blue accent (#0071E3).

## What the story leaves out, on purpose

The home page tells the Standard story, then Advanced. Keep-off warnings and Launch at login are useful settings, not reasons to install. They appear on Support, not on the home page.
