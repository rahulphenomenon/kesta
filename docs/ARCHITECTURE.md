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
│   HybridRouter          formulas · validation      cues · adaptation       │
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
  Kesta/
    Kesta.xcodeproj            Xcode 27 project (text format), app target "Kesta"
    Kesta/                     App target sources, a synchronized folder (SwiftUI, iOS 27+)
      App/                     Entry, RootView, AppEnvironment (dependency container), FirebaseBootstrap
      Features/                Onboarding/ Plan/ Today/ Session/ Debrief/ Progress/ Settings/ SystemCheck/
      DesignSystem/            Tokens (color, type, spacing), intensity scale, components, haptics vocabulary
      Services/                AccountService, UserStore, RemoteConfigService, AppCheckStatus,
                               ConnectivityMonitor, HealthService, LocationService, CueSpeaker, LiveActivity (P1)
      Resources/               Assets, String Catalog, RemoteConfigDefaults.plist, GPX routes,
                               GoogleService-Info.plist (git-ignored)
  KestaKit/                    Local Swift package (fast `swift test`, no app host)
    Sources/TrainingKit/       Domain models, interval grammar, TrainingRules, formulas, RuleBasedPlanner, PlanChange ops
    Sources/SessionKit/        SessionEngine, timeline compiler, SignalSource/SessionDisplay protocols, DemoSignalSource, AdaptationMonitor, SessionJournal
    Sources/CoachKit/          Coach protocol, tasks, prompt library, structured output types, routing policy, FirebaseCoach, FakeCoach
    Tests/                     Swift Testing suites: TrainingKitTests, CoachKitTests (router, routing config, copy rules)
