# Hackathon Submissions

Kesta is entered in two hackathons. This file is the source of truth for the rules we must satisfy. Re-check the live pages before submitting.

| | #BuildHybridAI 2026 (Firebase) | Learn AR with SPECS, Round 2 (Snap) |
|---|---|---|
| Site | firebasehybridaihackathon.devpost.com | learn-specs.devpost.com |
| What we submit | The Kesta iPhone app (`ios/`) | The Kesta Lens (repo root Lens Studio project) |
| Deadline | **Mon 2026-11-30, 2:00 PM PT** | **Mon 2026-12-07, 5:00 PM ET** |
| Internal deadline | Submitted by **Sun 2026-11-29, 6:00 PM PT** | Submitted by **Sun 2026-12-06, 6:00 PM ET** |
| Category | **Best iOS App** (and automatically eligible for Grand Prize / runners-up) | Single overall ranking (1st / 2nd / 3rd) |
| Judging | Tech implementation, Design, Potential impact, Quality of idea (equal weight, 1–5 each) | Design, Technical implementation, Innovation, Presentation (equal weight) |

---

## Firebase #BuildHybridAI: requirements checklist

**Build**
- [x] A Gen AI app using **Firebase AI Logic hybrid inference** on iOS. Apple Foundation Models runs on-device, and Gemini runs in the cloud through Firebase AI Logic's `GeminiLanguageModel` (SDK 13, the native iOS 27 integration).
  - The submission text should explain *why*: 13.0 replaced the interim `HybridModel` API that the older docs show, and Kesta uses the current integration with a context-aware router.
- [x] **App Check** enabled and enforced for AI Logic. Debug tokens are accepted for judging (never commit a debug token).
- [x] Other Firebase products are encouraged and we use: Authentication, Firestore, Remote Config.
- [x] Firebase AI Logic is **imported and actually called at runtime** in the code, not just mentioned in the README.

**Repository**
- [ ] Hosted on GitHub, **public**, with an **open-source license** (Apache-2.0) detectable in the repo's About section.
- [x] Contains all source, assets and instructions needed to build and run, plus the value proposition.

**Submission form**
- [ ] Platform selected: **iOS**.
- [ ] Text description covering how we use Firebase AI Logic, features and functionality, and the value proposition.
- [ ] Demo video: **3 minutes or less**, public on YouTube, in English, showing the app running on iOS.
- [ ] Optional but encouraged: a URL for testing (e.g. a TestFlight public link). App Check debug-token builds can't be tested by judges on their devices, so the video must carry the demo.
- [x] Free of charge, with no paywall in the submitted build.

**Our new-project stance:** Kesta is a new project written from scratch during the submission period (from 2026-11-11). We disclose third-party libraries and templates only. Do not import code from any other project.

## Learn AR with SPECS: requirements checklist

**Build**
- [ ] A **new** Lens for SPECS, started during the submission period (from 2026-11-10). "Old ideas are fine, old code is not."
- [ ] **Planned with the Devpost skill pack** (`plan-lens`). The planning docs live in `devpost/` at the repo root.
- [ ] **Built by an AI coding agent through CLAD** (the `ls-clad` plugin) with the Lens Studio MCP.
- [ ] Runs in the **Lens Studio preview**. No glasses needed.

**Repository**
- [ ] GitHub repo (it may be private until it goes public for Firebase). If it's still private at submission, share it with `testing@devpost.com` and `jholmes@devpost.com`.
- [ ] Contains the Lens Studio project files and `devpost/`.

**Submission form**
- [ ] Demo video **under 3 minutes**, public on YouTube, including a **screen recording of the Lens Studio preview** that shows what using it on SPECS is like. Ideally it also covers the design process.
- [ ] Short description: what the Lens does, who it's for, and what we learned.
- [ ] No third-party trademarks or copyrighted music in the video (use licensed or generated audio).

**Dates**
- [ ] Live project review: Thu 2026-12-03, 12 PM ET. Post in `#devpost-learn-feedback` tagged "Learn AR with SPECS" and "Will It Ship" to be reviewed live.

---

## How we win each judging criterion

### Firebase
- **Tech implementation:** hybrid is the *architecture*, not a toggle.
  - The coach uses the on-device model for latency-critical, private and offline moments (mid-session adaptation, debriefs, quick edits). It uses the cloud for heavy planning.
  - Typed structured output is checked by a deterministic safety layer.
  - The demo shows the on-device/cloud badge and both paths: the Simulator for on-device, a real iPhone without Apple Intelligence for the cloud fallback.
  - Remote Config controls the models, and App Check protects them.
- **Design:** one complete loop with no dead ends: onboard, plan, session, debrief, adapt. Glanceable, accessible, native iOS 27.
- **Potential impact:** VO2 max is one of the strongest predictors of long-term health, intervals are the most time-efficient way to raise it, and most people can't plan or execute them. Kesta makes that accessible to anyone with any cardio machine, honestly and safely.
- **Quality of idea:** the non-obvious use of hybrid is **coaching that keeps working mid-workout with no signal**. It rewrites your remaining intervals on the device, in real time, from your heart rate, while health data stays private.

### SPECS
- **Design:** a complete session from start to summary. Every glance earns its place, and content is placed where your eyes already are.
- **Technical:** a clean CLAD build, LEAF tests for each done criterion, and the same session format as the iPhone app.
- **Innovation:** an eyes-up interval coach, which a phone or watch can't be mid-rep.
- **Presentation:** a 3-minute video showing problem, moment, demo and design process.

## Demo video plans (3:00 max each)

**Firebase / iOS** (filmed in the Simulator with demo signals, plus one real-iPhone segment):
1. **0:00–0:20, the problem.** You can't plan intervals well or read a phone mid-rep.
2. **0:20–0:50, onboarding** to the plan reveal in under 2 minutes, sped up. The first session is ready.
3. **0:50–1:40, a live session.**
   - Voice cues and the target vs. actual view.
   - The demo HR runs high, and the **on-device** model adapts the remaining reps. Show the badge, with airplane mode on.
4. **1:40–2:10, debrief and coach note.** The next session is adjusted.
5. **2:10–2:40, edit by talking** ("I'm travelling next week, hotel gym only"). Show the preview and apply. On the real iPhone, the same feature runs on the **cloud** fallback.
6. **2:40–3:00, the architecture card** (hybrid routing, safety layer, Firebase products) and the close.

**SPECS / Lens:** planned in `devpost/design-brief.md` under "After the build."

## Disclosure text (both forms)

> Kesta was built from scratch during the submission period. Third-party components: Firebase Apple SDK (Apache-2.0); Snap Lens Studio packages (SpectaclesInteractionKit, SpectaclesUIKit, Motion, Icons, and for tests LEAF with its Bitmoji 3D dependency) and the CLAD plugin; Apple frameworks (SwiftUI, FoundationModels, AVFoundation, HealthKit, CoreLocation, ActivityKit, Charts); for the Firestore rules tests only, Firebase JS SDK, @firebase/rules-unit-testing and firebase-tools (Apache-2.0). AI coding assistants were used throughout.
