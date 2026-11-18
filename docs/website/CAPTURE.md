# Website captures

How to make the screenshots and screen recordings for `site/`.

The rule comes from `docs/DECISIONS.md` (2026-11-18, replacing 2026-11-10): captures come from a Mac in daily use, because real readings show the app better than a near-empty demo account. Nothing is published until every image, and every half-second of every recording, has been checked for personal data with text recognition and by eye (section 3). Captions say "a Mac in daily use", never "a demo Mac".

## What gets captured

Each screenshot is taken in light and dark, from a 1060 × 740-point window, which is the app's default size. On a Retina display that gives 2120 × 1480 pixels. At that size Overview shows What changed and the summary first; the map is further down, so the map shots are scrolled to it (checked with a trial capture on 2026-11-17).

| File | Scene | Used on Home |
|---|---|---|
| `hero` | Standard, Overview, scrolled to the end so What AI can reach sits under the toolbar | Hero |
| `standard-privacy` | Standard, Privacy, scrolled to the review of settings AI Switch can't read | Standard column |
| `privacy-review` | Standard, Privacy, the settings AI Switch can't read and the guided review | Step 1 |
| `changed` | Standard, Overview with What changed leading, before Mark as Reviewed | Step 2 |
| `history` | Standard, History with a Siri change and its outcome | Step 3 |
| `overview-advanced` | Advanced, Overview, scrolled so What AI can reach, its count line and the map are in view | "How to read the map", with numbered markers |
| `harnesses` | Advanced, Harnesses, the installed tools with their evidence; version lines covered | Advanced column |
| `demo.mp4`, `demo-poster.png` | 15 s, light, Standard: What changed, the map, Privacy, History | "See it in 15 seconds" |
| `demo-advanced.mp4`, `demo-advanced-poster.png` | 17 s, light: switch to Advanced, Discover, Local AI, Harnesses, ending at the Skills & agents heading; version lines covered | Under the Standard/Advanced comparison |

The recordings carry no text. Their captions are the numbered list under each video in `site/index.html`: each `<li>` has `data-start` and `data-end` in seconds, and a small script shows the current one over the video while it plays. A new recording needs new times, not a new video encode. The times are contiguous: each item's `data-start` is the previous item's `data-end`, so two captions never compete for the same second.

Caption copy only restates a claim already on the page, in the same words or fewer; when page copy changes, change the matching caption in the same edit.

Recordings and their posters are light only, on purpose: one cut per recording keeps the personal-data check to one set of frames. Each poster is a frame from the middle of its recording (the 15-second one shows What AI can reach; the tour shows Discover), so the two never look alike.

## 1. Before capturing

1. Install the AI Switch build being released into `/Applications`, so no development path appears.
2. In System Settings → Privacy & Security, give Terminal **Accessibility** and **Screen & System Audio Recording**.
3. Turn on Do Not Disturb, and close windows that could sit over the AI Switch window: a recording captures that part of the screen, not just the app.

## 2. Make the captures

1. Open AI Switch, then run:
   ```sh
   scripts/site-capture.sh
   ```
   It walks through the shots in order, and you arrange each scene when it asks. At each prompt:
   - **hero:** scroll Overview to the end, so What AI can reach sits under the toolbar.
   - **standard-privacy:** select Privacy and scroll until Review settings AI Switch can't read is in the lower half.
   - **privacy-review:** select Privacy.
   - **changed:** What changed must lead Overview. If nothing is pending, quit AI Switch, change a setting in System Settings, and reopen it.
   - **history:** select History. To show Restore, the record must be a Siri change AI Switch made and nothing else has changed since; a record you dismissed shows no Restore.
   - **overview-advanced:** switch to Advanced, then scroll so What AI can reach, its count line and the map are all in view.
   - **harnesses:** select Harnesses.
2. To retake a single shot: `scripts/site-capture.sh --only history`.
3. Record each video with `screencapture -v` on the window's rectangle, or the script's demo step, moving slowly. Then cut it with ffmpeg: trim the pauses, speed scrolling up to 1.5–2×, end on a still frame, and encode as `site-shots-import.sh` does (1060 px wide, H.264, no sound, `+faststart`).

The script switches the appearance between light and dark for each shot and restores it at the end. It resizes the AI Switch window, and changes nothing else.

## 3. Check for personal data (owner)

Check the files exactly as they will be published, and the full-resolution recordings they were cut from.

1. **Text recognition.** Run macOS text recognition (the Vision framework) over every image and over the recordings at two frames per second or more. Search the text for: user and computer names, `/Users/`, email addresses, IP addresses, Wi-Fi names, Apple Account details, tokens and keys, and version numbers.
2. **By eye.** Look at every image at full size and at contact sheets of the recordings, including the strips where rows enter and leave a scrolling view. Text recognition misses half-cut lines that people can still read.
3. **Cover, don't blur.** Coding-agent version lines (and paths that contain a version, such as a Homebrew `Cellar` path) are covered with an opaque bar in the background colour; a light blur over short text stays readable. In scrolling recordings, also cover the strips at the top and bottom of the content area, so a half-visible line is never legible.
4. **Stop before flagged skills.** The Advanced tour ends at the Skills & agents heading. Individual skills and their "worth reading" flags name third-party projects and are not shown.
5. Look for notifications, menu-bar items or other windows in the recordings, including their first and last seconds.

Delete anything you wouldn't publish and retake it.

## 4. Import

From the repo root:

```sh
scripts/site-shots-import.sh <folder-with-checked-captures>
```

The import script:
- replaces the screenshots and warns about any image that isn't 2120 × 1480;
- converts a raw `demo.mov` to `demo.mp4` and makes `demo-poster.png` from its first second. Cut and covered recordings are copied into `site/shots/` directly instead.

Then:
1. Move the four numbered markers in `site/index.html` ("How to read the map") onto the real parts of `overview-advanced`. Their positions are `--x` and `--y` percentages.
2. Set each video's caption times (`data-start`, `data-end`) against the final cut, contiguous, and pick each poster from the middle of its recording.
3. Review the pages locally, and commit images, videos and HTML together.