```

- **Toolchain:** Swift 6 language mode with strict concurrency, iOS 27.0 deployment target (required by `GeminiLanguageModel`), Xcode 27. Dependencies come through SPM only.
- **Dependency direction:** the app target depends on `CoachKit`, `SessionKit` and `TrainingKit`. `CoachKit` depends on `TrainingKit` and Firebase. `SessionKit` depends on `TrainingKit`. `TrainingKit` depends on nothing, so it stays pure and fully unit-tested.
- **Hybrid availability:** `FirebaseCoach` is the only type that imports `FirebaseAILogic` and `FoundationModels`. `HybridRouter` is a pure planner (Foundation only), so its fallback order is unit-tested. `FakeCoach` powers SwiftUI previews and tests.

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
| `outlineBlock` | The `PlanFrame` the rules fixed: goal, level, weeks and phases, days, hard sessions, allowed archetypes per phase | A hard-session archetype per phase for each hard slot, an easy-growth style (hold, gradual, steady), and one sentence on why the plan suits the athlete | Cloud | On-device; then `RuleBasedPlanner` |
| `detailWeek` | Reserved. Session parameters come from the rules' progression ladders today | Parameter choices within ranges | On-device | Cloud; then rule defaults |
| `adaptInSession` | Trigger, remaining steps, the change the rules made | A one-sentence cue (≤ 20 words) | On-device only (latency budget 4 s; the rules' change applies at once, only the line waits). Heart rate never leaves the iPhone | A template |
| `midSession` | What the athlete said mid-workout ("I slept badly", "that was too much"), the remaining steps, and the changes the rules allow for each kind of report | The kind of report, one allowed change, and one empathetic sentence; code adds the sentence saying what changed | **Gemini** (`gemini-4-hydrogen`, 10 s) | **On-device** the moment there's no signal; then keyword rules. Danger, pain and plain controls ("skip this") are answered by code first, without a model |
| `coachChat` | The Coach tab: the athlete's message (at most 1,000 characters), the recent thread, and five tools (profile, plan, recent sessions, fitness, propose a plan change) | A reply, plus at most one plan change the rules accepted, applied at once and shown as a card with Undo | **Gemini** (`gemini-4-hydrogen`) as an agent with tools, 28 s of a 45 s limit for the whole answer | On-device only, never back to the cloud: `interpretEdit` for changes, `answerQuestion` for questions, over the same facts |
| `answerQuestion` | The athlete's question plus compact facts (plan, recent sessions, rules) | Up to three sentences; numbers only from the facts | On-device (it runs only as the Coach tab's fallback) | A template, with Try again |
| `debrief` | Session summary (measured fields only), the rating, and what the rules changed next | One sentence on what the session did; code adds the sentence on what comes next, from the rules' change | Cloud | On-device; then template. After pain or feeling unwell the note is always code's |
| `interpretEdit` | User text plus a compact snapshot of the next 3 weeks | One `PlanEdit`, or none | Cloud; on-device only inside the Coach tab's fallback | On-device; then no edit |

- **The model chooses, and code builds structure.** For `outlineBlock`, `RuleBasedPlanner.frame(for:startingOn:)` fixes everything safety depends on first. The model only chooses inside that frame, and the planner builds every session from the choices (`PlanGuidance`). Outputs stay small (they fit the on-device context), and an invalid session can't be produced.
- **AI proposes, rules decide.** A choice the frame doesn't allow is replaced by the rules' own for that phase, and a sentence that breaks the copy rules (digits, exclamation marks, more than one sentence, talk of strength, or an event the athlete doesn't have) is replaced by a standard one. The count of replaced choices is recorded. The plan's explanation is "how it builds" (written by code from the choices that stand, so it's always true) plus the model's "why it suits you".
- **No arithmetic from models.** Easy-session growth is a style; code turns it into minutes within the 10% weekly limit.
- **Routing policy:** a `RoutingPolicy` maps each task to an inference mode (`preferOnDevice`, `preferCloud`, `onDeviceOnly`, `cloudOnly`). Defaults are above, and Remote Config can override them. A debug override (Auto / Force on-device / Force cloud) exists for demos.
- **Which model answered** is recorded on every result as `CoachResult.source` (`onDevice` | `cloud(model)` | `rules`) and shown as a small badge in the UI.
- **Spoken cues.** The session's script is written by code from the plan (`SessionScript`), and Gemini text-to-speech voices it before the session starts; the audio is cached on the iPhone, so no cue waits on the network. Offline, the iPhone's own voice reads it.
- **Talking to the coach mid-workout (`midSession`).** The athlete taps Coach and speaks; on-device speech recognition (SpeechAnalyzer) turns it into text, even offline. With signal, Gemini reads what they mean; without, the on-device model does, so the coach still works on a trail or in a basement gym. The rules decide what each kind of report allows (pain and feeling unwell only ever end the hard work; nothing makes a session harder), the model picks one and how much within the rules' limits and writes one warm sentence, and code says what changed. Danger, pain, and "skip this" or "I'm done" on their own act at once without a model (`docs/TRAINING.md` §4); anything longer goes through the model and still skips only the step the athlete was on.
- **The Coach tab (`coachChat`).** One endless thread. Each turn, Gemini gets the profile and the next three weeks up front, the recent turns, and tools for anything further; reads are facts written by code, and the one write (`propose_plan_change`) only proposes: the rules check it, the app applies it with the reply, and a card offers Undo. A turn makes one change; a second is refused. A message about danger, injury, illness, self-harm or disordered eating gets a fixed reply from code before any model (`SafetyTriage`). A reply may state only numbers a tool returned, never the athlete's own; VO2 max only as a value the fitness tool gave, and no heart rates, zones, percentiles or fitness ages at all. Links are removed. The tools are the in-app version of a connector, so exposing Kesta to another assistant later reuses them unchanged. Older turns stay on the phone and aren't sent: everything long-lived (profile, plan, history, fitness) is read fresh through the tools, so nothing goes stale.
- **Context budget:** the on-device model has a 4,096-token context window (input plus output). Prompts for on-device tasks use compact serializers (abbreviated keys, only the needed weeks), and a test asserts that prompt size stays under budget.

### 4.2 Prompts

- Prompts live in code (`PromptLibrary`), versioned (`promptVersion` is stored with each result), and reviewed like code. Each prompt has a fixed system role (calm, precise coach; safety first; never invent measurements), the task instructions, a compact input, and a schema-constrained output.
- Copy rules from PRODUCT.md §8 are included in every user-facing generation prompt.
- **Evaluation:** `CoachKit` tests run each task against fixture profiles through `FakeCoach` (deterministic) and, in a manual eval target, through the real models. They assert schema validity, rule compliance and copy constraints (length, no exclamation marks, no invented numbers).

### 4.3 Firebase AI Logic integration: hybrid on iOS 27

At WWDC 2026, Apple opened the Foundation Models framework to third-party models. Firebase AI Logic (SDK 13) provides **`GeminiLanguageModel`**, which conforms to Apple's `LanguageModel` protocol. Apple's on-device model and Gemini in the cloud therefore run through **one API**: Apple's `LanguageModelSession`, with the same `@Generable` structured output and the same prompts. Kesta's hybrid inference is a context-aware router over those two models.

```swift
import FoundationModels
import FirebaseAILogic

let ai = FirebaseAI.firebaseAI(backend: .googleAI())        // Gemini Developer API, App Check enforced
let cloud = ai.geminiLanguageModel(name: config.cloudModel)   // from Remote Config
let onDevice = SystemLanguageModel.default

