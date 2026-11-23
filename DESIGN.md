---
name: Kesta (iPhone)
description: An interval-training coach's track-side whiteboard, kept tidy.
colors:
  board-ground: "#EDF0F2"
  board-ground-dark: "#1A1F24"
  board-panel: "#FFFFFF"
  board-panel-dark: "#252B32"
  ink: "#14181D"
  ink-dark: "#EEF1F4"
  ink-muted: "#56606B"
  ink-muted-dark: "#A3ADB8"
  hairline: "#D5DADF"
  hairline-dark: "#353C44"
  coach-ink: "#2440D6"
  coach-ink-dark: "#9EAEFF"
  accent: "#2440D6"
  accent-dark: "#4A5FF0"
  state-positive: "#1F8A52"
  state-positive-dark: "#3DBE79"
  state-caution: "#B56A00"
  state-caution-dark: "#F0A332"
  state-critical: "#CC2237"
  state-critical-dark: "#FF5A6C"
  effort-recovery: "#7F8993"
  effort-recovery-dark: "#86909A"
  effort-easy: "#1F8A52"
  effort-easy-dark: "#3DBE79"
  effort-steady: "#B57B06"
  effort-steady-dark: "#E3A92E"
  effort-hard: "#D9560F"
  effort-hard-dark: "#FF7B3D"
  effort-very-hard: "#CC2237"
  effort-very-hard-dark: "#FF5A6C"
typography:
  large-title:
    fontFamily: "SF Pro Display, -apple-system, system-ui"
    fontSize: "34px"
    fontWeight: 700
  coach-line:
    fontFamily: "SF Pro Display, -apple-system, system-ui"
    fontSize: "22px"
    fontWeight: 600
  coach-placeholder:
    fontFamily: "SF Pro Display, -apple-system, system-ui"
    fontSize: "22px"
    fontWeight: 400
  headline:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 600
  body:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 400
  label:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "15px"
    fontWeight: 600
  supporting:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "15px"
    fontWeight: 400
  trace:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "13px"
    fontWeight: 400
  notation:
    fontFamily: "SF Pro Display Condensed, -apple-system, system-ui"
    fontSize: "28px"
    fontWeight: 700
    fontFeature: "tnum"
rounded:
  capsule: "9999px"
spacing:
  xx-small: "2px"
  x-small: "4px"
  small: "8px"
  medium: "12px"
  large: "16px"
  x-large: "24px"
  xx-large: "32px"
  hit-standard: "44px"
  hit-session: "60px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.board-panel}"
    typography: "{typography.headline}"
    rounded: "{rounded.capsule}"
    height: "{spacing.hit-standard}"
  panel-row:
    backgroundColor: "{colors.board-panel}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    height: "{spacing.hit-standard}"
  coach-line:
    textColor: "{colors.coach-ink}"
    typography: "{typography.coach-line}"
  source-badge:
    textColor: "{colors.ink}"
    typography: "{typography.label}"
  section-label:
    textColor: "{colors.ink-muted}"
    typography: "{typography.supporting}"
---

# Design System: Kesta (iPhone)

Scope: the Kesta iPhone app in `ios/` only. The Specs Lens at the repo root has its own visual brief in `devpost/design-brief.md` and is not governed by this file. Values are pt (written as px, 1:1). Every colour has a light and a dark value in `ios/Kesta/Kesta/Resources/Assets.xcassets`; the `-dark` keys above are the dark appearance of the same named asset, not separate roles. Feature code reads colours only through `KestaColor` and spacing only through `Spacing` (`DesignSystem/Tokens.swift`).

## Overview

**Creative North Star: "The Track-Side Whiteboard"**

Kesta writes training the way a good coach writes it on the board beside the track: a few marker colours, every number exact. The app is that board, kept tidy. A cool enamel ground holds white writing panels (slate and graphite in dark mode); marker-black ink carries what the athlete owns; coach blue carries what the coach says and every control. It is native iOS throughout: inset grouped lists, system text styles, Liquid Glass only on chrome.

