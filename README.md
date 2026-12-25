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

<sub>Built with Firebase AI Logic. The repo also holds Kesta's SPECS Lens.</sub>

</div>

<!-- VIDEO: demo video (YouTube, under 3 minutes) goes here -->

## Why

VO2 max is one of the strongest predictors of how long and how well you live, and interval training is the fastest way to raise it. Most people never get there. A training plan is easy to find, but it can't tell you how hard this rep should feel, what to do when you slept badly, or how to fit training around a holiday. So you guess, you skip, and you stop improving.

Kesta gives you a coach for that part. Coach Kai plans your training around your life, talks you through every workout, and adjusts the plan as you go, on whatever cardio you do: running, cycling, rowing, ski erg, elliptical, air bike, walking or swimming.

## At a glance

- **Every workout is coached.** Kai tells you what's next and how hard to go, so you never have to look at your phone.
- **Your coach works anywhere.** On a trail or in a basement gym, Kai still answers, because every AI feature has an on-device fallback.
- **Your plan fits your life.** Missed a day, going on holiday, feeling off? Tell Kai and the plan changes, safely.
- **AI first, from the first message.** You set up, train and change your plan by talking to your coach.

## Core features

### 1. A coach in your ear for every workout

<p align="center">
  <img src="docs/media/session-detail.png" width="260" alt="A 2 x 4 minute interval session: its shape, 24 minutes, hard, and each part explained">
  <img src="docs/media/live-coach.png" width="260" alt="Mid-rep, the athlete says they slept badly and Kai makes the remaining reps one level easier">
  <img src="docs/media/debrief-map.png" width="260" alt="The workout receipt with the route on a map, distance, pace and each rep">
</p>

**Why it matters:** intervals only work if you hit the right effort at the right time, and that's hard to judge while you're out of breath. Kai does it for you, so every session counts.

Kai talks you through every rep: what's coming, when to go and how hard. The voice is generated with Gemini text-to-speech before you start and saved on your iPhone, so cues play on time with no signal. With heart-rate AirPods or a chest strap, Kai nudges you back into range, and if your heart rate stays high the rules shorten the reps that are left. Say "I slept badly", "my knee hurts", "skip this" or "I'm done" and the rest of the workout changes on the spot. Pain or feeling unwell ends the hard work, and nothing ever makes a session harder.

When you finish, you get a receipt: what you did against the plan, your route on a map, distance and pace, and heart rate if you wore a sensor.

### 2. A coach that works anywhere, even offline

<p align="center">
  <img src="docs/media/mid-workout.gif" width="300" alt="Mid-rep on a rowing machine: tap Coach, say it's too hard, and Kai makes the remaining reps 15% shorter, answered on device">
</p>
<p align="center"><sub>"Too hard" mid-rep, answered on the phone.</sub></p>

**Why it matters:** you train where the signal is worst: trails, parks, basement gyms, the middle of a lake. A coach that needs the internet goes quiet exactly when you need it. Every AI action in Kesta has a local fallback, so Kai always answers.

<p align="center">
  <img src="docs/media/hybrid-inference.png" width="860" alt="What you say goes to HybridRouter, which sends it to Gemini 4 Hydrogen with signal or Apple's on-device model without. Kesta's training rules check the answer, then Kai answers out loud and the plan changes.">
</p>

**How it works:** on iOS 27, Apple's Foundation Models framework can run third-party models, and Firebase AI Logic's **`GeminiLanguageModel`** is one of them. Kesta talks to Gemini and to Apple's on-device model through the same API, `LanguageModelSession`, with the same prompts and the same `@Generable` output types.

```swift
let ai = FirebaseAI.firebaseAI(backend: .googleAI())          // App Check enforced
let cloud = ai.geminiLanguageModel(name: config.cloudModel)     // model name from Remote Config
let onDevice = SystemLanguageModel.default

// HybridRouter picks the model for each attempt, then:
let session = LanguageModelSession(model: chosen, instructions: task.instructions)
let response = try await session.respond(to: task.prompt, generating: TaskOutput.self)
```

