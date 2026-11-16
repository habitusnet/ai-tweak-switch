---
name: AI Switch website
description: Quote Grammar, the visual system of the public website in site/ (website only; docs/DESIGN.md covers the macOS app).
colors:
  cotton: "#F7F7F4"
  plate: "#FFFFFF"
  ink: "#111111"
  ink-2: "#3D3D3A"
  rule: "#111111"
  tag: "#FF6A13"
  tag-ink: "#111111"
  stripe-a: "#111111"
  stripe-b: "#F7F7F4"
  blocked: "#E4E4DE"
  focus: "#FF6A13"
typography:
  display:
    fontFamily: "Anton, Archivo, sans-serif"
    fontSize: "clamp(58px, 13.2vw, 196px)"
    fontWeight: 400
    lineHeight: 0.92
    letterSpacing: "-0.01em"
  headline-page:
    fontFamily: "Anton, sans-serif"
    fontSize: "clamp(56px, 10vw, 150px)"
    fontWeight: 400
    lineHeight: 0.95
    letterSpacing: "0em"
  headline-close:
    fontFamily: "Anton, sans-serif"
    fontSize: "clamp(44px, 8vw, 120px)"
    fontWeight: 400
    lineHeight: 0.92
  headline:
    fontFamily: "Anton, sans-serif"
    fontSize: "clamp(40px, 6.4vw, 96px)"
    fontWeight: 400
    lineHeight: 0.95
    letterSpacing: "0em"
  title:
    fontFamily: "Anton, sans-serif"
    fontSize: "clamp(30px, 3.6vw, 48px)"
    fontWeight: 400
    lineHeight: 0.95
  title-plate:
    fontFamily: "Anton, sans-serif"
    fontSize: "clamp(24px, 2.2vw, 32px)"
    fontWeight: 400
    lineHeight: 1
  title-reading:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "19px"
    fontWeight: 800
  lede:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "clamp(18px, 1.5vw, 21px)"
    fontWeight: 400
    lineHeight: 1.55
  body:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "18px"
    fontWeight: 400
    lineHeight: 1.55
  small:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "14.5px"
    fontWeight: 400
    lineHeight: 1.4
  label:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "15px"
    fontWeight: 800
    letterSpacing: "0.06em"
  label-state:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "17px"
    fontWeight: 800
    letterSpacing: "0.08em"
  nav:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "15px"
    fontWeight: 700
    letterSpacing: "0.06em"
  button:
    fontFamily: "Archivo, -apple-system, Helvetica Neue, sans-serif"
    fontSize: "17px"
    fontWeight: 800
    letterSpacing: "0.06em"
  mono:
    fontFamily: "ui-monospace, SF Mono, Menlo, monospace"
    fontSize: "0.9em"
rounded:
  square: "0px"
  tie: "3px 3px 9px 9px"
spacing:
  gutter: "clamp(16px, 3.4vw, 48px)"
  step: "clamp(56px, 8vw, 112px)"
  measure: "66ch"
  plate-gap: "18px"
  stripe: "18px"
components:
  button-primary:
    backgroundColor: "{colors.tag}"
    textColor: "{colors.tag-ink}"
    typography: "{typography.button}"
    rounded: "{rounded.square}"
    padding: "16px 24px"
  button-disabled:
    backgroundColor: "{colors.blocked}"
    textColor: "{colors.ink}"
    typography: "{typography.button}"
    rounded: "{rounded.square}"
    padding: "16px 24px"
  plate:
    backgroundColor: "{colors.plate}"
    textColor: "{colors.ink}"
    rounded: "{rounded.square}"
    padding: "18px 20px"
  plate-action:
    backgroundColor: "{colors.tag}"
    textColor: "{colors.tag-ink}"
    rounded: "{rounded.square}"
    padding: "18px 20px"
  plate-blocked:
    backgroundColor: "{colors.blocked}"
    textColor: "{colors.ink}"
    rounded: "{rounded.square}"
    padding: "18px 20px"
  reach:
    backgroundColor: "{colors.plate}"
    textColor: "{colors.ink}"
    rounded: "{rounded.square}"
    padding: "22px"
  status:
    backgroundColor: "{colors.plate}"
    textColor: "{colors.ink}"
    rounded: "{rounded.square}"
    padding: "22px 24px"
  chip:
    textColor: "{colors.ink}"
    typography: "{typography.nav}"
    rounded: "{rounded.square}"
    padding: "6px 12px"
  door:
    backgroundColor: "{colors.cotton}"
    textColor: "{colors.ink}"
    rounded: "{rounded.square}"
    padding: "clamp(24px, 3.4vw, 44px)"
  close-band:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.cotton}"
    padding: "clamp(48px, 7vw, 96px) 0"
  nav-link:
    textColor: "{colors.ink}"
    typography: "{typography.nav}"
    padding: "6px 0"
  hazard-stripe:
    height: "{spacing.stripe}"
  zip-tie:
    backgroundColor: "{colors.tag}"
    rounded: "{rounded.tie}"
    width: "18px"
    height: "44px"