// HybridRouter picks the model for each attempt, then:
let session = LanguageModelSession(model: chosen, instructions: task.instructions)
let response = try await session.respond(to: task.prompt, generating: TaskOutput.self)
```

**`HybridRouter` (in `CoachKit`).** It decides per attempt using:
- the task's `RoutingPolicy`
- on-device availability (`SystemLanguageModel.default.availability`)
- whether the prompt fits on-device (`tokenCount(for:)` vs `contextSize`, with headroom for the output)
- whether the app is in the foreground
- network reachability (`NWPathMonitor`)
- the debug override

| Policy | First attempt | Falls back when | Then |
|---|---|---|---|
| `preferOnDevice` | On-device | Unavailable, too large, in the background, a guardrail or generation error, or a timeout | Cloud (if online), then rules |
| `preferCloud` | Cloud | Offline, a cloud error, or a timeout | On-device (if available and it fits), then rules |
| `onDeviceOnly` | On-device | Any failure | Rules |

- **Which model answered** is known exactly, because the router chose it. It's recorded as `CoachResult.source` (`onDevice` / `cloud(modelName)` / `rules`) and shown as the badge.
- Sessions are single-turn: a new `LanguageModelSession` per attempt. `LanguageModelSession.DynamicProfile` (switching models inside one session) is not needed for P0.
- **Why this beats a fixed primary/secondary pair:** routing considers *prompt size and app state* before the call. A request that can't fit on-device goes straight to the cloud instead of failing first, and nothing waits on a request that can't succeed.

**Cloud models** (Remote Config defaults; GA; no billing required; verified 2026-11-23):
- `gemini-4-hydrogen` for `outlineBlock` (at the lowest reasoning level, Apple `.light` = Gemini `low`) and the `coachChat` agent (default reasoning: Gemini rejects a reasoning level alongside tools). About 10 s for an outline; the outline's cloud timeout is 25 s, then on-device.
- `gemini-4-hydrogen` for every other cloud task too (Remote Config `ai_cloud_model_fast` defaults to it), so the whole app speaks with one model.

**Prompting rules** (Apple guided generation and Google's Gemini docs, checked 2026-11-23):
- Role, constraints and output rules go in the instructions; the athlete's facts come next in the prompt, and the one task comes last.
- The schema is sent automatically: field hints go in `@Guide` descriptions, not the prompt. Properties generate in declaration order, so the choices come before the sentence that describes them. Fixed counts use `.count`, which Gemini enforces as min and max items.
- Gemini 3.6 and later ignore sampling, and Gemini 4 rejects some values: cloud requests send no sampling and no token cap (on Gemini a cap would include thinking). On-device requests use greedy sampling, so the same answers give the same plan.
- Worked examples go to Gemini only (`cloudExamples`), as Google recommends; the on-device model copies example wording, so it gets none.
- Prompts are versioned (`promptVersion`). `CoachKitTests` has two manual evals: on-device (free, `KESTA_LIVE_EVAL=1`) and cloud (one Gemini request per athlete, only with the user's OK).

### 4.4 SDK reference (verified 2026-11-17)

**SDK version:** Firebase Apple SDK **13.2.0** (latest), "up to next major" (`13.2.0 ..< 14.0.0`).
- 13.0.0 (released 2026-10-07) removed the interim 12.x hybrid types (`GenerativeModelSession`, `SystemLanguageModel` wrapper, `HybridModel`) in favor of this native integration.
- Firebase's older "hybrid/ios" docs page still shows the 12.x API. Don't follow it.

| Need | API |
|---|---|
| Package / import | SPM product `FirebaseAILogic` (+ `FirebaseAppCheck`); `import FirebaseAILogic`, `import FoundationModels` |
| Cloud model | `ai.geminiLanguageModel(name:)` returns a `GeminiLanguageModel: LanguageModel`. Requires iOS 27 and Xcode 27. Public Preview. |
| On-device model | `SystemLanguageModel.default` (Apple). `.availability`, `.isAvailable`, `.contextSize`, `tokenCount(for:)`. |
| Session | `LanguageModelSession(model:tools:instructions:)` |
| Structured output | `try await session.respond(to:generating: T.self)` with `T: Generable`; `streamResponse(to:generating:)` yields partial snapshots |
| Options | `GenerationOptions` (`samplingMode`, temperature, `maximumResponseTokens`). Gemini 3.6+ ignores sampling; Gemini 4 rejects out-of-range values. `ContextOptions(reasoningLevel:)` sets Gemini's thinking level (`.light` = low; Gemini 4 rejects minimal). |
| Errors | `LanguageModelError.contextSizeExceeded`, guardrail violations, `GeminiLanguageModel.Error.invalidResponse` / network errors. All are mapped to router fallbacks. |

**On-device limits:**
- A 4,096-token context (input plus output).
- Text only.
- Limited while the app is in the background, so mid-session AI runs only while the app is on screen; the rules' changes and the cached cues work regardless (§4.1).
- Guardrails can't be disabled.

**Cloud extras** (available when needed): image input, tool calling (max 10 tool turns per prompt), reasoning level.

**Consequence for our types:** AI output DTOs live in `CoachKit` as `@Generable` structs (with `@Guide` descriptions and ranges) and are mapped into `TrainingKit` types. `TrainingKit` stays free of FoundationModels.

## 5. Session engine (SessionKit) and Apple Health

- **`SessionEngine`** (SessionKit, a value type driven by elapsed time, unit-tested): the steps with repeats expanded, the current step and how far into it, pause, skip, finish, and the events that drive cues (step started, halfway, the last three seconds, finished). Ending with work still to do counts as ending early, and a rep stopped short of 90% counts as cut.
- **`LiveSessionModel`** (app, `@MainActor @Observable`) runs a session: a 100 ms loop advances the engine by real elapsed time (sped up only in debug), so the phone being locked or backgrounded doesn't drift; after a short gap it catches up quietly and announces only the current step. After a gap of a minute or more that crosses a step, or of five minutes or more, it holds the session and asks whether the athlete kept going, so time Kesta didn't see is never counted without their word. A session that ended meanwhile gets its real end time.
- **Heart rate** has one of three sources, chosen at session start and always labelled:
  - **Apple Health.** An `HKWorkoutSession` with its `HKLiveWorkoutBuilder` (iOS 26+) streams heart rate from a paired Apple Watch or heart-rate-sensing AirPods. A reading older than 15 s counts as none. If Health stops recording, the session says so once and carries on by feel. The workout is saved to Health when the athlete keeps the session and discarded for a false start.
  - **Demo.** `DemoHeartRate`, a simulated heart moving toward each step's zone. Debug builds and Settings → Demo only. Always tagged "demo", never saved to Health, and a change it triggers never changes the plan (`SessionRecord.cutShort`).
  - **None.** The session coaches by feel: the effort word, RPE and talk test.
- **`AdaptationMonitor`** checks the TRAINING.md §4 triggers each second. On a trigger, `TrainingRules` applies the change to the remaining steps at once; the coach's `phraseAdaptation` only words it (on-device, 4 s budget, template fallback chosen by trigger).
- **Cues and haptics:** `CueSpeaker` says each cue and `SessionAudio` holds the iPhone's audio: music plays at full volume beside Kesta, dips only while a line is said, and pauses only while the athlete talks to the coach. Between cues Kesta plays silence unless GPS already keeps it running, because the `audio` background mode covers an app only while it plays. Calls, Siri and alarms stop the cues but not the clock, and the next cue after them says where the session is. `SessionHaptics` (Core Haptics) gives each moment its own feel: two strong taps when hard work starts, a soft fading pulse for rest, light ticks for the last three seconds, a firm tap at halfway, a triple tap for a change, and three rising taps at the end. Haptics play only while Kesta is in front.
- **Guided audio:** three modes chosen on the start screen and in Settings (`Preferences.audio`): Off (haptics only), Minimal (each step and the count) and Guided. Guided lines come from `SessionScript`, written by code from the session and the athlete's history: an opening that says where the session sits (the first session, back after ten days or more, a fitness test, the last test of the block) and the session's shape; each step with how to hold it; ten seconds before a long rep; a minute left in a long rep; and a close with what was done. Lines are whole sentences so the session sounds like one coach, and every number comes from the plan, so the script is free, offline and always true. Heart-rate nudges (above the zone in hard work for 20 s, high for easy, below the zone well into a long rep) come at most once a minute, are spoken and shown with a Mute button (`Preferences.heartRateAlerts`), and never change the plan. Guided lines also show as a transcript line on the live screen.
- **Coach voice (hybrid, cloud-rendered):** while the start screen is up, `CueVoice` renders the session's cue lines with Gemini text-to-speech (`Coach.speech(for:)`, Remote Config `ai_speech_model`, default `gemini-3.8-flash-lite-tts`, voice `ai_speech_voice`) and caches the WAVs on the iPhone by model, voice and line. Mid-session, cues play from that cache, so no cue waits on the network; any line not ready (offline, quota, the debug on-device route) is spoken by the iPhone's voice. Lines repeat across sessions, so after the first few sessions most cues are cached. At most 24 new lines a session, two requests at a time; the first failure stops further requests. Short reps get one-word cues ("Go.", "Ease off.") to keep sessions calm and the line set small. The coach's mid-session line is written in the moment, so it always uses the iPhone voice. A session uses the prepared cloud voice only when every line it may say is ready; otherwise the whole session uses the best installed iPhone voice, so a session never switches voices. Lines queue instead of talking over each other; an urgent cue (a count, a new step) clears the queue. Gemini-scripted sessions are not used: they cost about $0.08 a session.
- **After the session:** a rating, then `TrainingRules.adjust` changes the next similar session, and `debriefNote` writes one sentence on what the session did; code adds what comes next.
- **Onboarding** can read the latest VO2 max (with its date, source `.appleHealth`), resting heart rate, date of birth, sex, height and weight from Apple Health. Values the athlete typed are never overwritten.
- **Progress** reads the last year from Apple Health (`HealthService.progress`): VO2 max estimates (shown with their source, the latest of each week), resting heart rate and one-minute heart-rate recovery (4-week averages and a 12-week line), and workouts from other apps and devices, mapped to Kesta's machines (indoor runs to the treadmill, indoor rides to the indoor bike, rowing, indoor cross-country skiing to the ski erg, elliptical, walking and hiking, swimming). Kesta saves each workout with its session's ID (`HKMetadataKeyExternalUUID`) and leaves those out, since they're already in history. One from the same app without an ID was saved by an earlier version, and counts. With them, `PersonalRecords` (TrainingKit) gives each machine its longest, farthest and fastest workout, in the sport's own pace, with sanity limits against glitches. When Kesta reads more than it first asked for, Progress offers to ask again.
- **Forecasts** are code, never a model (TRAINING.md §5): `FitnessTrend` projects VO2 max to the block's end from measured values only, and `RacePrediction` predicts race times with Riegel's formula from the closest recent run.
- **Built workouts** (`CustomWorkout`, Features/Workouts): the athlete's own sessions, checked by `TrainingRules.check` and run like any session; `PlanEdit.place` puts one in the plan with the usual preview and Undo.
- **GPS (outdoor run, ride and walk):** `RouteTracker` uses `CLLocationUpdate.liveUpdates(.fitness)` from the start screen, so the fix is ready by the first step, with a `CLBackgroundActivitySession` (and the `location` background mode) while recording. It counts distance only from fixes within 30 m, ignores moves under 3 m (drift) and jumps over 25 m/s, and stops counting while paused; pace is over the last 30 s. A distance step (the 1.5-mile and 1-mile tests) ends itself at its distance. The record keeps distance per step and in total (`nil` without a fix, never zero). The route stays on the phone (`RouteStore`, one small file per session) for the debrief's monochrome map, and goes to Apple Health with the workout (`HKWorkoutRouteBuilder`), with GPS distance added when Health measured none.
- **Live Activity:** `SessionActivityController` starts one at the first step and updates it only when the step changes, the session pauses or resumes, or the rules change the rest. The state carries dates, so the system runs the clock. The `KestaWidgets` extension draws the Lock Screen card (step, effort, clock, the step strip, what's next) and the Dynamic Island (compact: step and clock; minimal: a ring for the step; expanded: all of it). `SessionActivityAttributes` lives in `ios/Kesta/Shared/`, compiled into both targets. Activities left by a closed app end at the next launch.
- **Picking up after a crash:** while it runs, a session writes `SessionJournal` (engine, adaptation monitor, readings, changes, route) to Application Support on each step, pause and change, and every 10 s. `SessionEngine` and `AdaptationMonitor` are `Codable` for this. At the next launch Today offers to pick it up paused where it stopped (within two hours), save what was done, or discard it. The Apple Health workout left running is recovered with `recoverActiveWorkoutSession()` and carries on, or ends where the session did. The journal clears once the session is in the athlete's history, or discarded; if it can't be saved, the debrief says so and Today offers it again.
- **Launch:** HealthKit's authorization checks are synchronous calls to the Health daemon and can take seconds, so `HealthService` reads them off the main thread after launch.

## 6. Data and backend (Firebase)

**Firestore layout** (all documents are owned by one user):

```
users/{uid}                         createdAt, schemaVersion; profile and currentBlockId once onboarded
users/{uid}/blocks/{blockId}        schemaVersion 2: TrainingBlock (weeks nested) and its revision, profile, notes,
                                    authorship (source, reason, guidance, promptVersion), lastAdjustment, and the
                                    timeZone its days are in (GMT). Deleted only with the account.
