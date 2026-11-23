# Kesta

**An interval-training coach for cardiovascular fitness.** Kesta plans the right session for you, guides you through it hands-free, and adapts as you go: on your iPhone, and on SPECS AR glasses.

> Status: in active development for #BuildHybridAI 2026 (Firebase) and Learn AR with SPECS (Snap). This README grows as features land.

## Why

VO2 max is one of the strongest measurable predictors of long-term health, and interval training is the most time-efficient way to raise it. But doing intervals well is hard:
- picking the right session for your level and your week
- hitting the right intensity
- knowing when each rep starts and ends while you're breathing hard
- progressing without burning out

Kesta handles all of that, on any cardio: running, cycling, rowing, ski erg, elliptical or air bike.

## What it does

- **A plan that fits you.** About 2 minutes of onboarding gives you a 6–12 week block built on proven interval formats (such as the Norwegian 4 × 4) and sized to your current fitness and schedule.
- **Guided sessions.** Voice cues, haptics and a glanceable live view show target vs. actual effort.
- **Adapts mid-workout, even offline.** If your heart rate runs high, Kesta rewrites your remaining intervals in real time *on the device*.
- **Talk to your plan.** For example: "I'm travelling next week, hotel gym only." Kesta previews the exact changes before applying them.
- **Honest progress.** VO2 max estimates always show their source (benchmark test, Apple Health or estimate). We never invent a number.
- **Eyes-up on SPECS.** A Lens shows your interval, countdown and heart rate in your field of view.

## How Kesta uses Firebase AI Logic hybrid inference

Kesta runs on iOS 27, where Apple's Foundation Models framework accepts third-party models. Firebase AI Logic's `GeminiLanguageModel` and Apple's on-device model share one API (`LanguageModelSession`) and one typed output schema. Kesta's `HybridRouter` sends each request to the right model, based on the task, whether the on-device model is available, prompt size, app state and connectivity. If the first choice fails, it falls back to the other. The split follows the moment:

| Moment | Preferred path | Why |
|---|---|---|
| Mid-session adaptation and cues | On-device | Instant, works with no signal, heart-rate data stays on the phone |
| Post-session debrief | On-device | Private health data; no network needed after a trail run |
| Quick plan edits | On-device, falling back to the cloud | Fast. Larger edits fall back automatically. |
| Building a full training block | Cloud, falling back to on-device | Needs more reasoning and context than the on-device model allows |

All AI output is typed, structured data that a deterministic safety layer checks against training rules ([docs/TRAINING.md](docs/TRAINING.md)) before the user sees it. Kesta also uses Firebase Authentication, Cloud Firestore, App Check and Remote Config. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Repository layout

```
.                 SPECS Lens: Lens Studio project (Assets/, Packages/, kesta.esproj)
devpost/          Lens planning docs (Devpost Learn skill pack)
ios/              Kesta iPhone app (SwiftUI, iOS 27+)
shared/           Session format shared by the iPhone app and the Lens
firebase/         Firestore rules, Remote Config template
docs/             Product, training model, architecture, plan
```

## Build and run

Instructions are added as each part lands:
- **iPhone app:** see `ios/README.md`.
- **Lens:** open `kesta.esproj` in Lens Studio 5.25+ and press Preview.

## License

[Apache-2.0](LICENSE)
