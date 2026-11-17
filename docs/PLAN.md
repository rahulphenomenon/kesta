# Build Plan

Dates are 2026. Update the status column as work lands, and keep this file honest.

## iPhone app → Firebase #BuildHybridAI (due Mon Nov 30, 2 PM PT)

| Dates | Milestone | Done when | Status |
|---|---|---|---|
| Nov 17 | Foundations | Product, training, architecture and hackathon docs; agent instructions; license | in progress |
| Nov 18 | Skeleton | Xcode project in `ios/` builds and runs; Firebase configured (Auth anonymous, Firestore, App Check debug, Remote Config); hybrid "hello" call shows the on-device/cloud badge in the Simulator | |
| Nov 19 | Domain core | `TrainingKit` models, interval grammar, `TrainingRules` (zones, formulas, progression and safety clamps) with unit tests | |
| Nov 20–21 | Plan generation | Onboarding flow; cloud block outline plus on-device week detail; progressive plan reveal; Firestore persistence; week view and Today | |
| Nov 22–23 | Session engine | Interval state machine, voice and haptics, demo HR signal, GPS (simulated route), live screen, crash-safe state | |
| Nov 24 | Mid-session adaptation | Triggers, then rules, then the on-device coach phrasing it; works in airplane mode | |
| Nov 25 | Debrief and adapt | Effort check, summary, coach note, post-session plan adjustment | |
| Nov 26 | Edit by talking | Plain-language edits produce a change preview, apply, undo; hybrid routing | |
| Nov 27 | Benchmarks and progress | Cooper, 1.5-mile and ramp test; VO2 max chart with sources; fitness band | |
| Nov 28 | Polish | Design pass, accessibility pass, edge cases, performance; P1 items if time allows (Live Activity, Health write-back) | |
| Nov 29 | Ship | Repo public with README; video recorded, edited and uploaded; Devpost form submitted by 6 PM PT | |
| Nov 30 | Buffer | Fixes only, before 2 PM PT | |

## Lens → Learn AR with SPECS (due Mon Dec 7, 5 PM ET)

| Dates | Milestone | Done when | Status |
|---|---|---|---|
| Nov 17–18 | Plan | The user runs `plan-lens`; `devpost/design-brief.md` is approved | |
| Nov 18–19 | First build | CLAD builds the brief; LEAF tests for each done criterion run in the preview | |
| Nov 20–Dec 2 | Iterate | Review in the preview against the brief's "After the build" checks; design notes, then fixes; align the session format with iOS | |
| Dec 3 | Live review | Submit for the live project review; apply the feedback | |
| Dec 4–5 | Polish and video | Preview recording, design-process segment, edit | |
| Dec 6 | Ship | Devpost form submitted by 6 PM ET | |
| Dec 7 | Buffer | Fixes only, before 5 PM ET | |

## Decisions log

- **2026-11-17:**
  - Product name: Kesta. One public monorepo for both entries; Apache-2.0.
  - iOS only, with no web companion.
  - Apple Watch is deferred but designed for, through device-neutral session sources and displays.
  - All sensors are simulated for demos (demo signals mode, clearly labeled). On-device inference is demoed in the Simulator (this Mac has Apple Intelligence); cloud fallback is demoed on a real iPhone without Apple Intelligence.
  - No Google quota account for now; reconsider by Nov 25 only if a feature needs it.
  - All effort goes to the current Specs round.
  - **Hybrid AI uses the native iOS 27 integration.**
    - It runs on Firebase Apple SDK 13.2+ (latest), with `GeminiLanguageModel` inside Apple's `LanguageModelSession` alongside `SystemLanguageModel`, routed by our `HybridRouter`. Deployment target: iOS 27.
    - We rejected pinning the SDK to 12.19.x for the removed `HybridModel`. That is an interim API Firebase dropped in 13.0 (2026-10-07, before the hackathon opened); building on it would be dead-end tech debt for a real app. Firebase's own Foundation Models guide (updated 2026-11-16) is the go-forward path.
  - On-device inference is limited while the app is in the background. Mid-session coaching therefore uses a session playbook prepared on-device at session start (it works while locked and offline). Fresh on-device lines are generated while the app is in the foreground.
