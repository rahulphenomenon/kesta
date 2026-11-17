# Kesta: Architecture

How Kesta is built, and why. Read [PRODUCT.md](PRODUCT.md) and [TRAINING.md](TRAINING.md) first.

## 1. System overview

```
┌──────────────────────────── iPhone app (ios/) ─────────────────────────────┐
│                                                                            │
│  SwiftUI features: Onboarding · Plan · Today · Session · Debrief · Progress│
│        │                    │                         │                    │
│        ▼                    ▼                         ▼                    │
│   CoachKit (AI) ──────► TrainingKit (rules) ◄──── SessionKit (engine)      │
│   Firebase AI Logic     models · grammar ·         timeline · signals ·    │
│   HybridModel           formulas · validation      cues · adaptation       │
│   (on-device ⇄ cloud)                              monitor                 │
│        │                                              │          │         │
│        ▼                                              ▼          ▼         │
│   Firebase: Auth · Firestore · App Check · Remote Config   Displays:       │
│                                                            phone · voice · │
│   Signals: demo · GPS · HealthKit (· Watch later)          haptics · Live  │
│                                                            Activity · Lens │
└────────────────────────────────────────────────────────────────────────────┘
                     shared/ session format (JSON schema + examples)
┌──────────────────── SPECS Lens (repo root, Lens Studio) ───────────────────┐
│  Session overlay driven by the same session format (simulated in preview)  │
└────────────────────────────────────────────────────────────────────────────┘
```

**Design rules:**
1. **AI proposes, rules decide.** Every model output is typed, then validated and clamped by `TrainingRules` before anyone sees it.
2. **The app always works.** Each AI task has a deterministic fallback: a rule-based planner, template phrasing, or no-op adaptation. AI makes Kesta better, but its absence never blocks the loop.
3. **Device-neutral session core.** A session is pure data plus a state machine. Signal sources and displays plug in through protocols.
4. **Offline-first.** Firestore offline persistence plus a local session journal. The core loop never needs the network.

## 2. iOS project layout

```
ios/
  Kesta.xcodeproj
  Kesta/                       App target (SwiftUI, iOS 26+)
    App/                       Entry, AppModel, dependency container, Firebase setup
    Features/                  Onboarding/ Plan/ Today/ Session/ Debrief/ Progress/ Settings/
    DesignSystem/              Tokens (color, type, spacing), intensity scale, components, haptics vocabulary
    Services/                  FirestoreStore, AuthService, RemoteConfigService, HealthService,
                               LocationService, CueSpeaker, LiveActivity (P1)
    Resources/                 Assets, GPX routes for Simulator, localizable strings
  KestaKit/                    Local Swift package (fast `swift test`, no app host)
    Sources/TrainingKit/       Domain models, interval grammar, TrainingRules, formulas, RuleBasedPlanner, PlanChange ops
    Sources/SessionKit/        SessionEngine, timeline compiler, SignalSource/SessionDisplay protocols, DemoSignalSource, AdaptationMonitor, SessionJournal
    Sources/CoachKit/          Coach protocol, tasks, prompt library, structured output types, routing policy, FirebaseCoach, FakeCoach
    Tests/                     Swift Testing suites per module
```

- **Toolchain:** Swift 6 language mode with strict concurrency, iOS 26.0 deployment target, Xcode 27. Dependencies come through SPM only (Firebase hybrid support is SPM-only).
- **Dependency direction:** the app target depends on `CoachKit`, `SessionKit` and `TrainingKit`. `CoachKit` depends on `TrainingKit` and Firebase. `SessionKit` depends on `TrainingKit`. `TrainingKit` depends on nothing, so it stays pure and fully unit-tested.
- **Hybrid availability:** `FirebaseCoach` is the only type that imports `FirebaseAILogic`. `FakeCoach` powers SwiftUI previews and tests.

## 3. Domain model (TrainingKit)

The types are `Codable`, `Sendable` value types. Firestore stores the same shapes.

