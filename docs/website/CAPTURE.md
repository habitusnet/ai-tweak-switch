# Website captures

How to make the screenshots and screen recording for `site/`.

The rule comes from `docs/DECISIONS.md` (2026-11-10): captures come from a clean demo macOS account with no personal data, and the owner checks every image by eye before it is committed. Until real captures replace them, `site/shots/` holds labelled placeholders at the final names and sizes.

## What gets captured

Each screenshot is taken in light and dark, from a 1060 × 740-point window, which is the app's default size. On a Retina display that gives 2120 × 1480 pixels.

| File | Scene | Used on Home |
|---|---|---|
| `overview-standard` | Standard, Overview, map visible, nothing pending | Hero; Standard column |
| `privacy-review` | Standard, Privacy, the settings AI Switch can't read and the guided review | Step 1 |
| `changed` | Standard, Overview with What changed leading, before Mark as Reviewed | Step 2 |
| `history` | Standard, History with the Siri change AI Switch made and its Restore action | Step 3 |
| `overview-advanced` | Advanced, Overview, map and the "Observed: … On, … Off" count line | "How to read the map", with numbered markers |
| `harnesses` | Advanced, Harnesses, at least one installed tool with its evidence; online checks off | Advanced column |
| `demo.mov` → `demo.mp4`, `demo-poster.png` | 30 s, light, Standard: the map, then review a change, then restore Siri from History | "See it in half a minute" |

## 1. Set up the demo account (owner, once)

1. Create a standard user, for example "AI Switch Demo", in System Settings → Users & Groups. Avoid your name in the account name: it shows in some paths. Log in to it and finish Setup Assistant without signing in to an Apple Account.
2. Turn on Apple Intelligence and Siri, so the map has On sources and reach to show.
3. Install the AI Switch build being released (not a development build) into `/Applications`, so no personal path appears.
4. For Harnesses, install one or two public coding-agent tools from their official installers, for example Claude Code. Don't sign in to them, and keep online checks off.
5. Optional, for Local AI later: download the small pinned model from the app's catalog.
6. Copy `scripts/site-capture.sh` to `/Users/Shared/`. The demo account can't read your home folder.
7. In System Settings → Privacy & Security, give Terminal **Accessibility** and **Screen & System Audio Recording**.

## 2. Prepare the scenes

Make the screenshots in this order; each step leaves the state the next one needs.

1. Open AI Switch. First launch records the baseline, so What changed reads "Baseline recorded". Then run:
   ```sh
   /Users/Shared/site-capture.sh
   ```
   It walks through the shots in order, and you arrange each scene when it asks. At each prompt:
   - **overview-standard:** as is.
   - **privacy-review:** select Privacy.
   - **changed:**
     1. Quit AI Switch, turn Siri off in System Settings, then reopen AI Switch.
     2. What changed now leads Overview.
     3. After capturing, choose **Mark as Reviewed**.
   - **history:**
     1. In AI Switch, go to Privacy → Siri, choose the Siri button, and confirm **Set On and Verify**. AI Switch records the original value and restarts Siri.
     2. Select History. It shows the change with Restore.
   - **overview-advanced** and **harnesses:** switch to Advanced in the sidebar.
   - **demo:** recreate a pending change (quit, change a setting in System Settings, reopen), switch back to Standard, then follow the on-screen steps.
2. To retake a single shot: `/Users/Shared/site-capture.sh --only history`.

The script switches the appearance between light and dark for each shot and restores it at the end. It resizes the AI Switch window, and changes nothing else.

## 3. Check by eye (owner)

Open every file in `~/Desktop/aiswitch-shots/` at full size and look for:
- names, user or computer names, email addresses, paths with a personal name, Wi-Fi names;
- notifications or menu-bar items that crept in;
- the recording's whole length, including its first and last seconds.

Delete anything you wouldn't publish and retake it.

## 4. Import (owner account)

Move the checked folder to the owner account (AirDrop or `/Users/Shared`). Then, from the repo root:

```sh
scripts/site-shots-import.sh /Users/Shared/aiswitch-shots
```

The import script:
- replaces the placeholders and warns about any image that isn't 2120 × 1480;
- converts `demo.mov` to `demo.mp4` (1060 px wide, no sound) and makes `demo-poster.png` from its first second.

Then:
1. Move the four numbered markers in `site/index.html` ("How to read the map") onto the real parts of `overview-advanced`. Their positions are `--x` and `--y` percentages.
2. Review the pages locally, and commit images and HTML together.
