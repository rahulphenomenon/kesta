# Kesta

**An interval-training coach for cardiovascular fitness.** Kesta plans the right session for you, guides you through it hands-free, and adapts as you go: on your iPhone, and on SPECS AR glasses.

> Built for #BuildHybridAI 2026 (Firebase) and Learn AR with SPECS (Snap).

## Why

VO2 max is one of the strongest measurable predictors of long-term health, and interval training is the most time-efficient way to raise it. But doing intervals well is hard:
- picking the right session for your level and your week
- hitting the right intensity
- knowing when each rep starts and ends while you're breathing hard
- progressing without burning out

Kesta handles all of that, on any cardio: running, cycling, rowing, ski erg, elliptical, air bike, walking or swimming.

## What it does

- **A plan that fits your week.** About two minutes of onboarding gives you a 6–12 week block built on proven interval formats (such as the Norwegian 4 × 4), sized to your fitness and your days, using every machine you train on, with a long day where you want it. The first and last sessions are fitness tests on whatever equipment you have.
- **Hands-free guided sessions.** Kesta talks you through each session from your plan and history (Off, Minimal or Guided), with distinct haptics for work and rest, a live view readable mid-rep, the Lock Screen and Dynamic Island, and GPS distance and pace outdoors.
- **Adapts mid-workout, even offline.** If your heart rate runs high, the rules shorten the remaining reps at once and the on-device model says why. Heart rate comes from heart-rate AirPods or a Bluetooth strap through Apple Health.
- **A receipt after every session.** The shape you planned with what you did over it, your route, and a coach's note; the rules adjust your next session from how it felt.
- **Talk to your plan.** "I'm away Monday to Wednesday", "add swimming", "only 40 minutes per session": the on-device model reads it, the rules check it, and you see every changed session before it applies, with Undo.
- **Build your own workouts** when you want to train off-plan; they count toward your week and records.
- **Honest progress.** VO2 max over time with its source (fitness test, Apple Health or estimate), best efforts from GPS, records per machine, and consistency. Kesta never invents a number.
- **Eyes-up on SPECS.** Link SPECS glasses with a six-character code; sessions go to the glasses and finished workouts come back to Kesta.
- **Never loses a session.** Sessions sync to your account, and one interrupted by a crash can be picked up where it stopped.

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

- **iPhone app:** set up Firebase and run it from Xcode 27, step by step in [ios/README.md](ios/README.md).
- **Lens:** open `kesta.esproj` in Lens Studio 5.25+ and press Preview.
- **Firestore rules tests:** `cd firebase/tests && npm install && npm test` (local emulator only).

## License

[Apache-2.0](LICENSE)
