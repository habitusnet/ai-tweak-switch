---
name: AI Switch website
description: The public website in site/, drawn in the app's own native-Mac world, with real captures of the app as the proof.
colors:
  accent: "#0071E3"
  accent-text: "#0066CC"
  on-accent: "#FFFFFF"
  bg: "#FFFFFF"
  bg-alt: "#F5F5F7"
  text: "#1D1D1F"
  text-2: "#6E6E73"
  line: "#D2D2D7"
  overlay: "#1C1C1EE0"
  on-overlay: "#FFFFFF"
typography:
  display:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(40px, 6.2vw, 76px)"
    fontWeight: 700
    lineHeight: 1.04
    letterSpacing: "-0.028em"
  headline-close:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(32px, 4.4vw, 56px)"
    fontWeight: 700
    lineHeight: 1.06
    letterSpacing: "-0.024em"
  headline-page:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(36px, 5vw, 56px)"
    fontWeight: 700
    lineHeight: 1.06
    letterSpacing: "-0.026em"
  headline:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(30px, 3.8vw, 48px)"
    fontWeight: 700
    lineHeight: 1.08
    letterSpacing: "-0.022em"
  title:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(24px, 2.4vw, 32px)"
    fontWeight: 700
    lineHeight: 1.15
    letterSpacing: "-0.016em"
  title-page:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(24px, 2.6vw, 30px)"
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: "-0.016em"
  lede:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "clamp(19px, 1.9vw, 23px)"
    fontWeight: 400
    lineHeight: 1.45
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "18px"
    fontWeight: 400
    lineHeight: 1.55
  label:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "16px"
    fontWeight: 600
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, Helvetica Neue, sans-serif"
    fontSize: "14px"
    fontWeight: 400
  mono:
    fontFamily: "ui-monospace, SF Mono, Menlo, monospace"
    fontSize: "0.88em"
rounded:
  code: "5px"
  shot: "12px"
  radius: "14px"
  pill: "980px"
  circle: "50%"
spacing:
  gutter: "clamp(20px, 4vw, 56px)"
  step: "clamp(72px, 10vw, 136px)"
  measure: "62ch"
  container: "1200px"
  shot-max: "1060px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    padding: "10px 20px"
    height: "44px"
  button-secondary:
    backgroundColor: "transparent"
    textColor: "{colors.accent-text}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    padding: "10px 20px"
    height: "44px"
  button-disabled:
    backgroundColor: "{colors.bg-alt}"
    textColor: "{colors.text-2}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    padding: "10px 20px"
    height: "44px"
  marker:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    rounded: "{rounded.circle}"
    size: "30px"
  step-number:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    rounded: "{rounded.circle}"
    size: "32px"
  status:
    backgroundColor: "{colors.bg-alt}"
    rounded: "{rounded.radius}"
    padding: "24px 26px"
  pending:
    backgroundColor: "{colors.bg-alt}"
    textColor: "{colors.text}"
    rounded: "6px"
    padding: "2px 8px"
---

This document covers the website in `site/` only. The macOS app's native design system is `docs/DESIGN.md`; the site follows it but does not change it.

# Design System: AI Switch website

Naming, voice and vocabulary follow `docs/BRAND.md`; the line is "See which AI is switched on."

## Overview

**Creative North Star: "The App Shows Itself"**

The site wears the app's own native-Mac look: the system font, the system greys, one system blue, and a lot of white (or black) space. Nothing on the page competes with the screenshots, because the screenshots are the argument. Each claim in the copy sits beside a real capture of the app window that shows it, in the visitor's own appearance, light or dark.

The page is quiet and centred where it introduces (hero, close) and two-column where it explains (steps, annotated map, compare). Depth comes from one soft window shadow under each capture; every other surface is flat, separated by a pale alternate band or a hairline. The site is static: no cookies, no analytics, no web fonts, and media that only plays when asked. Home carries one small script, for the recording captions and the capture links; it sends nothing, and every page works without it.

**Key Characteristics:**
- System font stack only; bold, tightly tracked headings over a calm 18px body.
- One accent, `#0071E3`, for the primary action, step numbers and map markers.
- Real app captures, light and dark, as the main visual material.
- Flat surfaces; the only shadow belongs to the app window.
- Light and dark follow the visitor's system setting, with a `data-theme` override hook.

## Colors