---

This file covers the AI Switch website (`site/`) only; the native macOS app's design system is `docs/DESIGN.md`.

# Design System: AI Switch website

## Overview

**Creative North Star: "Quote Grammar"**

The site names the obvious, in quotes. Each AI setting it shows is set like a literal label plate ("SIRI" "ON"): Anton capitals inside straight quotes, stamped on square, riveted plates with a 3px black border. It turns the app's honest-state habit (Observed, You confirmed, Unknown) into a visual grammar. The materials come from a stockroom: cotton-white ground, black nylon ink, a safety-orange zip-tie tag hung only on things that are on, and a black-and-white 45° hazard stripe that cuts the page.

The site is flat and heavy-lined. It has no shadows and no rounded containers. Depth comes from 3px rules, white plates on a cotton ground, and outlines that step out on hover. Home is a Persuade surface; Download, Privacy and Support are Read surfaces in the same world. They share the header, the cut stripe, the hanging quotes and the 3px rules, and they hold prose to a 66ch measure.

The site is static: four HTML pages, one stylesheet, two self-hosted WOFF2 fonts (Anton, Archivo; OFL licenses in `site/fonts/`) and an SVG icon. It has no JavaScript, cookies, analytics, CDN or third-party fonts. Light and dark modes are pure CSS.

**Key Characteristics:**
- Display words in Anton capitals inside straight quotes, generated by the stylesheet.
- Square plates: 3px border and four corner rivets.
- An orange zip-tie, with one swing, marks only readings that are on.
- The black-and-white hazard stripe cuts the page; blocked states get a quieter tonal stripe.
- Opening quotes hang into the margin so the letter stems line up with the text column.
- No shadows, no scripts, no tracking. Light and dark come from `prefers-color-scheme` and `data-theme`.

## Colors

Black on cotton, plus one safety orange held back for "on", for the primary action and for focus.

### Primary
- **Safety Tag Orange** (tag): the zip-tie, the Download action plate, the primary button, the focus ring (focus), text selection, the current-page nav underline, link hover underlines and the skip link. Text on orange is always Nylon Ink (tag-ink), in both modes.

### Neutral
- **Stockroom Cotton** (cotton): the page ground, door panels, the hole of the zip-tie, and the text color inside the inverted close band.
- **Plate White** (plate): the face of plates, reach cards, the status panel, spec lists and code blocks. It sits one step above the cotton ground.
- **Nylon Ink** (ink): text, every rule (rule), the dark half of the hazard stripe (stripe-a), the rivets, and the close band and its footer.
- **Worn Ink** (ink-2): secondary text in plate notes, example notes, the footer and off chips.
- **Blocked Grey** (blocked): the second tone of the blocked-plate stripe, the disabled button, inner rules on the spec list, and `pending` placeholders.
- **Hazard Light** (stripe-b): the light half of the hazard stripe. It matches the ground, so the stripe reads as a cut in the page.

**Dark mode.** The dark palette applies under `prefers-color-scheme: dark` unless `data-theme="light"` is set, and always under `data-theme="dark"`. In dark mode, cotton is `#121212`, plate `#1B1B1A`, ink, rule and stripe-a are `#F2F2EE`, ink-2 is `#C4C4BE`, stripe-b is `#121212` and blocked is `#2A2A28`. Tag, tag-ink and focus do not change. The close band keeps `background: ink`, so in dark mode it becomes a light band. No page sets `data-theme` (nothing could toggle it without scripts), so the attribute is only an override hook.

### Named Rules
**The Tag Rule.** Orange means on, go, or focus. It marks an active reading (the zip-tie), the one primary action, and keyboard focus or selection. It is never a text color and never decoration.

**The Cut Rule.** The full-width black-and-white hazard stripe (18px, 14px bands at 45°) appears only as a cut. On Home it sits between the lede and the plates; on inner pages it sits under the header. Blocked things use the same 45° angle in tonal greys instead: the blocked plate stripes plate with blocked in 12px bands, and the disabled download lays a faint dark 12px stripe over blocked grey.

## Typography