- **`HybridRouter`** picks a model for each request from the task's routing policy, network reachability, whether the prompt fits the on-device context window, and whether the app is in the foreground. If the first choice fails or times out, it tries the other model, then falls back to Kesta's rules. A small badge shows which one answered.
- **Gemini first, the phone as backup.** Building the plan, the Coach tab, mid-workout replies and post-workout notes all try Gemini 4 Hydrogen first and switch to Apple's on-device model when there's no signal or the cloud is slow. Remote Config can move any task to on-device first without an app update.
- **Tool calling.** In the Coach tab, Gemini gets tools to read your profile, plan, recent workouts and fitness, and one tool to propose a plan change. It can't change anything by itself.
- **The AI suggests, the rules decide.** Model output is always typed, and `TrainingRules` ([docs/TRAINING.md](docs/TRAINING.md)) checks it before you see it. No model ever produces a VO2 max value, a heart-rate zone or a safety threshold.
- **App Check with App Attest** protects every AI call. **Remote Config** sets the models and routing, with in-app defaults so the first launch works offline. **Authentication** and **Cloud Firestore** sync your plan, sessions and fitness across devices, with owner-only security rules.

The full design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

### 3. A personal trainer in your pocket

<p align="center">
  <img src="docs/media/coach-plan-change.gif" width="300" alt="Asking Kai to move today's session to tomorrow: Kai reads the profile and sessions, then moves it">
</p>
<p align="center"><sub>"Can I move today's session to tomorrow?"</sub></p>

<p align="center">
  <img src="docs/media/coach-vacation.png" width="260" alt="Kai's reply and a plan change card: away Mon 7 to Sun 13, training Wednesday, applied, with Undo">
  <img src="docs/media/kai-note.png" width="260" alt="After the workout, Kai explains how it went and what changes next">
  <img src="docs/media/plan-tab.png" width="260" alt="The Plan tab: eight weeks at a glance and a banner saying the plan changed, with Undo">
</p>

**Why it matters:** plans break when life happens, and a broken plan is how most people stop training. Kai keeps yours working, so you keep improving.

The Coach tab is one long conversation with Kai, who knows your profile, your plan, your recent workouts and your fitness. Tell Kai "I'm on vacation next week and can only train on Wednesday" and it moves your most important session to Wednesday, drops the ones you can't fit instead of cramming them in, and makes your first hard session back a little easier. The change is applied straight away, and you can undo it with one tap.

After every workout Kai looks at how it went and how it felt, tells you what that means in plain words, and adjusts what comes next. Progress tracks your VO2 max over time and labels where each number came from: a fitness test, Apple Health or an estimate.

### 4. AI first, from the first message

<p align="center">
  <img src="docs/media/onboarding.gif" width="300" alt="Onboarding with Coach Kai: the welcome, answering each question in the chat, and the plan arriving">
</p>

**Why it matters:** Kesta is built around your coach, not around forms and settings. From the first screen you're talking to Kai, and whenever you want to change something later, you just ask. If you'd rather do it yourself, every plan can still be edited by hand.

Kai asks about your goal, what you train on, how many days you have, and a few safety questions. Your VO2 max comes from Apple Health if it's there; if not, Kai estimates it and says so. A couple of minutes later you have a 6 to 12 week plan built from well-studied interval formats, with a fitness test at the start and the end.

## Tech stack

- **iPhone app:** Swift 6, SwiftUI with Liquid Glass, iOS 27, Xcode 27. Apple FoundationModels, SpeechAnalyzer, AVFoundation, HealthKit, CoreLocation, ActivityKit and Charts.
- **Firebase:** AI Logic (`GeminiLanguageModel`, Gemini 4 Hydrogen, Gemini TTS), App Check (App Attest), Remote Config, Authentication, Cloud Firestore.
- **Packages:** `TrainingKit` (formulas and rules), `CoachKit` (prompts, router, tools), `SessionKit` (the session engine), unit-tested with Swift Testing.
- **Payments, analytics and crash reports:** RevenueCat (`purchases-ios-spm`), PostHog (`posthog-ios`, without replay, surveys or crash capture) and Firebase Crashlytics. `ProductKit` holds the free allowance and the closed list of events; `TelemetryKit` sends them.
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