The category default, a near-black dashboard with neon rings and glowing gradients, is rejected. Depth comes from the board and its panels, not from light effects. Colour is flat, like marker on enamel.

**Key Characteristics:**
- Enamel ground, white panels, marker-black ink, one coach blue.
- SF Pro system text styles only, so everything follows Dynamic Type to AX5.
- One flat marker underline per view, on the thing to take away.
- One glass-prominent primary action, in the bottom bar.
- Status is always glyph plus words, never colour alone.

## Colors

A cool, low-chroma board with one saturated ultramarine and a flat marker set reserved for state and effort.

### Primary
- **Coach Blue, ink** (`coach-ink`): the coach's words. Light value equals the control blue; dark mode lifts it to a pale periwinkle so text holds 6.8:1 on the dark panel (7.6:1 light).
- **Coach Blue, control** (`accent`, the app `AccentColor`): tint for every control and the fill of the primary button, kept deep enough for a white label (7.6:1 light, 5.0:1 dark).

**The Split Blue Rule.** Coach blue is two tokens because one value could not serve both dark-mode text and white-label button fills. Text the coach says uses `coach-ink`; anything tappable uses `accent`. Never swap them.

### Neutral
- **Enamel Board** (`board-ground`): the ground behind everything, and the launch screen colour (`UILaunchScreen` → `BoardGround`) so launch never flashes white.
- **Writing Panel** (`board-panel`): list rows and grouped content.
- **Marker Black** (`ink`): primary text and the athlete's own data (15.6:1 light, 14.6:1 dark on ground).
- **Faded Ink** (`ink-muted`): secondary text, section headers and footers, skipped or unused routes (5.6:1 light, 7.3:1 dark on ground; 6.3:1 on the dark panel).
- **Hairline** (`hairline`): dividers.

### State
- **Positive / Caution / Critical** (`state-*`): status glyphs in diagnostic rows. In-progress uses Faded Ink. These colour glyphs, not text; the row's words carry the meaning.

### Effort markers
Five flat marker colours for interval intensity: **Recovery** (faded grey), **Easy** (green), **Steady** (ochre), **Hard** (orange), **Very hard** (red). Defined in the asset catalog; not yet used on a shipped screen. Easy shares its value with Positive, and Very hard with Critical.

**The Never-Colour-Alone Rule.** Intensity and status are always also carried by words, glyphs or shape (height, position). A colour is a second channel, never the only one.

## Typography

**Font:** SF Pro (system), via SwiftUI text styles only. No custom faces.

**Character:** Plain, legible system type; the personality lives in colour, the marker underline and condensed numerals rather than in a display face.

### Hierarchy
- **Large Title** (bold, 34): navigation title, with a subtitle that counts ready checks.
- **Coach Line** (`Font.coachLine` = title2 semibold, 22): what the coach says, in coach-ink. Idle and running placeholders use title2 regular in Faded Ink in the same slot.
- **Headline** (semibold, 17): the primary button label.
- **Body** (regular, 17): row labels in ink, row values in Faded Ink, trailing-aligned.
- **Label** (subheadline semibold, 15): source badge and route chain nodes; not-needed routes drop to regular weight.
- **Supporting** (subheadline regular, 15): status line under the coach line; section headers and footers.
- **Trace** (footnote, 13): one Faded Ink line per skipped or failed route.
- **Notation** (`Font.notation(_:)`: bold, condensed width, monospaced digits): interval numerals with real primes and × (`4 × 4′`). Defined, previewed, and used in the app icon; not yet on a shipped screen.

**The Tabular Numerals Rule.** Any number that changes in place uses monospaced digits, so columns never shift.

## Layout

Native `List` in `.insetGrouped` style, scroll background hidden so the Enamel Board shows through, rows on Writing Panel. Spacing comes only from the scale (2 / 4 / 8 / 12 / 16 / 24 / 32). Touch targets: 44 minimum, 60 for in-session controls used with a raised heart rate.

