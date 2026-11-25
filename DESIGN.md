---
name: Kesta (iPhone)
description: A quiet training log that coaches. Monochrome paper and ink, mono numerals, one signal colour for what is happening now.
colors:
  ground: "#F4F4F2"
  ground-dark: "#0B0B0B"
  surface: "#FFFFFF"
  surface-dark: "#171717"
  ink: "#111111"
  ink-dark: "#F2F2EF"
  ink-muted: "#6B6B67"
  ink-muted-dark: "#9A9A95"
  ink-faint: "#A9A9A4"
  ink-faint-dark: "#5E5E5A"
  hairline: "#E4E4E0"
  hairline-dark: "#2A2A2A"
  signal: "#F0441B"
  signal-dark: "#FF5B33"
  effort-recovery: "#DADAD6"
  effort-recovery-dark: "#353533"
  effort-easy: "#B9B9B4"
  effort-easy-dark: "#5A5A57"
  effort-steady: "#8C8C87"
  effort-steady-dark: "#8C8C87"
  effort-hard: "#4E4E4B"
  effort-hard-dark: "#C2C2BE"
  effort-very-hard: "#111111"
  effort-very-hard-dark: "#F2F2EF"
typography:
  figure:
    fontFamily: "SF Mono"
    weight: 300
    use: "Big numbers: the countdown, VO2 max, stats"
  numeral:
    fontFamily: "SF Mono"
    weight: 400
    use: "Inline numbers, dates, durations, short labels"
  unit:
    fontFamily: "SF Mono"
    size: "caption"
    use: "Lowercase unit under a value: min, reps, bpm"
  title:
    fontFamily: "SF Pro"
    weight: 600
    use: "Screen and session titles"
  body:
    fontFamily: "SF Pro"
    weight: 400
    use: "Prose: purpose lines, coach notes, explanations"
---

# Design System: Kesta (iPhone)

## Overview

Kesta looks like a well-kept training log: soft paper, black ink, numbers set in mono. It is calm until a session starts, then it turns dark and high contrast, readable at arm's length mid-rep.

The tone: one big mono number with a lowercase unit under it, a soft ground, itemised content laid out like a receipt (mono labels, dotted rules, hairline charts).

Three rules carry most decisions:

1. **Monochrome first.** Ink, greys and the ground do almost all the work. Effort is a grey ramp plus height, always with its word.
2. **One signal colour.** Vermilion marks only what is happening now: the live rep, today, the VO2 max target, a change the coach just made. If two things on a screen are vermilion, one is wrong.
3. **Numbers in mono, words in sans.** Durations, heart rates, dates, reps and units use SF Mono. Titles and prose use SF Pro. Both follow Dynamic Type.

## Colour

All values live in `ios/Kesta/Kesta/Resources/Assets.xcassets` with light and dark variants. Feature code uses `KestaColor` only (`DesignSystem/Tokens.swift`).

| Token | Use |
|---|---|
| `ground` | Behind everything |
| `surface` | Cards and grouped rows, used sparingly |
| `ink` | Primary text, numbers, primary buttons (black on light, white on dark) |
| `inkMuted` | Secondary text and unit labels |
| `inkFaint` | Empty tracks, done steps in a live strip |
| `hairline` | Dividers and progress tracks |
| `signal` | What is happening now. Never decoration |
| `effort*` | The five effort levels, a grey ramp from light to ink |

## Typography

| Role | Token | Notes |
|---|---|---|
| Countdown | `.system(size: 112, weight: .light, design: .monospaced)` | Scales down to fit; `numericText` transition |
| Figures | `Font.figure(_:)` | Light SF Mono, for headline stats |
| Inline numbers | `Font.numeral(_:)` | Dates ("Thu 26"), durations ("28′"), labels |
| Units | `Font.unit` | Lowercase mono caption under a value |
| Titles | `.largeTitle.weight(.semibold)` | Session names, screen titles |
| Prose | `.body` | Purpose lines, coach notes |

No weight above semibold. No letter-spaced uppercase eyebrows.

## Layout

- 20 pt side margin (`Spacing.page`). Spacing scale 4, 8, 12, 16, 24, 32, 48.
- Lists are hairline rows on the ground, not stacks of cards. A card (`.card()`) is for one grouped thing: the fitness numbers, a coach note.
- Stats sit in a row: value over lowercase unit (`Stat`).
- At accessibility sizes, rows stack vertically (`SessionRow`), and the week strip caps its own size.

## Components

- **Structure strip** (`StructureStrip`): the session's shape, one bar per step, width by time, height and grey by effort. In a live session the current step turns signal and a hairline marks the position.
- **Effort meter** (`EffortMeter`): five small bars filled to the level. Always paired with or labelled by the effort word.
- **Primary button**: full-width ink capsule, 56 pt, press scale 0.98. **Secondary**: surface capsule with a hairline.
- **Source badge**: mono caption with an icon, "on device", "cloud · model", "built-in rules", on every AI output.
- **Dotted rule** (`DottedRule`): the receipt divider, for itemised content (steps, reps).
- **Live controls**: three 76 pt tiles, the middle one (pause) in ink.

## App icon

The 4 × 4 interval profile: grey recoveries, ink work reps, one rep in the signal colour, on the paper ground (dark and tinted variants too). Rendered by `ios/Tools/RenderAppIcon.swift`; never edit the PNGs by hand.

## Session mode

The live session and its debrief are always dark. The countdown is the largest thing on screen; the step name sits above in signal during work, muted otherwise; heart rate sits at the bottom with a "demo" tag whenever it is simulated. Haptics: heavy at each step change, light on the last three seconds, warning when the coach changes the session.

## Motion

- One spring (`Animation.kesta`, 0.4 s, bounce 0.1) for state changes, one fade (`Animation.kestaFade`, 0.2 s) for content swaps.
- Numbers change with `.contentTransition(.numericText())`.
- Press feedback is a 0.97–0.98 scale, 150 ms.
- Nothing animates on appear except the plan-building strip. Every animation is skipped with Reduce Motion.

## Copy

Calm, short, specific. Numbers over adjectives. No exclamation marks, no hype, no guilt. Labels are lowercase mono where they sit under a number. Follow the unslop-ui rules: no eyebrows, no decorative icons, no subtitle under every heading.

## Don't

- Don't use colour to mean effort. Use the grey ramp, height and the word.
- Don't add a second accent colour.
- Don't put Liquid Glass on content. It is for navigation chrome and the close button only.
- Don't show a heart rate, zone or VO2 max without its source.