**Display Font:** Anton (fallback Archivo, sans-serif), self-hosted, weight 400.
**Body Font:** Archivo (fallback -apple-system, Helvetica Neue, sans-serif), self-hosted variable font, weights 400–800, width 75–125% (set at 100%).
**Mono Font:** ui-monospace, SF Mono, Menlo, at 0.9em, used for paths and commands.

**Character:** Anton is condensed stencil-crate capitals, the plate stamp. Archivo is a sturdy grotesque that carries reading copy and the heavy small-caps-style labels.

### Hierarchy
- **Display** (Anton 400, clamp(58px, 13.2vw, 196px), 0.92, -0.01em, uppercase): the Home hero headline only. From 900px it does not wrap.
- **Headline, page** (Anton 400, clamp(56px, 10vw, 150px), 0.95): the h1 of each inner page.
- **Headline, close** (Anton 400, clamp(44px, 8vw, 120px), 0.92, max 14ch): the closing call on Home.
- **Headline** (Anton 400, clamp(40px, 6.4vw, 96px), 0.95, max 16ch): Home section h2s.
- **Title** (Anton 400, clamp(30px, 3.6vw, 48px), 0.95): inner-page h2s, each topped by a 3px rule. Door h3s use clamp(30px, 3.4vw, 48px), and reach h3s use 28px at line-height 1.
- **Plate name** (Anton 400, clamp(24px, 2.2vw, 32px), 1): the setting name on a plate. The status headline uses Anton at 32px.
- **Reading title** (Archivo 800, 19px): h3 questions on inner pages.
- **Lede** (Archivo 400, clamp(18px, 1.5vw, 21px), max 56ch): the Home lede, with its key sentence at 800.
- **Body** (Archivo 400, 18px, 1.55; 17px below 720px): prose at a 66ch measure.
- **Small** (Archivo, 14.5px): plate notes, example notes, footer.
- **Label** (Archivo 800, 15–17px, 0.05–0.08em, uppercase): plate states (17px, 0.08em), reading-key and reach-state labels (15px), fact terms (15px, 0.05em), won't-do terms (16px, 0.05em), and the button (17px, 0.06em). Nav links use the 700 weight at 15px, 0.06em.

### Named Rules
**The Quote Rule.** Display words and state words are wrapped in straight double quotes (U+0022), which the stylesheet generates around the `q` class and around chips. The quotes are never typed into the content. Quoted: nav links, every Anton heading, plate names and states, reading-key terms and reach states. Running prose quotes a word only when it names a state ("Unknown", "Off").