A neutral Apple-system palette with a single blue; the blue marks actions and pointers, never decoration.

| Token | Light | Dark | Role |
|---|---|---|---|
| `--bg` | `#FFFFFF` | `#000000` | Page background |
| `--bg-alt` | `#F5F5F7` | `#161617` | Alternate band, footer, status box, code, pending chip, disabled button |
| `--text` | `#1D1D1F` | `#F5F5F7` | Headings, body, emphasis |
| `--text-2` | `#6E6E73` | `#A1A1A6` | Ledes, step and legend copy, captions, nav at rest |
| `--line` | `#D2D2D7` | `#424245` | Hairlines: footer top, won't-do rules, facts rows, disabled outline |
| `--accent` | `#0071E3` | `#0071E3` | Primary button fill, step numbers, markers, focus ring, selection tint |
| `--accent-text` | `#0066CC` | `#3B9CFF` | Links and secondary button text |
| `--on-accent` | `#FFFFFF` | `#FFFFFF` | Text on the accent |
| `--overlay` | `rgba(28,28,30,.88)` | same | Caption pill over a recording (the recordings are light only) |
| `--on-overlay` | `#FFFFFF` | `#FFFFFF` | Text and number disc on the caption pill |

Dark values apply under `@media (prefers-color-scheme: dark)` unless `:root[data-theme="light"]`, and always under `:root[data-theme="dark"]`. No page sets `data-theme`; it is an override hook only. `color-scheme: light dark` is declared on `:root`.

### Primary
- **System Blue** (`{colors.accent}`): the fill behind white text on buttons, step numbers and map markers. It is the same in both themes, chosen so white text stays at 4.7:1.
- **Link Blue** (`{colors.accent-text}`): text-only blue for links and the secondary button; lightened in dark so it reads on black.

### Neutral
- **Page White / Black** (`{colors.bg}`), **Band Grey** (`{colors.bg-alt}`), **Ink** (`{colors.text}`), **Secondary Ink** (`{colors.text-2}`), **Hairline** (`{colors.line}`), as tabled above.

### Named Rules
**The One Blue Rule.** The accent fills only the primary button, step numbers and markers, and draws the focus ring. Links use the text blue. No other colour enters the page chrome; colour inside the screenshots belongs to the app.

## Typography

**Display Font:** the system font (`-apple-system, BlinkMacSystemFont, system-ui, "Helvetica Neue", sans-serif`)
**Body Font:** the same stack
**Label/Mono Font:** `ui-monospace, "SF Mono", Menlo, monospace` at 0.88em for paths and commands

**Character:** San Francisco on Apple devices, the platform's own face elsewhere. Headings are bold and tracked tight; body copy is relaxed and secondary copy steps down in colour, not weight.

### Hierarchy
- **Display** (700, clamp(40px, 6.2vw, 76px), 1.04, -0.028em): the home hero `h1`, max 16ch, centred.
- **Close headline** (700, clamp(32px, 4.4vw, 56px), 1.06, -0.024em): the closing call, max 18ch, centred.
- **Page headline** (700, clamp(36px, 5vw, 56px), 1.06, -0.026em): inner-page `h1`.
- **Headline** (700, clamp(30px, 3.8vw, 48px), 1.08, -0.022em): home section `h2`.
- **Title** (700, clamp(24px, 2.4vw, 32px), 1.15, -0.016em): step `h3`. Inner-page `h2` uses clamp(24px, 2.6vw, 30px) at 1.2; the compare `h3` is 22px; inner-page `h3` is 19px.
- **Lede** (400, clamp(19px, 1.9vw, 23px), 1.45, `text-2`): the hero lede, max 40em. Section-head paragraphs are clamp(18px, 1.6vw, 20px).
- **Body** (400, 18px, 1.55; 17px below 600px): prose limited to `--measure` (62ch).
- **Label** (600, 16px): buttons. Nav links are 15px (14px below 600px); legend and won't-do copy 16.5px.
- **Caption** (400, 14px, `text-2`): figure captions, footer, the example note.

Headings use `text-wrap: balance`, paragraphs `text-wrap: pretty`. Step numbers and markers use tabular figures.

### Named Rules
**The System Face Rule.** The site loads no web fonts. Type is the visitor's system face, the same one the app is drawn in.

## Layout

