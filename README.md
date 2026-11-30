<div align="center">

<img src="docs/media/app-icon.png" width="128" alt="Kesta app icon">

# Kesta

**Improve your VO2 max with AI-powered coaching.**

[![Join the Kesta beta on TestFlight](https://img.shields.io/badge/TestFlight-Join%20the%20beta-0A84FF?logo=apple&logoColor=white)](https://testflight.apple.com/join/vwFAxmBH)
&nbsp;
![iOS 27](https://img.shields.io/badge/iOS-27-black?logo=apple)
&nbsp;
![Firebase AI Logic](https://img.shields.io/badge/Firebase-AI%20Logic%20hybrid-FFCA28?logo=firebase&logoColor=black)
&nbsp;
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

<img src="docs/media/hero-strip.png" width="860" alt="Three Kesta screens: Coach Kai's welcome, Kai easing a workout mid-rep, and the workout receipt with the route on a map">

<sub>Built for <b>#BuildHybridAI 2026</b> with Firebase AI Logic. The repo also holds Kesta's SPECS Lens.</sub>

</div>

<!-- VIDEO: demo video (YouTube, under 3 minutes) goes here -->

## Why

VO2 max is one of the best predictors of long-term health, and interval training is the quickest way to raise it. It's also easy to get wrong. You need the right session for your fitness and your week, the right effort on each rep, someone keeping count while you're out of breath, and a plan that builds without wearing you down.

Kesta takes care of that on whatever cardio you do: running, cycling, rowing, ski erg, elliptical, air bike, walking or swimming. Coach Kai plans your training, talks you through each workout and adjusts as you go. The safety calls are made by Kesta's training rules, which live in plain code.

## At a glance

- **Hybrid AI that keeps working offline.** Every AI feature runs through Apple's `LanguageModelSession`. With signal it uses Gemini 4 Hydrogen. Without signal, Apple's on-device model takes over, so Kai doesn't go quiet halfway through a run.
- **You can talk to Kai mid-workout.** Say "I slept badly", "my knee hurts", "skip this" or "I'm done", and the session adapts while Kai answers out loud.
- **The AI suggests, the rules decide.** Models choose from options the training rules allow. VO2 max values, heart-rate zones and safety limits come from code and published formulas, and every reply shows which model wrote it.
- **It's a conversation from day one.** Setting up, changing your plan and reviewing a workout all happen in a chat with Kai.

## Core features

### 1. Conversational onboarding

Setting up Kesta feels like texting a coach. Kai asks about your goal, what you train on, how many days you have, and a few safety questions. Your VO2 max comes from Apple Health if it's there. If not, Kai estimates it and tells you it's an estimate. A couple of minutes later you have a 6 to 12 week plan built from well-studied interval formats, with a fitness test at the start and the end.

<!-- RECORDING: conversational onboarding video goes here -->

<p align="center">
  <img src="docs/media/onboarding-welcome.png" width="260" alt="Coach Kai says hello in a chat, with a chart of Zone 2 and interval weeks raising VO2 max">
  <img src="docs/media/onboarding-vo2.png" width="260" alt="Kai asks how to set your starting VO2 max: estimate it, a 12-minute run, a 1.5-mile run or a lab test">
  <img src="docs/media/plan-reveal.png" width="260" alt="The plan Kai built: VO2 max now and the target at week 8, then week 1's sessions">
</p>

### 2. AI-powered guided workouts

Kai talks you through every session, so you never have to look at your phone. You hear what's coming, when each rep starts and how hard to go. The voice cues are generated with Gemini text-to-speech before you start and saved on your iPhone, so they play on time with no signal. With heart-rate AirPods or a chest strap, Kai nudges you back into range, and if your heart rate stays high the rules shorten the reps that are left.

You can also just talk to Kai. Tap Coach and say "I slept badly" or "my knee is flaring up". With signal, Gemini 4 Hydrogen works out what you mean. Without it, Apple's on-device model does the same job, so this works on a trail or in a basement gym too. Either way the model picks from the changes the rules allow and decides how big the change should be within their limits. Pain or feeling unwell ends the hard part of the workout, and nothing ever makes a session harder. "Skip this" and "I'm done" work as well, and short commands like those happen instantly.

When you finish, you get a receipt: what you did against the plan, your route on a map, distance and pace, and heart rate if you wore a sensor.

<p align="center">
  <img src="docs/media/mid-workout.gif" width="300" alt="Mid-rep on a rowing machine: tap Coach, say it's too hard, and Kai makes the remaining reps 15% shorter, on device">
</p>
<p align="center"><sub>"Too hard" mid-rep. Kai answers on device and the rest of the session shrinks to fit.</sub></p>

<!-- RECORDING: a live session on an iPhone, speaking to Kai mid-workout -->

<p align="center">
  <img src="docs/media/session-detail.png" width="260" alt="A 2 x 4 minute interval session: its shape, 24 minutes, hard, and each part explained">
  <img src="docs/media/live-coach.png" width="260" alt="Mid-rep, the athlete says they slept badly. Kai, on device, makes the remaining reps one level easier">
  <img src="docs/media/debrief-map.png" width="260" alt="The workout receipt with the route on a map, distance, pace and each rep">
</p>
<p align="center"><sub>Captured in the Simulator with a simulated GPS route. Cloud coaching was off, so Kai's reply came from the on-device model.</sub></p>

### 3. A personal trainer in your pocket

The Coach tab is one long conversation with Kai, who knows your profile, your plan, your recent workouts and your fitness. In the cloud, Gemini runs as an agent with tools to look all of that up. Tell Kai "I'm on vacation next week and can only train on Wednesday" and it moves your most important session to Wednesday, drops the ones you can't fit instead of cramming them in, and makes your first hard session back a little easier. The rules check the change, it's applied straight away, and you can undo it with one tap.

After every workout Kai looks at how it went and how it felt, tells you what that means in plain words, and adjusts what comes next. Progress tracks your VO2 max over time and labels where each number came from: a fitness test, Apple Health or an estimate.

<p align="center">
  <img src="docs/media/coach-plan-change.gif" width="300" alt="Asking Kai to move today's session to tomorrow: Kai reads the profile and sessions, then applies the change with Undo, on device">
</p>
<p align="center"><sub>"Can I move today's session to tomorrow?" Kai checks your plan and history, and the change is applied with Undo.</sub></p>

<p align="center">
  <img src="docs/media/coach-vacation.png" width="260" alt="Kai's reply and a plan change card: away Mon 7 to Sun 13, training Wednesday, applied, with Undo">
  <img src="docs/media/kai-note.png" width="260" alt="After the workout, Kai explains how it went and what changes next">
  <img src="docs/media/plan-tab.png" width="260" alt="The Plan tab: eight weeks at a glance and a banner saying the plan changed, with Undo">
</p>

## How Kesta uses Firebase AI Logic hybrid inference

On iOS 27, Apple's Foundation Models framework can run third-party models, and Firebase AI Logic's **`GeminiLanguageModel`** is one of them. That means Kesta talks to Apple's on-device model and to Gemini through the same API, `LanguageModelSession`, with the same prompts and the same `@Generable` output types.

```swift
let ai = FirebaseAI.firebaseAI(backend: .googleAI())          // App Check enforced
let cloud = ai.geminiLanguageModel(name: config.cloudModel)     // model name from Remote Config
let onDevice = SystemLanguageModel.default

// HybridRouter picks the model for each attempt, then:
let session = LanguageModelSession(model: chosen, instructions: task.instructions)
let response = try await session.respond(to: task.prompt, generating: TaskOutput.self)
```

- **`HybridRouter`** picks a model for each attempt. It looks at the task's routing policy, whether the on-device model is available, whether the prompt fits its context window, whether the app is in the foreground, and whether there's a network. If the first choice fails or times out, it tries the other model, then falls back to Kesta's rules. The app shows which one answered in a small badge, such as "on device".
- **Gemini first, the phone as backup.** Building the plan, the Coach tab, mid-workout replies and post-workout notes all try Gemini 4 Hydrogen first and switch to Apple's on-device model when there's no signal or the cloud is slow. Remote Config can flip any task to on-device first without an app update.
- **Tool calling.** In the Coach tab, Gemini gets tools to read your profile, plan, recent workouts and fitness, and one tool to suggest a plan change, `propose_plan_change`. It can't change anything by itself.
- **Structured output, then rules.** Model output is always typed, and `TrainingRules` ([docs/TRAINING.md](docs/TRAINING.md)) checks it before you see it. The model chooses within limits the rules set, code builds every session, and no model ever produces a VO2 max value, a heart-rate zone or a safety threshold.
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