**The Hang Rule.** Opening quotes hang into the margin so the letter stems sit on the text edge. From 720px, h2s (section, close and inner-page) hang by -0.44em but never closer than 16px to the window edge: `max(-.44em, calc(16px - gutter))`. The h1s follow the same clamp from 720px. From 900px the h1s hang the full -0.44em, and their column's left padding grows to match: `max(gutter, .44 × the h1's maximum size + 16px)`, using 196px / 13.2vw for the hero and 150px / 10vw for inner pages. The lede, plates and inner-page content share that edge. The 0.44em comes from measuring Anton's quote plus the side bearing of the next stem.

## Layout

- **Container:** max 1440px, centered, with gutter side padding (clamp 16–48px).
- **Vertical rhythm:** sections are separated by one step (clamp 56–112px). The close band sits one step below the last section.
- **Plates:** four equal columns with an 18px gap; two columns below 1080px; one column below 480px with a 24px gap, where the Download action plate moves to the top and loses its arrow.
- **Split:** a 7fr / 5fr grid of prose and example, with a clamp(28px, 5vw, 80px) gap. It stacks below 1080px.
- **Doors:** two columns divided by a 3px ink seam (the grid gap shows the ink background) inside a 3px frame. They stack below 720px.
- **Won't-do list:** CSS columns at 320px minimum (two at most), each item topped by a 3px rule.
- **Reading key and facts:** two-column term/description grids (11ch / 1fr for the key, max-content / 1fr for facts) between a 3px top rule and 1px row rules. They stack below 720px.
- **Breakpoints:** 480px, 720px and 1080px (max-width) for collapsing; 720px and 900px (min-width) for the quote hang.

## Elevation & Depth

Flat. The site has no `box-shadow` anywhere. Depth comes from three things: white plates on a cotton ground, 3px ink borders, and a 3px outline offset by 3px that appears on hover over the action plate and the button. The close band at the end of Home inverts the page (ink ground, cotton type) and carries the footer with it.

### Named Rules
**The Weight-Not-Lift Rule.** Surfaces separate by line weight and ground tone, never by shadow or blur. Use 3px rules for structure and 1px rules for rows.

## Shapes

Containers are square: no radius on plates, cards, chips, buttons, code blocks or panels. Only two shapes are round: the four 2.5px rivets inset 7px into each corner of a plate, reach card, status panel and spec list, and the zip-tie (radius 3px 3px 9px 9px, with a 6px round eyelet). A dashed border means off or unknown: off-source chips are dashed, and a `plate.unknown` variant is defined in the stylesheet but not used on any page yet.

### Named Rules
**The Crate Rule.** Every plate is square, has a 3px ink border, and carries four corner rivets. The square border is the plate's whole silhouette.

## Components

### Buttons
- **Shape:** square, with a 3px border in tag-ink (the close band uses an orange border).
- **Primary:** orange ground, ink label, 16px 24px padding, Archivo 800 17px uppercase at 0.06em. An inline SVG arrow (stroke 3) may trail after a 12px gap.
- **Hover / Focus:** a 3px currentColor outline offset by 3px; focus-visible uses the global 3px orange ring.
- **Disabled** (`aria-disabled="true"`): blocked-grey ground, ink text and border, `not-allowed` cursor, and a faint 45° dark stripe. This is the unpublished download.

### Chips
- **Style:** 2px ink border, 6px 12px padding, Archivo 700 15px, with generated straight quotes around the text.
- **State:** inside an off reach card, chips are dashed and use ink-2 text.

### Cards / Containers
- **Plate:** a white face, 3px border, rivets, 18px 20px padding, 128px minimum height, and a column of name / state / note with a 6px gap. Variants: **blocked** (tonal 45° stripe, note in full ink), **action** (an orange link plate with an arrow; 3px outline on hover), and **unknown** (dashed border, defined only). Below 480px a plate drops its minimum height and tightens to 14px padding.
- **Reach card:** a white face, 3px border, 22px padding. It holds an Anton source name, a state label and a row of chips. Cards stack with 18px between them.
- **Status panel:** a white face, 3px border, rivets, 22px 24px padding, held to the measure. It holds an Anton headline and the disabled download.
- **Spec list:** a facts list framed as a plate, with a 3px border, rivets and inner rules in blocked grey.
- **Door:** a cotton panel inside the ruled doors grid, with an Anton h3 and a bulleted list.
- **Shadow strategy:** none (see Elevation & Depth).

### Navigation
- **Header:** the brand (34px icon, Archivo 800 16px uppercase at 0.04em) on the left and quoted nav links on the right. It wraps when space runs out.
- **Links:** Archivo 700 15px uppercase at 0.06em, no underline. The current page gets a 3px orange underline. Below 480px links drop to 13px at 0.02em.
- **Footer:** small ink-2 text above a 1px currentColor rule. It inverts when it follows the close band.
- **Skip link:** an orange tab that appears at the top left on focus.

### Zip-tie (signature)
An 18 × 44px orange tag with a 2px ink border and a cotton eyelet. It hangs 16px above the top-right corner of a plate or reach card whose reading is on, resting at 12°. Motion: with `prefers-reduced-motion: no-preference`, it swings once on load (1.6s, `cubic-bezier(.16, 1, .3, 1)`, 0.35s delay, -16° → 18° → 12°). With reduced motion it simply rests at 12°. This is the only motion on the site.

### Hazard stripe (signature)
A full-bleed 18px band of `repeating-linear-gradient(45deg)` alternating stripe-a and stripe-b every 14px. It is decorative (`role="presentation"`) and is used only as a cut (see the Cut Rule).

## Do's and Don'ts

### Do:
- **Do** set display and state words in Anton capitals inside generated straight quotes (the `q` class), and hang the opening quote with the 16px-from-edge clamp.
- **Do** hang the zip-tie only on a plate or card whose reading is on, and keep its single swing behind `prefers-reduced-motion: no-preference`.
- **Do** build containers as square plates with a 3px ink border, adding the four rivets to plates, status panels and spec lists.
- **Do** use the full black-and-white hazard stripe only as a section cut; show blocked states with the tonal 45° stripe.
- **Do** keep orange for on, the one primary action, focus and selection, with ink text on it in both modes.
- **Do** define every color as a custom property and give it a value in both the `prefers-color-scheme: dark` block and the `data-theme="dark"` block.
- **Do** self-host fonts as WOFF2 with `font-display: swap`, and keep the site free of scripts, cookies and analytics.

### Don't:
- **Don't** add shadows, blur or rounded containers. The rivets and the zip-tie are the only round forms.
- **Don't** put a zip-tie on an off, blocked or unknown reading, or on the action plate.
- **Don't** use orange as a text color or as decoration.
- **Don't** type quote characters into display copy. The stylesheet generates them.
- **Don't** add motion beyond the tie swing.