- **Container:** `.wrap`, max 1200px, centred, inline padding `--gutter` (clamp(20px, 4vw, 56px)).
- **Vertical rhythm:** sections open with `--step` (clamp(72px, 10vw, 136px)). An alternate band (`section.alt`) takes `--step` above and below and a `--step` top margin.
- **Section head:** max 46em, clamp(32px, 4vw, 52px) below; centred variant for the recording.
- **Prose measure:** `--measure` (62ch) for prose, the status box and the facts list.
- **Media width:** the hero shot and the recording are capped at 1060px, the app window's point width.
- **Grids:** steps at 5fr / 7fr, swapped on even steps; annotated map at 8fr / 4fr; compare at two equal columns; won't-do as auto-fit columns of min 300px.
- **Breakpoints:** at 900px the steps, annotated map and compare collapse to one column and even steps return text first. At 600px body drops to 17px, nav tightens to 14px with 16px gaps, markers shrink to 24px, and facts stack to one column.

## Elevation & Depth

Flat by default. Depth comes from the alternate band and hairlines; the one shadow belongs to the app captures and the recording, so they read as real windows lifted off the page.

### Shadow Vocabulary
- **Window** (`--shot-shadow`; light `0 1px 2px rgba(0,0,0,.08), 0 18px 48px -12px rgba(0,0,0,.28)`; dark `0 1px 2px rgba(0,0,0,.6), 0 18px 48px -12px rgba(0,0,0,.8)`): every `.shot img` and the recording `video`.
- **Marker lift** (`0 0 0 3px var(--bg-alt), 0 2px 8px rgba(0,0,0,.25)`): the numbered markers, with a band-coloured ring to separate them from the capture.

### Named Rules
**The Window Shadow Rule.** Only app captures carry a shadow. Text blocks, the status box and buttons stay flat.

## Shapes

Soft, Mac-like corners: captures and video at 12px, the status box at `--radius` (14px), buttons fully pill-shaped (980px), step numbers, markers and legend numbers as circles, code at 5px and the pending chip at 6px. Borders are 1px `--line` hairlines; the secondary and disabled buttons use a 1.5px inset ring instead of a border.

## Components

### Navigation
- **Header:** brand (32px icon plus "AI Switch", 600, 17px, `text`) left; nav right, wrapping with 12px / 24px gaps; 16px block padding.
- **Nav links:** 15px `text-2` with 8px block padding; hover and `aria-current="page"` turn `text`, and the current page is 600 weight. No underline on hover.
- **Skip link:** an accent pill that appears at the top left on focus.

### Buttons
- **Shape:** pill (980px), min 44px tall, 10px 20px padding, 16px 600 label.
- **Primary:** accent fill, white text; hover darkens (`filter: brightness(0.92)`, white text 5.4:1).
- **Secondary:** transparent, link-blue text with a 1.5px inset ring in the same colour; hover adds a 10% accent tint.
- **Disabled:** `aria-disabled="true"` on a link without `href`: band-grey fill, `text-2` label, 1.5px `line` ring, `not-allowed` cursor, no hover change.
- **Focus:** all focusable elements get a 3px accent outline with 3px offset.

### Hero
Centred: display `h1`, lede with one bold sentence in `text`, an actions row (primary button, the "Not published yet" pending chip until a release exists, and a text link to the 15-second recording), a 15px `text-2` meta line, then the large screenshot, max 1060px, with a centred caption. The top padding and the gap above the screenshot are kept small enough that the top of the window shows in a 1280 × 800 first view.

### Screenshot figure (`.shot`)
A `<figure>` holding a `<picture>`: a `<source>` for the dark capture under `(prefers-color-scheme: dark)` and an `<img>` of the light capture with `width="1060" height="740"`, a descriptive `alt`, and `loading="lazy"` below the fold. The `<picture>` sits inside `<a class="zoom">` linking to the full-size light file, with `data-dark` naming the dark one; the script points the link at the file that matches the page's appearance, and without the script it opens the light file. The image has a band-grey background, so a loading or missing capture is a quiet window shape with its alt text. Image corners 12px with the window shadow; optional 14px `text-2` caption.

### Three-step story
An ordered list of steps. Each step pairs text with a screenshot; odd steps put text left (5fr / 7fr), even steps put it right. A 32px accent circle carries the number, followed by a title `h3` and `text-2` paragraphs with `text`-coloured bold phrases.