```swift
struct UserProfile { birthYear, sex, weightKg, hrMax: Measured<Int>?, hrRest: Measured<Int>?,
                     modes: Set<Mode>, level: Level, availability: Availability, health: HealthScreen }
struct FitnessEstimate { vo2max: Double, source: VO2Source, measuredAt: Date, detail: String }
enum   VO2Source { lab, benchmark(BenchmarkID), appleHealth, heartRateRatio, nonExercise }   // §5 TRAINING.md

struct TrainingBlock { id, goal, startDate, targetVO2: Double, weeks: [PlanWeek], revision: Int }
struct PlanWeek { index, phase: Phase, isLighter: Bool, sessions: [PlannedSession] }
struct PlannedSession { id, date, archetype: ArchetypeID, mode: Mode, title, purpose,
                        detail: SessionDetail, status: PlannedStatus }
enum   SessionDetail { outline(estimatedMinutes: Int), detailed(SessionStructure) }

// Interval grammar: a tree, so sets of reps are first-class
struct SessionStructure { blocks: [Block] }
indirect enum Block { step(Step), repeat(count: Int, blocks: [Block], restBetween: Step?) }
struct Step { role: Role /* warmup|work|recovery|cooldown */, measure: Measure, target: EffortTarget, cue: String? }
enum   Measure { time(seconds: Int), distance(meters: Int), open /* until "Next" */ }
struct EffortTarget { level: EffortLevel /* 1–5 */ }            // HR range is derived by rules from the profile, never stored from AI

struct CompletedSession { id, plannedSessionID?, mode, startedAt, endedAt, steps: [StepResult],
                          signals: SignalSummary /* sources used, demo flag */, adaptations: [AdaptationEvent],
                          effort: EffortRatings, coachNote: CoachNote?, route: EncodedPolyline? }
```

- **`Measured<T>`** wraps a value with its provenance (`measured`, `estimated(formula)`, `demo`). The UI must render that provenance. This is how the honest-data rule is enforced in types.
- **`PlanChange`:** plan edits and adaptations are lists of operations, each with a reason: `move(sessionID, to: Date)`, `skip(sessionID)`, `replace(sessionID, with: PlannedSession)`, `adjust(sessionID, StepAdjustment)` and `setRest(date)`. `TrainingRules.apply(_:to:)` validates the ops, then applies them, producing a new `revision`. Undo applies the stored inverse ops.
- **`RuleBasedPlanner`** builds a complete, safe block with no AI from the profile and archetype tables. It is the fallback, and the baseline the AI improves on.

## 4. AI layer (CoachKit)

### 4.1 Tasks and routing

| Task | Input (compact) | Output (structured) | Preferred path | Fallback |
|---|---|---|---|---|
| `outlineBlock` | Profile summary, fitness, availability, goal | Weeks → phase, lighter flag, sessions (day, archetype, mode, emphasis) | Cloud | On-device; then `RuleBasedPlanner` |
| `detailWeek` | One week's outline plus allowed parameter ranges per archetype | Parameter choices (reps, durations, recovery) within ranges, plus title and purpose copy | On-device | Cloud; then rule defaults |
| `prepareSessionPlaybook` | Session structure, profile summary, rule-computed adaptation options per likely trigger | Spoken cues per step, plus a pre-phrased line and preferred option for each trigger | On-device (at session start, in the foreground) | Cloud; then templates |
| `adaptInSession` | Trigger, remaining steps, rule-computed allowed options | Chosen option plus a one-sentence cue (≤ 20 words) | On-device, foreground only (latency budget 1.5 s) | The playbook entry for this trigger (works while locked and offline); then the rule default plus a template |
| `debrief` | Session summary (measured fields only) plus the next planned session | Coach note (2–3 sentences) plus a next-step enum | On-device | Cloud; then template |
| `interpretEdit` | User text plus a compact snapshot of the next 3 weeks | A `PlanChange` op list with reasons, or a clarifying question | On-device | Cloud (long or complex requests, or an on-device failure) |
| `explainProgress` | VO2 max series with sources, consistency stats | A short explanation | Cloud | On-device; then template |

- **The model chooses parameters, and code builds structure.** For `detailWeek`, the model selects values *inside ranges the rules supply*, and `TrainingKit` expands them into `SessionStructure`. Outputs stay small (they fit the on-device context), and an invalid session can't be produced.
- **Routing policy:** a `RoutingPolicy` maps each task to an inference mode (`preferOnDevice`, `preferCloud`, `onDeviceOnly`, `cloudOnly`). Defaults are above, and Remote Config can override them. A debug override (Auto / Force on-device / Force cloud) exists for demos.
- **Which model answered** is recorded on every result as `CoachResult.source` (`onDevice` | `cloud(model)` | `rules`) and shown as a small badge in the UI.
- **Session playbook.** Apple's on-device model runs **only while the app is in the foreground**, and mid-workout the phone is often locked. So at session start (in the foreground), `prepareSessionPlaybook` generates the spoken cues, plus a pre-phrased response and preferred option for each trigger the rules consider possible. Mid-session, `AdaptationMonitor` plays the matching playbook entry instantly. This works offline, while locked, with zero latency. When the app *is* in the foreground (phone on the handlebars, or on screen), `adaptInSession` can generate a fresh, context-specific line instead.
- **Context budget:** the on-device model has a 4,096-token context window (input plus output). Prompts for on-device tasks use compact serializers (abbreviated keys, only the needed weeks), and a test asserts that prompt size stays under budget.