The primary action lives in a bottom `safeAreaBar`, padded 16 horizontally and 8 below, so it never covers content.

**The Stable Slot Rule.** Content that changes state reserves its largest size up front (the coach panel reserves a two-line coach line plus its summary), so the panel and list below never move between idle, running and finished.

### Accessibility sizes (AX1 to AX5)
- Segmented controls become an inline picker (segments don't grow with text).
- The readiness count moves from the nav subtitle into a section header (the subtitle doesn't cap with the title).
- The route chain turns vertical, arrows pointing down.
- `LabeledContent` rows stack label over value.
- The bottom bar caps its own text at AX1, as system bars do; content above still scales to AX5.

## Elevation & Depth

Flat. Depth is tonal: Writing Panels on the Enamel Board. No shadows, glows or gradients on content. Liquid Glass appears only on chrome: the navigation bar and the glass-prominent primary button.

**The Glass-Is-Chrome Rule.** Glass belongs to bars and the bar's action; content panels stay opaque and flat.

## Shapes

System shapes: the inset-grouped list's own corners, the capsule of the glass-prominent button, and the capsule marker stroke. No custom corner radii are defined.

## Components

### Primary button
One per screen. `.buttonStyle(.glassProminent)`, `.controlSize(.large)`, full width, headline label, tinted `accent`. While running it keeps its tint, shows a small white progress spinner beside the label, and exposes "In progress" as its accessibility value; the result is announced to VoiceOver because it appears away from the button.

### Marker underline (signature)
A flat 3 pt capsule drawn under the bottom-leading edge of a word, rotated −0.8° from its leading anchor, with 4 pt clearance. Coloured by meaning (ink, coach, or an effort colour). Decorative and hidden from VoiceOver.

**The One Mark Rule.** One marker underline per view, on the single thing the reader should take away.

### Source badge
Says which path produced an AI answer: SF Symbol in the source colour plus the source name in ink, underlined in the source colour. On device → ink (`iphone`), Cloud → coach (`cloud`), Built-in rules → Faded Ink (`list.bullet.rectangle`). Every coach output carries one.

### Route chain
The router's plan written as on the board: On device → Cloud → Built-in rules, with Faded Ink arrows. Planned routes in ink; the route that answered becomes a Source badge; skipped or failed routes are struck through in Faded Ink; routes not needed fade to regular weight Faded Ink. Horizontal by default, vertical at accessibility sizes. Read as one combined VoiceOver element.

### Status row
`LabeledContent`: label in ink, value in Faded Ink trailing, then a status glyph (`checkmark.circle.fill`, `ellipsis.circle`, `exclamationmark.triangle.fill`, `xmark.octagon.fill`) in its state colour. Rows with no tone keep an invisible glyph so values align. Glyphs change with a symbol replace transition.

### Motion
Snappy springs: 0.35 s when a run finishes, 0.25 s when it starts. The coach line enters with opacity plus an 8 pt rise. Both are disabled under Reduce Motion. A success haptic fires when a run finishes.

### App icon
"4×4" in black-weight condensed SF Pro, ink on board ground, with a Very hard marker stroke beneath; light, dark and tinted variants rendered by `ios/Tools/RenderAppIcon.swift`.

## Do's and Don'ts

### Do:
- **Do** read colours through `KestaColor` and spacing through `Spacing`; never write hex or raw numbers in feature code.
- **Do** put the coach's words in `coach-ink` at Coach Line size, and controls in `accent`.
- **Do** pair every status or effort colour with a glyph or words.
- **Do** keep one glass-prominent primary action per screen, in the bottom bar.
- **Do** verify at AX5, in dark mode, and with Reduce Motion before calling a screen done.

### Don't:
- **Don't** use one blue for both coach text and filled controls.
- **Don't** add shadows, glows or gradients to content, or glass to content panels.
- **Don't** draw more than one marker underline in a view.
- **Don't** let changing values or state shift layout; reserve the slot.
- **Don't** use a segmented control at accessibility text sizes.