### Annotated screenshot
A capture (8fr) beside a legend (4fr). Numbered markers are absolutely placed at `--x` / `--y` percentages of the image, so they stay on target at any width; 30px accent circles (24px below 600px), `aria-hidden`. The legend repeats each number in a matching circle with a bold label and a `text-2` explanation, so the meaning lives in the text.

### Recording
A `<figure>` with a `<video>` that has `controls`, `muted`, `playsinline`, `preload="none"` and a `poster`, never `autoplay` (it also carries `loop`), an `aria-label` and `aria-describedby` pointing at its caption list, and a "Download the recording (MP4)" link inside it as fallback. Max 1060px, 12px corners, window shadow, band-grey background until it loads; centred caption. The posters show a scene from the middle of each recording, so the two never look alike. A secondary recording (the Advanced tour) is narrower (760px) and carries a small 15px 600 `text-2` heading naming its length.

Recordings are light only, on purpose: one cut per recording keeps the personal-data check to one set of frames. Their posters and caption pill are drawn for that.

### Recording captions (`.beats`, `.beat-pill`)
An ordered list under the video; each `<li>` carries `data-start` and `data-end` in seconds, and the ranges are contiguous (one item ends where the next starts). Each item shows a 22px numbered circle in band grey and 15px `text-2` copy. Without the script the list is plain text. With it, each item becomes a `<button>` (min-height 44px, labelled "Play from 0:02: …") that plays from its time, waiting for the video's metadata on first use; the current item gets `aria-current` and an accent number. A pill over the video repeats the current item: `--overlay` fill, `--on-overlay` text, no shadow, a short rise-in that reduced motion turns off. The pill is hidden below 560px, where the list follows playback, and whenever the video fails to load. There is no live region: the list is the accessible version.

Caption copy only restates a claim already on the page, in the same words or fewer. When page copy changes, search the caption lists for the same claim and change both together.

### Standard / Advanced compare
Two equal columns, each a screenshot, a 22px `h3`, a `text-2` line and a short bulleted list. A 14px example note can close a column.

### Won't-do list
Auto-fit grid; each item has a 1px top hairline, a bold 18px `text` heading and 16.5px `text-2` explanation.

### Close
Centred block with `--step` padding: close headline, a `text-2` line, a primary button.

### Footer
Band-grey with a top hairline, 14px `text-2`: publisher line left, links right with 10px tap padding.

### Inner pages
- **Page:** `.page` inside `.wrap`; page headline, then `h2` sections over `.prose`.
- **Status (`.status`):** a band-grey box at 14px radius, 24px 26px padding, max `--measure`, `role="status"`; a 22px 700 line states the state in words, followed by a sentence and, if relevant, a disabled button.
- **Facts (`.facts`):** a `<dl>` grid of `max-content` / `1fr` with hairline rows (14px block padding); terms 600, values `text-2`. Stacks below 600px.
- **Pending (`.pending`):** a band-grey 600-weight chip in `text` for values not yet known ("Listed at release").

## Do's and Don'ts

### Do:
- **Do** use real captures only: taken on a Mac in daily use (`docs/DECISIONS.md`, 2026-11-18), checked for personal data with text recognition and by eye, with coding-agent version lines covered, at 2120 × 1480 pixels (2x) from the app's 1060 × 740-point window, in both light and dark. Until then, a placeholder at the final name and size is labelled "Screenshot to come".
- **Do** let the words state the state: "Not published yet", "Unknown", "Listed at release". Colour, shape and markers only back the words up.
- **Do** give every capture both light and dark files through the `<picture>` pattern, with explicit 1060 × 740 dimensions and descriptive alt text.
- **Do** keep text on the accent white, and the accent at `#0071E3`, so it stays at 4.7:1.
- **Do** place markers by percentage and repeat their meaning in the legend.

### Don't:
- **Don't** autoplay. Video waits for the visitor's play, is muted and loads nothing until then (`preload="none"`).
- **Don't** add cookies, analytics or web fonts, or any script beyond Home's caption and capture-link script. That script sends nothing and every page works without it.
- **Don't** use mock-ups, illustrations or edited captures in place of the app. The one edit allowed is covering personal data, such as version lines, with an opaque bar.
- **Don't** put a shadow on anything but a capture or the recording.
- **Don't** add a second accent colour to the page chrome.