users/{uid}/history/{sessionId}     One finished session (record, plan change, coach note)
users/{uid}/fitness/{estimateId}    One VO2 max estimate (id: milliseconds-source)
users/{uid}/workouts/{workoutId}    One workout the athlete built (CustomWorkout)
lensLinks/{code}                    LensLinkRequest: a SPECS Lens waiting to be linked (10 min)
lenses/{lensUid}                    LensLink: which user owns a linked SPECS Lens
lenses/{lensUid}/workouts/{machine} LensWorkout: the next workout for that machine (app → Lens)
lenses/{lensUid}/results/{id}       LensResult: a finished workout waiting for import (Lens → app)
users/{uid}/sessions/{id}           A workout finished on the glasses, imported from lenses/{lensUid}/results/{id}
```

- **SPECS Lens link.** The Lens can't sign in as the phone's user, so it has its own anonymous Firebase user (`lensUid`, kept between sessions by storing the refresh token in Lens persistent storage). The user links it once from the iPhone app; after that, workouts flow both ways with nothing to type. Rules: `firebase/firestore.rules`.
  1. **Lens asks to link.** It creates `lensLinks/{code}` = `{lensUid, createdAt (server)}` with a 6-character code (letters and digits without look-alikes, `^[A-HJ-NP-Z2-9]{6}$`) and shows "Enter K7P2QD in Kesta". It polls that document every 3 s for up to 10 minutes.
  2. **App links it.** In Settings → Link glasses, the user types the code. The app reads `lensLinks/{code}`, then in **one batch**: updates it with `{linkedUid: uid, linkedAt (server)}`, and creates `lenses/{lensUid}` = `{ownerUid: uid, linkCode: code, linkedAt (server)}`. The rules only allow this for an unclaimed code under 10 minutes old.
  3. **Lens sees `linkedUid`** and is linked. The rules require the claim and the link in the same batch (`linkedAt == request.time`), so an old claim can't recreate a link after it was removed. Unlinking: the app or the Lens deletes `lenses/{lensUid}`; the app also deletes the workouts and any results still there.
  4. **Workouts, app → Lens.** The app writes `lenses/{lensUid}/workouts/{machine}` (`bike`, `crossTrainer`, `treadmill`), only after `TrainingRules` has validated the session:
     `{schemaVersion: 1, machine, title (≤ 40), archetype (TRAINING.md §2 ID), hrMaxBpm (int), hrMaxSource ("measured" | "estimated"), intervals: [{name, kind ("warmup" | "work" | "rest" | "cooldown"), durationSec (int), lowLevel (1–5), highLevel (1–5)}], updatedAt (server)}`.
     The Lens computes zones from `hrMaxBpm` and the levels with the same %HRmax table (TRAINING.md §1), and rejects any workout that fails its own bounds check (1–40 intervals, 10–3600 s each, levels 1–5 with low ≤ high). Without a workout for a machine, that station shows its built-in demo workout, labeled "Demo workout".
  5. **Results, Lens → app.** When the user pinches Save to Kesta on the summary, the Lens creates `lenses/{lensUid}/results/{autoId}` = `{schemaVersion: 1, createdAt (server), session: {machine, workout, workoutSource ("kesta" | "demo"), activeSeconds, intervalsCompleted, intervalsPlanned, completed, heartRateSource}, treadmill?: {source, speedKmh, paceSecPerKm, distanceM, timeSec}}`. The app listens to its lenses' results from `linkedAt` on (the rules hide earlier ones, which belong to a previous owner, so the query must name that time) and, in one batch, copies each into `users/{uid}/sessions/{id}` (same ID, every field kept, plus `origin: "lens"`, `lensUid`, `importedAt` and, when it finished a planned session, `plannedSessionId`) and deletes it.
  - Every measured value carries its source (`demo`, `watch` or `camera`), so simulated values stay marked as demo after import.
  - **On the iPhone** (`LensSync`): a result marks its planned session done only after the import commits (every iPhone works this out from `sessions`, so it isn't a plan change and the revision stays), never the next session with the same name when that day's was already done on the iPhone, and an import that already reached the server only removes the Lens's copy. Linking stops waiting after 15 s offline; the queued write finishes when the network is back. The workout for each machine is the next planned session on or after today for a mode that runs there (`indoorBike`/`airBike` → `bike`, `elliptical` → `crossTrainer`, `treadmill` → `treadmill`), built by `TrainingRules.lensWorkout`: clamped to the intensity cap, one interval per step (role → kind, effort → `lowLevel` = `highLevel`), steps over an hour split evenly. Fitness tests, distance and open steps, steps under 10 s and sessions over 40 intervals are not sent; that machine's document is deleted so the station shows its demo. Workouts are resent whenever the plan changes. A Kesta workout finished in full whose title matches what the iPhone sends that machine marks the planned session done; demo workouts and ones ended early never change the plan. Today lists the day's glasses workouts, and a planned session done on the glasses shows its receipt.
  - **Testing without glasses:** `firebase/tools/lens-standin.mjs` plays the Lens over the same REST calls (link, workouts, result), using the app's `GoogleService-Info.plist`.
  - The Lens reads the Firebase project ID and web API key from `Assets/Scripts/KestaFirebaseConfig.ts`. It is committed with empty values and filled in locally; Lens Studio resolves modules at compile time, so the file can't be git-ignored. A local pre-commit hook refuses commits where the values are set. While they are empty, Send to Kesta says it isn't set up.

- **On the iPhone** (`TrainingStore`): one JSON file in Application Support, readable after first unlock so saves while locked land. A new plan or a finished session is on disk before anything else happens; other changes are encoded off the main thread, newest value only, and flushed when Kesta leaves the screen (`StoredFile`).
  - A file that no longer reads whole is copied aside, then read value by value, so one bad session costs only itself.
  - Start a new plan moves finished sessions, fitness and built workouts to `training-kept.json` until the next plan takes them.
  - **Time zones.** A plan's days are stored as the instant each starts, with the time zone they're in. When the iPhone's zone changes, or a plan arrives from the account, they move to the same calendar days in the new zone (`TrainingBlock.reanchored`). The account always holds them in GMT and the revision stays, so two devices in different places never disagree.
- **Plan sync** (`PlanSync`): the iPhone's copy is the one the app runs on; Firestore queues writes offline.
  - **Finished sessions, fitness and built workouts** are one document each (`history`, `fitness`, `workouts`). They merge by ID across devices, so two phones never lose or double a session, and only what changed is written. They belong to the athlete, not to one plan: a new block or Start a new plan keeps them. If the account refuses a batch, each document goes on its own, so one bad one never holds back the rest.
  - **Built workouts** merge three ways: this iPhone's, the account's, and the ones the account was last known to hold (`AccountMerge.library`). That tells a workout deleted on one side from one added on the other, also after days offline.
  - **The plan** is the block document plus the `users/{uid}` pointer. On launch, after reading the account: an empty iPhone restores; the same block takes the higher `revision` (a phone that was offline takes the account's newer plan instead of overwriting it, and the rules refuse a lower revision); at the same revision the account's copy wins, so two phones that both changed the plan offline end on the same one, and the later one's change is lost; a phone whose block the account confirmed follows it to a block another device started; and a plan made on this iPhone that the account never had, while the account has another, waits for the athlete to choose on Today (`State.conflict`). What the account confirmed is kept with its user ID, so it never counts for another account.
  - **A newer app's plan** (a higher `schemaVersion`) is neither read nor replaced: `PlanSync.needsUpdate`, and Settings asks to update Kesta. Sessions still sync.
  - Listeners on the newest block and the three collections bring other devices' changes in; a change from the account is saved without being sent back. Sync retries on reconnect and when the app comes to the foreground.
  - Onboarding waits up to 10 s for the account while online, so a slow restore never shows onboarding over a plan the account has.
- **Sign in with Apple** (`AppEnvironment+Account.swift`, `AccountService`): linking keeps the same account.
  - If the Apple Account already has a Kesta account, the athlete is asked, then this iPhone joins it: glasses workouts are saved here, the glasses unlinked, sync stops, the new account signs in, and sync starts there. Sessions, fitness and workouts merge; two plans meet the usual choice. The account it left is then deleted through a second Firebase connection signed in as that account.
  - If Firebase signs out by itself (the account was deleted elsewhere), the training on this iPhone moves to a new account.
- **Delete all data** (`AppEnvironment.deleteEverything`): the server goes first, so a failure leaves this iPhone's copy and a retry starts from a whole account. An account linked to Apple needs a new sign-in with Apple; then the data goes, the Apple token is revoked, the user is deleted, and every file and setting on the iPhone goes. Firestore's own cache is cleared at the next launch, the only time it can be.
- **Backend config** lives in `firebase/` (`firebase.json`): Firestore rules, the Remote Config template, and the Auth providers (anonymous), deployed with the Firebase CLI. `.firebaserc` is git-ignored, so the project ID stays out of the repo.
- **Security rules** (`firebase/firestore.rules`): owner-only read and write, field-shape validation on writes, no client-writable privileged fields, only the fields the app writes and bounded lists and text, and block revisions that only go up (the same revision again must be the same block). The owner can delete anything in their account; the app does so for built workouts, and for the rest only with the whole account. `firebase/tests` checks them against the local emulator (`npm test` there; demo project, no backend).
- **Auth:** anonymous at first launch. "Keep your progress" links Sign in with Apple to it. Nothing depends on an account being anonymous or linked.
- **App Check:** required for AI Logic. Use the debug provider in DEBUG Simulator builds and App Attest on devices. Debug tokens are never committed.
  - Enforced for AI Logic only. Firestore is **unenforced** (requests are counted, not refused) because the SPECS Lens can't get an App Check token. Firestore data stays protected by the security rules (each document readable and writable only by its owner; link codes readable only by exact code, for 10 minutes).
- **Remote Config** (template in `firebase/remoteconfig.template.json`): `ai_cloud_model`, `ai_cloud_model_fast`, `ai_routing` (JSON task → mode), `ai_adapt_budget_ms` (clamped to 0.5–5 s in the app), and `feature_*` flags as features land. Defaults are bundled in-app, so the app works on first launch offline.

### Payments, analytics, crash reports and reminders

| Part | Where | How it works |
|---|---|---|
| Kesta Pro | `PurchaseService` (RevenueCat), `AccessPolicy` (ProductKit) | The RevenueCat customer is the account's uid, so a subscription follows the account. One entitlement, `premium`. `AccessPolicy` is pure and tested: it combines the subscription's status, the Remote Config switches and the number of finished sessions. An unknown status opens everything, and so does a purchase Apple confirms but RevenueCat hasn't moved to the account yet. |
| Paywall | `Features/Paywall` | Native SwiftUI over RevenueCat's current offering. `SessionLauncher` asks before a session starts, so a running session is never interrupted, and starts the requested one after a purchase. |
| Analytics | `AnalyticsEvent` (ProductKit), `PostHogAnalytics` (TelemetryKit) | A closed list of events with fixed properties, and an `AnalyticsContext` every event carries. Screen capture, replay, surveys, automatic events and location lookup are off. No health values, fitness results, locations or written words. What to watch: [`ANALYTICS.md`](ANALYTICS.md). |
| Crash reports | `CrashReporter` (Crashlytics) | Off in `Info.plist`, turned on in code once sharing is known to be allowed. Failures that don't crash (`AnalyticsEvent.Problem`) go here too, with the service's error code. |
| Reminders | `ReminderService`, `ReminderPlanner` (ProductKit) | Local notifications for the next two weeks of planned sessions, rebuilt whenever the plan changes. One more before a free trial ends. Anything pending that Kesta didn't schedule is cancelled at launch. |
| Updating in place | `EarlierVersion` | Once, before anything opens a cache: removes the settings, files and caches an earlier version left on the iPhone, keeps a choice not to share usage, and lets Kai say it's a new version. |

`AnalyticsConsent` decides sharing for both analytics and crash reports: the athlete's choice, or their region's default before they've made one. Keys come from the git-ignored `KestaKeys.plist`; without a key, that part does nothing.

## 7. Shared session format (`shared/`)

- `shared/schema/session.schema.json` is the JSON Schema for `SessionStructure` plus `SessionSnapshot` (the live state any display renders).
- `shared/examples/*.json` holds canonical sessions (e.g. a 4 × 4 on the indoor bike) and snapshot sequences. The Lens uses them as its simulated data in the preview.
- **Future live link** (not in P0): the iPhone publishes `SessionSnapshot` about once a second to `users/{uid}/live/current`, and the Lens and Watch subscribe. Because the format is shared now, adding this later is plumbing, not redesign.

## 8. Demo and debug support

- **Demo signals:** a Settings toggle plus a `-demoSignals` launch argument for recordings. Pick a scenario (`steady`, `runsHot`, `slowRecovery`). The session UI shows a persistent "Demo signals" label.
- **Hybrid debug:** Settings → Developer: Auto / Force on-device / Force cloud, plus the model-used badge on every AI output.
- **Simulator routes:** GPX files in `Resources/` for outdoor-run demos.

## 9. Testing strategy (lean)

- **Unit tests only where exactness matters.** Tests cover TrainingKit formulas (against published worked examples), the safety and progression rules, `PlanChange` apply and undo, the session timeline and engine (virtual clock), and the router's fallback order.
- **Everything else is verified by use.** Run the app in the Simulator with `FakeCoach` fixtures and demo signals, and inspect screenshots of each state. The on-device model may be exercised freely. Cloud (Gemini) calls happen only with the user's OK.