### 4.2 Prompts

- Prompts live in code (`PromptLibrary`), versioned (`promptVersion` is stored with each result), and reviewed like code. Each prompt has a fixed system role (calm, precise coach; safety first; never invent measurements), the task instructions, a compact input, and a schema-constrained output.
- Copy rules from PRODUCT.md §8 are included in every user-facing generation prompt.
- **Evaluation:** `CoachKit` tests run each task against fixture profiles through `FakeCoach` (deterministic) and, in a manual eval target, through the real models. They assert schema validity, rule compliance and copy constraints (length, no exclamation marks, no invented numbers).

### 4.3 Firebase AI Logic integration

- The backend is the Gemini Developer API (`FirebaseAI.firebaseAI(backend: .googleAI())`). App Check is enforced, using the debug provider in the Simulator and App Attest on devices.
- A hybrid model per task is created from the routing policy. The on-device model is Apple Foundation Models through the SDK, and the cloud model name comes from Remote Config. A new `GenerativeModelSession` is created per request: tasks are single-turn, and a session stays on whichever model answered first.

**Cloud models** (Remote Config defaults; all GA, no billing required):
- `gemini-3.8-flash` for `outlineBlock` and `explainProgress`.
- `gemini-3.5-flash-lite` for the latency-sensitive fallbacks (`detailWeek`, `debrief`, `interpretEdit`, `prepareSessionPlaybook`).

### 4.4 SDK reference (verified 2026-11-17 against firebase-ios-sdk source)

**The SDK version is pinned to exactly `12.19.3`.**
- Release 13.0.0 (2026-11) *removed* `GenerativeModelSession`, `SystemLanguageModel` and `HybridModel`, replacing them with `GeminiLanguageModel` (iOS 27+ only, no automatic fallback). The hackathon's hybrid docs still describe the 12.x API, which also supports iOS 26.
- Do not loosen the pin. `FirebaseCoach` is the only file that touches these types, so a later migration to 13.x stays contained.

| Need | 12.19.3 API |
|---|---|
| Package / import | SPM product `FirebaseAILogic`, `import FirebaseAILogic` (plus product `FirebaseAppCheck`) |
| Backend | `let ai = FirebaseAI.firebaseAI(backend: .googleAI())` |
| Models | `.systemModel(useCase: .general, guardrails: .default)` · `.geminiModel(name:)` · `.hybridModel(primary:secondary:)` (`LanguageModelProvider` factories) |
| Session | `ai.generativeModelSession(model:tools:instructions:)` returns a `GenerativeModelSession` |
| Text | `try await session.respond(to: prompt, options:)` returns `Response<String>`; `session.streamResponse(to:)` |
| **Structured output** | `try await session.respond(to: prompt, generating: T.self)` where `T` is Apple's **`@Generable`** (not Firebase `Schema`). Streaming: `streamResponse(to:generating:)` returns `PartiallyGenerated` snapshots. |
| Which model answered | `response.rawResponse.modelVersion`: `"apple-foundation-models-system-language-model"` on-device, otherwise the Gemini model id |
| Availability | `FirebaseAI.SystemLanguageModel.default.availability` (`.available` / `.unavailable(.deviceNotEligible / .appleIntelligenceNotEnabled / .modelNotReady / .unknown)`) |
| Options | `.hybrid(gemini: GenerationConfig, foundationModels: GenerationOptions)`. On-device honors only `sampling`, `temperature` and `maximumResponseTokens`. |

**Fallback semantics:**
- *On-device primary* falls back to the cloud on any failure.
- *Cloud primary* falls back to on-device **only when offline**.
- *A single model* never falls back.

**On-device limits:**
- Text in and text out only; requests over 4,096 tokens fail.
- Foreground only.
- Tools must be `FoundationModels.Tool` types.
- Guardrails can't be disabled (`guardrailViolation` errors must be handled and fall back).

**Not available in hybrid:** server prompt templates, Live API, count tokens.

**Consequence for our types:** AI output DTOs live in `CoachKit` as `@Generable` structs (with `@Guide` descriptions and ranges) and are mapped into `TrainingKit` types. `TrainingKit` stays free of FoundationModels.

