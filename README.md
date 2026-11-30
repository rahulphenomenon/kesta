<div align="center">

<img src="docs/media/app-icon.png" width="128" alt="Kesta app icon">

# Kesta

**An interval-training coach that plans your cardio, talks you through every session, and keeps coaching with no signal.**

[![Join the Kesta beta on TestFlight](https://img.shields.io/badge/TestFlight-Join%20the%20beta-0A84FF?logo=apple&logoColor=white)](https://testflight.apple.com/join/vwFAxmBH)
&nbsp;
![iOS 27](https://img.shields.io/badge/iOS-27-black?logo=apple)
&nbsp;
![Firebase AI Logic](https://img.shields.io/badge/Firebase-AI%20Logic%20hybrid-FFCA28?logo=firebase&logoColor=black)
&nbsp;
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

<img src="docs/media/hero-strip.png" width="860" alt="Three Kesta screens: Coach Kai's welcome, a plan change from the Coach tab with Undo, and today's session">

<sub>Built for <b>#BuildHybridAI 2026</b> with Firebase AI Logic. The repo also holds Kesta's SPECS Lens.</sub>

</div>

<!-- VIDEO: demo video (YouTube, under 3 minutes) goes here -->

## Why

VO2 max is one of the strongest measurable predictors of long-term health, and interval training is the most time-efficient way to raise it. Doing intervals well is hard, though: picking the right session for your level and your week, hitting the right effort, knowing when each rep starts while you're breathing hard, and progressing without burning out.

Kesta does that part for you, on any cardio: running, cycling, rowing, ski erg, elliptical, air bike, walking or swimming. Coach Kai plans it, talks you through it and adapts it. Kesta's training rules, written in code, decide what is safe.

## At a glance

- **Hybrid by design.** Every AI moment runs through one API, Apple's `LanguageModelSession`, on Gemini 4 Hydrogen with signal and Apple's on-device model without. The coach never goes silent mid-workout.
- **A coach you can talk to while you train.** Say "I slept badly", "my knee hurts", "skip this" or "I'm done", and the session changes at once, out loud.
- **AI proposes, rules decide.** Models pick from changes Kesta's training rules allow. They never invent VO2 max values, zones or safety limits, and every answer shows which model gave it.
- **Conversational from the first screen.** Onboarding, plan changes and post-session notes are all one conversation with Coach Kai.

## What makes Kesta different

### 1. A conversation, not a form: onboarding with Coach Kai

An iMessage-style chat with Kai builds your plan in about two minutes: your goal, what you can train on, your week, and a short safety check. Kai reads your VO2 max from Apple Health, or estimates it from your answers and says so. The plan that comes back is a 6–12 week block built on proven interval formats, with a fitness test at the start and the end.

<p align="center">
  <img src="docs/media/onboarding-welcome.png" width="260" alt="Coach Kai says hello in a chat, with a chart of Zone 2 and interval weeks raising VO2 max">
  <img src="docs/media/onboarding-vo2.png" width="260" alt="Kai asks how to set your starting VO2 max: estimate it, a 12-minute run, a 1.5-mile run or a lab test">
  <img src="docs/media/plan-reveal.png" width="260" alt="The plan Kai built: VO2 max now and the target at week 8, then week 1's sessions">
</p>

<!-- RECORDING: conversational onboarding (Kai's messages animating in, connecting Apple Health, the plan arriving) -->

### 2. Talk to your coach mid-workout, even offline

Tap Coach mid-session and say how you feel: "I slept badly", "my knee is flaring up". With signal, Gemini 4 Hydrogen reads what you mean. Without it, Apple's on-device model does, so Kai still answers on a trail or in a basement gym. The model only picks from changes Kesta's rules allow: pain or feeling unwell ends the hard work, and nothing ever makes a session harder. The model also sizes the change (a little shorter, a minute more rest, a rep fewer) within the rules' limits. The rest of the session changes at once, and Kai answers out loud. "Skip this" and "I'm done" work by voice too, and short, clear commands act instantly without waiting for a model.

<!-- RECORDING: live session, talking to Kai mid-workout ("I slept badly") and the remaining reps changing -->

### 3. The Coach tab: one conversation that can change your plan

The Coach tab is one ongoing conversation with Kai. Gemini works as an agent with tools over your profile, plan, recent sessions and fitness. Say "I'm on vacation next week and can only train Wednesday": Kai proposes one change, the rules check it (your key session moves to Wednesday, the rest are skipped rather than crammed in, the first hard session back eases in), and it applies at once, with Undo. Offline, the on-device model handles the same requests over the same facts.

<p align="center">
  <img src="docs/media/coach-vacation.png" width="260" alt="Kai's reply and a plan change card: away Mon 7 to Sun 13, training Wednesday, applied, with Undo">
  <img src="docs/media/plan-tab.png" width="260" alt="The Plan tab: eight weeks at a glance and a banner saying the plan changed, with Undo">
</p>
<p align="center"><sub>Captured in the Simulator with cloud coaching off: this reply came from Apple's on-device model.</sub></p>

### 4. The plan and the session

Every day has one clear session. Kai's voice cues are voiced by Gemini text-to-speech and cached on the iPhone before you start, so no cue waits on the network; offline, the iPhone's own voice reads them. With heart-rate AirPods or a Bluetooth strap (through Apple Health), Kai nudges you back into range, and if your heart rate runs high the rules shorten the remaining reps on their own. Distinct haptics mark work and rest, and the session lives on the Lock Screen and in the Dynamic Island.

<p align="center">
  <img src="docs/media/today.png" width="260" alt="Today: Kai's note on the 12-minute run test, the session shape, 27 minutes, very hard">
</p>

<!-- RECORDING: a guided session with Kai's voice cues and live heart rate -->

### 5. Kai after every session

When you finish, Kai tells you what the session did and what changed next and why. The rules adjust your next session from how it went and how it felt; Kai explains it in plain words. Progress shows VO2 max over time with its source (fitness test, Apple Health or estimate). Kesta never invents a number.

<!-- RECORDING: the session receipt and Kai's note on what changed -->

## How Kesta uses Firebase AI Logic hybrid inference

On iOS 27, Apple's Foundation Models framework accepts third-party models. Firebase AI Logic's **`GeminiLanguageModel`** conforms to Apple's `LanguageModel` protocol, so Apple's on-device model and Gemini in the cloud run through **one API**, Apple's `LanguageModelSession`, with the same `@Generable` structured output and the same prompts.

```swift
let ai = FirebaseAI.firebaseAI(backend: .googleAI())          // App Check enforced
let cloud = ai.geminiLanguageModel(name: config.cloudModel)     // model name from Remote Config
let onDevice = SystemLanguageModel.default

// HybridRouter picks the model for each attempt, then:
let session = LanguageModelSession(model: chosen, instructions: task.instructions)
let response = try await session.respond(to: task.prompt, generating: TaskOutput.self)
```

- **`HybridRouter`** decides per attempt from the task's routing policy, on-device availability, whether the prompt fits the on-device context window, whether the app is in the foreground, and network reachability. If the first choice fails or times out, it falls back to the other model, then to Kesta's rules. Every result records which model answered, and the app shows it as a small badge ("on device").
- **One model in the cloud, one on the phone.** Every task (building the block, the Coach tab, talking mid-workout, the post-session note) prefers Gemini 4 Hydrogen and falls back to Apple's on-device model the moment there's no signal or the cloud is slow, then to Kesta's rules. Remote Config can move any task to on-device first without an app update.
- **Tool calling.** The Coach tab gives Gemini tools over profile, plan, recent sessions and fitness, plus one write, `propose_plan_change`, which only proposes.
- **Structured output, then rules.** Every model output is typed. A deterministic rules layer (`TrainingRules`, [docs/TRAINING.md](docs/TRAINING.md)) checks it before anyone sees it: the model chooses inside limits the rules set, code builds every session, and models never produce VO2 max values, zones or safety thresholds.
- **App Check with App Attest** protects AI Logic on devices (the debug provider in Debug builds).
- **Remote Config** sets the cloud models, the per-task routing and the speech model, with in-app defaults so the first launch works offline.
- **Authentication** (anonymous, upgradeable with Sign in with Apple) and **Cloud Firestore** sync your plan, sessions and fitness across devices, with owner-only security rules tested against the emulator.

The full design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Tech stack

- **iPhone app:** Swift 6, SwiftUI with Liquid Glass, iOS 27, Xcode 27. Apple FoundationModels, SpeechAnalyzer, AVFoundation, HealthKit, CoreLocation, ActivityKit and Charts.
- **Firebase:** AI Logic (`GeminiLanguageModel`, Gemini 4 Hydrogen, Gemini TTS), App Check (App Attest), Remote Config, Authentication, Cloud Firestore.
- **Packages:** `TrainingKit` (formulas and rules), `CoachKit` (prompts, router, tools), `SessionKit` (the session engine), unit-tested with Swift Testing.
- **SPECS Lens:** Lens Studio, TypeScript, Spectacles Interaction Kit and UI Kit.

## Build and run

- **Try it:** [join the TestFlight beta](https://testflight.apple.com/join/vwFAxmBH) on an iPhone with iOS 27.
- **Build the iPhone app:** set up your own Firebase project and run it from Xcode 27. The steps are in [ios/README.md](ios/README.md). Firebase config and App Check debug tokens stay out of git.
- **Firestore rules tests:** `cd firebase/tests && npm install && npm test` (local emulator only).
- **SPECS Lens:** open `kesta.esproj` in Lens Studio 5.25+ and press Preview.

## Repository layout

```
ios/          Kesta iPhone app (SwiftUI, iOS 27) and its Swift packages
firebase/     Firestore rules and tests, Remote Config template
shared/       Session format shared by the iPhone app and the Lens
docs/         Product, training rules, architecture, plan, privacy
Assets/ ...   SPECS Lens: Lens Studio project at the repo root (Assets/, Packages/, kesta.esproj)
devpost/      Lens planning docs
```

## License

[Apache-2.0](LICENSE)
