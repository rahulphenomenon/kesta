---
name: Kesta (iPhone)
description: A dark, quiet training instrument. Every session is drawn as its shape; numbers in mono, words in sans, one signal colour for what is happening now.
appearance: dark only
colors:
  ground: "#0E0E11"
  surface: "#18181C"
  raised: "#222227"
  hairline: "#2C2C32"
  ink: "#F1F0EA"
  ink-muted: "#9C9B94"
  ink-faint: "#5C5B56"
  signal: "#FF5A5F"
  effort-recovery: "#2E2E2B"
  effort-easy: "#4A4945"
  effort-steady: "#7A7972"
  effort-hard: "#B7B6AE"
  effort-very-hard: "#F1F0EA"
typography:
  display: "SF Mono, light: the one big number on a screen"
  numeral: "SF Mono, regular: durations, dates, heart rate, labels"
  unit: "SF Mono caption, lowercase: the label under a number"
  title: "SF Pro semibold: screen and session titles"
  body: "SF Pro regular: prose"
---

# Design System: Kesta (iPhone)

## The idea: the shape of the work

An interval session has a shape: an easy rise, hard blocks with gaps between, a long tail. Kesta draws that shape everywhere, and the shape is the app's signature.

- **Today:** the session's shape is the hero, edge to edge.
- **The week strip:** a tiny shape under each day, so the week reads at a glance.
- **The plan:** one row per session, each with its shape. It reads like a score.
- **The session:** the shape lights up step by step.
- **The receipt:** the debrief prints the shape as planned, with what you actually did over it.

If a screen has no shape on it, ask whether it should.

## Principles

1. **Dark only.** It is an instrument you glance at mid-rep, at 6 am and under gym lights. There is no light appearance.
2. **One number per screen.** Each screen has one big mono figure (the countdown, VO2 max, today's minutes); everything else is small.
3. **Mono numbers, sans words.** SF Mono for anything you could measure, and for lowercase labels under numbers. SF Pro for titles and prose. Both scale with Dynamic Type.
4. **One accent colour.** Coral red (`signal`) means *now* and *go*: the live step, today, the one primary button on a screen, a change the coach just made, a heart-rate nudge. Selected tabs, send buttons and the athlete's own chat bubbles stay neutral. Never decoration; one or two coral things in view at most.
5. **Grey carries effort.** Effort is a grey ramp plus height, always paired with its word. Never a rainbow.
6. **Plain rows over chrome.** Lists are hairline rows on the ground, settings are text with mono values. A card (`surface`) holds one grouped thing.
7. **Quiet until it matters.** Motion marks state changes only: a step starting, a receipt printing, a number changing.

## Colour

All colours live in `Resources/Assets.xcassets`, dark values only. Feature code uses `KestaColor` (`DesignSystem/Tokens.swift`).

| Token | Use |
|---|---|
| `ground` | Behind everything |
| `surface` | Cards, the receipt paper, grouped rows |
| `raised` | Controls on a surface: chips, segmented tracks, the pressed state |
| `hairline` | Dividers, tracks, dotted rules |
| `ink` | Primary text and numbers |
| `inkMuted` | Secondary text and units |
| `inkFaint` | Done steps, empty tracks, dashes and disabled controls. Never text someone has to read: that starts at `inkMuted` |
| `signal` | Now, and the primary button: the one action that moves you forward. Never decoration |
| `effort*` | The five levels, dark grey to ink |

## Typography

| Role | Token | Notes |
|---|---|---|
| Display | `.displayFont(size:)` | Light SF Mono, 56–160 pt, the one big number; scales with Dynamic Type up to 1.3× |
| Figures | `Font.figure(_:)` | Light SF Mono for headline stats |
| Inline numbers | `Font.numeral(_:)` | Dates, durations, labels |
| Units | `Font.unit` | Lowercase mono caption under a value |
| Titles | `.largeTitle` / `.title2` semibold | Session names, screen titles |
| Prose | `.body`, `.subheadline` | Purpose lines, coach notes |

No weight above semibold. No letter-spaced uppercase eyebrows. Mono labels are lowercase.

## Layout

- 20 pt side margin (`Spacing.page`). Spacing scale 4, 8, 12, 16, 24, 32, 48.
- The primary action sits at the bottom in a `safeAreaBar`, full width, one per screen.
- Value over lowercase unit (`Stat`), in a row that wraps at large text (`StatRow`).
- At accessibility sizes, rows stack and shapes keep their height.

## Components

- **Session shape** (`StructureStrip`): one bar per step, width by time, height and grey by effort, rounded tops (6 pt at hero size). At hero size bars shade slightly darker toward the baseline, and a shape of four steps or fewer is drawn in minute bars so a long steady block reads as time, not a slab. Sizes: hero 96–140 pt, card 64 pt, row 20 pt, week 14 pt. Live: the current step in signal, done steps faint, a hairline at the position.
- **Session row** (`SessionRow`): day in mono, the machine glyph, the name, a row-size shape, minutes. No separate effort meter: the shape is the effort.
- **Primary button:** a floating 56 pt capsule of Liquid Glass tinted `signal`, with `ground` text, interactive (it lights and flexes under the finger). One per screen. **Secondary:** a capsule of plain interactive Liquid Glass with `ink` text.
- **Toggle:** the system switch, on in `signal` (`KestaToggleStyle`).
- **Settings footers:** one short line each. Destructive rows (Delete all data, Unlink) are system red.
- **Chip:** `raised` capsule; selected is ink with ground text.
- **Receipt:** `surface` paper, mono throughout, dotted rules, a torn zigzag bottom edge. It prints in from the top once (masked reveal, 0.9 s), skipped with Reduce Motion.
- **Block receipt:** a finished block, printed the same way on Today: every session as a bar, then sessions, time and VO2 max. A change in VO2 max shows only between two values measured the same way.
- **The plan's score:** one line per week, a shape on each training day, the days' letters above. What became of a session is a glyph under its shape (done, missed, skipped, today) with a legend, never shade alone. This week's sessions come first.
- **Missed session:** muted, with the word "missed" under its name. Stated once, never red, never a count of failures.
- **Lead sentence:** Progress opens with one sentence on how it's going, before any figure. It only says what was measured.
- **Two equal answers:** a choice about someone's data is two `.secondary` buttons of the same size. Neither is the signal colour, and neither is worded as the wrong one.
- **Source badge:** mono caption with an icon on every AI output: "on device", "cloud", "built-in rules".
- **Live controls:** three 76 pt tiles (`HitTarget.sessionTile`); pause in ink. Every other control on the live screen is at least 64 pt (`HitTarget.session`).

## Motion

- `Animation.kesta` (spring, 0.4 s, bounce 0.1) for state changes, `Animation.kestaFade` (0.2 s) for swaps.
- Numbers change with `.contentTransition(.numericText())`.
- Press: 0.97–0.98 scale, 150 ms.
- Signature moments: the plan's shapes drawing in once when the plan is revealed; the receipt printing; the live step lighting up. Everything is skipped with Reduce Motion.

## Copy

Calm, short, specific. Numbers over adjectives. No exclamation marks, no hype, no guilt. Follow unslop-ui: no eyebrows, no decorative icons, no subtitle under every heading.

## Don't

- Don't add a light appearance or a second accent.
- Don't use colour to mean effort.
- Don't put Liquid Glass on content: navigation chrome, floating buttons and the close button only.
- Don't show a heart rate, zone or VO2 max without its source.