## 5. Session engine (SessionKit)

- **Timeline compiler:** turns `SessionStructure` into a flat `[TimelineStep]` (with rep indices like "Rep 2 of 4"). Pure and unit-tested.
- **`SessionEngine`** (`@MainActor @Observable`):
  - States: `ready → running(stepIndex) ⇄ paused → finished`.
  - Time comes from `ContinuousClock` deltas, not timer tick counts, so backgrounding and lock don't drift.
  - Distance steps advance from accumulated GPS distance, and open steps advance on "Next".
  - It publishes an immutable `SessionSnapshot` (current step, remaining, next, target, latest signals with provenance, progress).
- **Sources:** `protocol SignalSource { var signals: AsyncStream<Signal> }`.
  - `DemoSignalSource` is a physiological HR model: a first-order response toward each step's target level with lag, noise and drift. It has scenarios `steady`, `runsHot` (triggers adaptation) and `slowRecovery`.
  - `LocationSignalSource` uses CoreLocation, with Simulator routes from GPX.
  - `HealthHeartRateSource` comes later, fed by the Watch.
- **Displays:** `protocol SessionDisplay { func render(_ snapshot: SessionSnapshot) }`. These are the phone UI, `CueSpeaker` (AVSpeechSynthesizer with ducking), haptics, a Live Activity (P1), and later the Watch and the Lens.
- **`AdaptationMonitor`** evaluates triggers from TRAINING.md §4 against the snapshot. On a trigger, it asks `TrainingRules` for the allowed options, then calls the coach's `adaptInSession` within budget, then applies the change through the engine and announces it.
- **`SessionJournal`** persists the snapshot and events to Application Support every 5 s and on every state change. On launch it offers to resume or finish an interrupted session.

## 6. Data and backend (Firebase)

**Firestore layout** (all documents are owned by one user):

```
users/{uid}                         profile, settings
users/{uid}/fitness/{id}            FitnessEstimate history
users/{uid}/blocks/{blockId}        TrainingBlock (weeks nested; small)
users/{uid}/blocks/{blockId}/revisions/{rev}   PlanChange + inverse (undo/history)
users/{uid}/sessions/{sessionId}    CompletedSession
```

- **Security rules** (`firebase/firestore.rules`): owner-only read and write, field-shape validation on writes, and no client-writable privileged fields.
- **Auth:** anonymous at first launch. "Keep your progress" links Sign in with Apple to the anonymous account.
- **App Check:** required for AI Logic. Use the debug provider in DEBUG Simulator builds and App Attest on devices. Debug tokens are never committed.
- **Remote Config** (template in `firebase/remoteconfig.template.json`): `ai_cloud_model`, `ai_routing` (JSON task → mode), `ai_adapt_budget_ms`, and `feature_*` flags. Defaults are bundled in-app, so the app works on first launch offline.

## 7. Shared session format (`shared/`)

- `shared/schema/session.schema.json` is the JSON Schema for `SessionStructure` plus `SessionSnapshot` (the live state any display renders).
- `shared/examples/*.json` holds canonical sessions (e.g. a 4 × 4 on the indoor bike) and snapshot sequences. The Lens uses them as its simulated data in the preview.
- **Future live link** (not in P0): the iPhone publishes `SessionSnapshot` about once a second to `users/{uid}/live/current`, and the Lens and Watch subscribe. Because the format is shared now, adding this later is plumbing, not redesign.

## 8. Demo and debug support

- **Demo signals:** a Settings toggle plus a `-demoSignals` launch argument for recordings. Pick a scenario (`steady`, `runsHot`, `slowRecovery`). The session UI shows a persistent "Demo signals" label.
- **Hybrid debug:** Settings → Developer: Auto / Force on-device / Force cloud, plus the model-used badge on every AI output.
- **Simulator routes:** GPX files in `Resources/` for outdoor-run demos.

## 9. Testing strategy

- **TrainingKit:**
  - Formula tests against published worked examples.
  - Rule property tests: no generated plan violates spacing, progression or safety rules, across many fixture profiles.
  - `PlanChange` apply and undo round-trips.
- **SessionKit:** engine tests with a virtual clock (pause/resume, distance steps, adaptation insertion), and demo-signal determinism with a fixed seed.
- **CoachKit:** schema and rules compliance on fixtures; a prompt-size budget test; fallback paths when the coach throws or times out.
- **App:** a UI test for the golden path (onboarding, then a session started, then a debrief), using `FakeCoach` and demo signals. Manual verification in the Simulator with screenshots for each feature.
