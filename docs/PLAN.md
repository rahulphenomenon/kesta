# Build Plan

Dates are 2026. Update the status column as work lands, and keep this file honest.

## iPhone app → Firebase #BuildHybridAI (due Mon Nov 30, 2 PM PT)

| Dates | Milestone | Done when | Status |
|---|---|---|---|
| Nov 17 | Foundations | Product, training, architecture and hackathon docs; agent instructions; license | in progress |
| Nov 18 | Skeleton | Xcode project in `ios/` builds and runs; Firebase configured (Auth anonymous, Firestore, App Check debug, Remote Config); hybrid "hello" call shows the on-device/cloud badge in the Simulator | done, except the first real cloud call (needs the user's OK): see Nov 18 notes |
| Nov 19 | Domain core | `TrainingKit` models, interval grammar, `TrainingRules` (zones, formulas, progression and safety clamps) with unit tests | done: see Nov 19–23 notes |
| Nov 20–21 | Plan generation | Onboarding flow; cloud block outline plus on-device week detail; progressive plan reveal; Firestore persistence; week view and Today | done: AI-shaped plans (Gemini 4 Hydrogen, on-device fallback, rules always decide) and Firestore sync verified in the Simulator; `detailWeek` deferred (see Nov 19–23 notes) |
| Nov 22–23 | Session engine | Interval state machine, voice and haptics, demo HR signal, GPS (simulated route), live screen, crash-safe state | done: see Nov 24 and Nov 25 notes |
| Nov 24 | Mid-session adaptation | Triggers, then rules, then the on-device coach phrasing it; works in airplane mode | done in the foreground (rules apply the change, on-device coach phrases it, template fallback); airplane-mode run not yet recorded |
| Nov 25 | Debrief and adapt | Effort check, summary, coach note, post-session plan adjustment | done: see Nov 24 notes |
| Nov 26 | Edit by talking | Plain-language edits produce a change preview, apply, undo; hybrid routing | done: on-device, with preview and Undo (see Nov 26 notes, later) |
| Nov 27 | Benchmarks and progress | Cooper, 1.5-mile and ramp test; VO2 max chart with sources; fitness band | done: tests, VO2 max chart with sources, projection, records and heart trends; the fitness band (FRIEND percentiles) is cut |
| Nov 28 | Polish | Design pass, accessibility pass, edge cases, performance; P1 items if time allows (Live Activity, Health write-back) | Live Activity and Health write-back done |
| Nov 29 | Ship | Repo public with README; video recorded, edited and uploaded; Devpost form submitted by 6 PM PT | |
| Nov 30 | The coach | Talk to the coach mid-workout (speech, Gemini with on-device fallback, rules decide); the Coach tab (Gemini 4 Hydrogen as an agent with tools, on-device fallback, change cards with Undo); time away with free days; plan reveal by name; coral accent; TestFlight | in progress: see Nov 30 notes |
| Nov 25 | SPECS link, iPhone side | Settings → Link glasses; the next session per machine sent after `TrainingRules`; results imported into history | done: round trip verified in the Simulator against the dev project with `firebase/tools/lens-standin.mjs` playing the Lens (see Nov 25 notes, night). Unlink, relink and a live import verified Nov 27; link-screen error states not yet exercised by hand |

### Nov 18 notes

- **Done:**
  - `ios/Kesta/Kesta.xcodeproj` (target "Kesta", Swift 6, iOS 27.0) links the five Firebase products and KestaKit.
  - KestaKit has `TrainingKit`, `SessionKit` and `CoachKit` targets, plus `TrainingKitTests` and `CoachKitTests`.
  - `CoachKit` has the `Coach` protocol, the `HybridRouter` planner (fallback order unit-tested), `FirebaseCoach` (Apple `LanguageModelSession` over `SystemLanguageModel` and `GeminiLanguageModel`, with per-attempt timeouts and typed fallback reasons), `FakeCoach` and copy rules.
  - Firebase project configured from the CLI: iOS app registered, AI Logic enabled, Anonymous Auth on, Firestore rules and the Remote Config template deployed from `firebase/`, App Check debug token registered, and App Check enforced for Firestore and AI Logic.
  - Verified in the Simulator (iPhone 18 Pro, iOS 27.2): anonymous sign-in, the Firestore account document (written under App Check enforcement), the App Check token, the Remote Config fetch, and the on-device model ready.
  - On-device coach check verified in the Simulator: structured output through Apple's on-device model, the source shown on the route chain, about 3 s warm (the model is prewarmed at launch).
  - Visual language set: the coach's whiteboard (enamel board ground, marker-black ink, coach blue for the coach's words and controls, flat marker colours for the five effort levels), condensed tabular notation numerals, and the marker underline as the signature mark. Tokens live in the asset catalog with light and dark values. App icon ("4×4" with a marker underline) is rendered by `ios/Tools/RenderAppIcon.swift`. The launch screen uses the board colour.
  - System check verified in light and dark, at AX5, and on the iPhone 17e.
  - Apple Team ID set on the Firebase iOS app, so App Attest can validate release builds.
- **Open:**
  - The cloud badge needs one real Gemini call, which waits for the user's OK (cost rule). Pick Route → Cloud in the System check and run it.
  - Add the App Attest entitlement on the first device build.

### Nov 19–23 notes

- **Done:**
  - `TrainingKit` domain: athlete profile, effort scale, session structure (a tree of blocks), session builders for each archetype, and the rule-based planner. The planner enforces the safety rules: no back-to-back hard days, warm-up of 8 min or more, cool-down of 5 min or more, a 15% cap on weekly hard-minute growth, Steady-only intensity with a health-screen flag until clearance, the over-65 beginner gate, and never going over the athlete's longest session. Each goal shapes the plan: "train for an event" fits the block to the event date (6–12 weeks), and "come back from a break" starts one level gentler. Unit-tested in `TrainingKitTests`.
  - Onboarding: welcome, then goal (with event date), cardio modes, current routine, fitness (12-minute run, 1.5-mile run, lab value or estimate), basics, schedule and the health screen. Number fields share one focus state per screen, accept digits only, cap their length, and parse either decimal separator.
  - Plan reveal: starting VO2 max with its source, the block's target, and this week's sessions over their interval profiles.
  - Today (week strip, today's session, coming up), Plan (every week, with phase and lighter weeks), session detail (warm-up, main set, cool-down, how the effort feels) and Settings (health clearance when flagged, start over, the System check under Developer in debug builds).
  - The plan is stored on device as JSON in Application Support, with complete file protection.
  - Verified in the Simulator in light and dark, end to end: onboarding, reveal, Today, Plan, session detail, Settings and start over.
  - **AI-shaped plans** (`outlineBlock`): the rules fix a `PlanFrame` (weeks, phases, days, safety limits, allowed session types per phase). The coach chooses the hard-session type per phase, how easy sessions grow, and one sentence on why the plan suits the athlete. `RuleBasedPlanner` validates and clamps every choice (hostile-guidance tests prove a safe plan either way). The reveal shows the explanation with its source badge. Cloud first (`gemini-4-hydrogen`, low reasoning, about 10 s, 15 s timeout), then on-device, then rules. Verified end to end in the Simulator on device and in the cloud.
  - **Prompt evals:** a free on-device eval and a cloud eval (one Gemini request per athlete) in `CoachKitTests`, both manual. 18 Gemini calls were used to tune the prompt (budget 30).
  - **Firestore sync:** profile and current block write through to `users/{uid}` and `users/{uid}/blocks/{blockId}`; an empty iPhone restores from the account (verified by uninstall and reinstall); Start over clears the account copy. Rules deployed.
- **Open:**
  - `detailWeek` (AI-chosen session parameters): session parameters come from the rules' progression ladders for now.
  - Restoring from the account shows onboarding for a moment before the plan appears.
  - Benchmarks are mentioned in onboarding copy ("a fitness test later") and land on Nov 27.

### Nov 30 notes

- **TestFlight:** Kesta 1.0 (202611301038, the Nov 28 code plus the background-mode fix) is uploaded as the new app, in an internal group and in the external "Public" group, and waiting for Beta App Review. Public link: https://testflight.apple.com/join/vwFAxmBH (works once approved). App Store Connect rejects the `workout-processing` background mode on iPhone; it's gone.
- **The coach, mid-workout (`midSession`):** the rules decide what each kind of report allows; Gemini reads the words with signal, the on-device model without. On-device eval (`KESTA_LIVE_EVAL=1 swift test --filter MidSessionEval`) gets all ten reports right, including skip and end; code says what changed so the reply always matches the rules. The model also sizes the change within the rules' limits. Skipping a step and ending the workout work by voice (verified in the Simulator: a typed "skip this one" moved on with "On to the next step.", and "I'm done, end the workout" opened the "Ended early" debrief).
- **The Coach tab (`coachChat`):** Gemini 4 Hydrogen with five tools; verified live on the vacation request (the right change, a good explanation; about 40 s before the profile and plan went into the prompt, which cuts the round trips). Gemini rejects a reasoning level with tools. The on-device path passes the plan-edit eval (10 of 10, including the vacation case) after time away moved to week-and-weekday slots.
- **Onboarding as a chat with Coach Kai** (afternoon): one iMessage-style thread with typing, a drawn picture message explaining the approach, chips, cards and a number composer; Apple Health VO2 max used when present, else estimated and said so; the plan arrives as a card. The Coach tab shares the same chat components. New icon: five rounded interval bars as a heart. Verified end to end on a fresh install in the Simulator.
- **Not yet verified:** speech on a real iPhone (the Simulator has no speech models); the Gemini agent's latency after the prompt change.

### Nov 27 notes (later): App Store readiness

The iPhone app ships as a new App Store app, Kesta (`app.kesta.ios`). See [`RELEASE.md`](RELEASE.md) for testing and releasing.

- **Done:**
  - **Delete all data** (Settings), as Guideline 5.1.1(v) requires. It deletes the linked glasses, every document under the account, the account itself and this iPhone's copy, then starts a fresh account. The rules now let owners delete their own documents, with tests.
  - **Consent before cloud AI**, as Guideline 5.1.2(i) requires:
    - a last onboarding step says what goes to Gemini and lets the athlete keep everything on the iPhone, and Settings → Coaching changes it;
    - without consent, every task runs on device and the iPhone's voice speaks.
  - **Privacy:** a policy (`docs/PRIVACY.md`, linked from Settings through Remote Config), a privacy manifest, and the no-export-encryption flag.
  - **Release:** the bundle ID is one setting (`KESTA_BUNDLE_ID`). `ios/Tools/release.sh` archives and uploads with the App Store identity and the production Firebase config, both kept in a git-ignored `release.local`.
- **Verified in the Simulator against the dev project:**
  - A fresh install through onboarding, choosing "Keep it on this iPhone": the plan was built on device.
  - Delete all data: the account was deleted, a fresh account was created, and the app returned to the welcome screen.
  - The deletion rules are deployed to the dev project.
- **Production Firebase is set up** (a separate project on Blaze, with `app.kesta.ios` registered):
  - the Kesta rules, Remote Config and Anonymous sign-in are deployed;
  - App Attest is registered, App Check is enforced for Firestore and AI Logic, and the AI APIs are on.
- **Verified with `release.sh --no-upload`:** tests pass, and the Release archive exports and signs for the App Store. The signed build carries the App Store bundle ID, the production Firebase config, the production App Attest environment and the privacy manifest. The run found two script bugs, now fixed: a reserved zsh name broke the export, and a failed export left the production config in the checkout.
- **New app icon, made in Icon Composer:** a heart built from an interval session. The work reps reach the outline and draw the heart; the recoveries between them sit low. It's one vermilion on near-black, with the reps and recoveries as two Liquid Glass layers, so iOS renders its default, dark, clear and tinted looks. Checked on the Simulator home screen.
- **Open:**
  - The first TestFlight upload. Kesta 1.0 archives and exports with the production config; it uploads once the App Store Connect record exists.
  - The glasses in production: the Lens can't pass App Check, so it needs Firestore App Check unenforced in production (as in dev) and a production Lens config.
  - A budget alert and a per-user AI Logic limit.
  - Sign in with Apple, so progress moves to a new iPhone.
  - Crash reporting beyond Xcode Organizer.

### Nov 27 notes: everything in one PR, verified on a Mac

PRs #3 and #4 are folded into #2's branch (`ios/session-loop-and-redesign`), which now holds all of the iPhone work.

- **Verified:**
  - An Xcode 27 build with no warnings in app code, and 139 package tests.
  - 27 Firestore rules checks in the emulator; the rules are deployed to the dev project.
  - In the Simulator against the dev project: a restore after reinstall (plan, history and glasses sessions), a session run, rated and synced, the receipt, Progress, and Unlink then a fresh link.
  - With `lens-standin.mjs` playing the Lens: a finished glasses workout imported while the app was open, and the next workout sent.
- **Fixed:**
  - **Glasses results:** the listener started a moment before the link reached the server, was refused, and never retried, so glasses workouts arrived only after a relaunch. It now waits for the confirmed link and retries.
  - **Sync, from an independent review:**
    - Every local plan change bumps the revision.
    - Dates compare at millisecond precision. Before, every change rewrote the whole history, and fitness points doubled after a round trip.
    - Only a new plan moves the account's pointer, so an offline phone can't pull the account back to an old plan.
    - A plan goes up only after reconciling.
    - Each kind of item syncs in its own batches and is resent if it fails.
    - The non-exercise estimate stays within 10–100.
    - Rules: a block from before revisions can be replaced.
  - **Glasses:**
    - Results written before this account linked a Lens are cleared, never imported.
    - Only a workout with every interval done completes a planned session.
    - The glasses get today's workout again each time the app comes back.
  - **Release builds:** the App Attest entitlement was missing, and the App Attest provider is now registered for the app. Without both, Firestore and AI Logic would refuse a TestFlight build.
  - **Rules tests:** the emulator config pointed at rules outside its folder, so the tests silently didn't run. They run now.
  - **Receipt:** a step skipped part way shows the time done.
- **Open:**
  - A two-device sync run.
  - The Lens side of the link fixes listed in the Nov 26 evening notes (shared format, rule 6).

### Nov 26 notes (evening): full pass on function, flows, design, security and reliability

Built on both open PRs (#2 merged into #3's branch). **Nothing here was compiled or run:** this pass had no Mac, and hosted macOS runners have no Xcode 27. TrainingKit and SessionKit were built and tested on Linux (Swift 6.4.3, 108 tests pass); the Firestore rules were tested in the local emulator (26 checks pass); app code was syntax-checked and reviewed by hand and by an independent pass for compile errors.

- **Done:**
  - **Sync rework** (ARCHITECTURE.md §6): finished sessions, fitness and built workouts are one document each under `history`, `fitness` and `workouts` and merge by ID; blocks carry `revision`, only go up, and are never deleted; a plan made on this iPhone while the account has another waits for the athlete's choice on Today; live listeners; retries on foreground. Fixed data loss: a new plan after reinstall or a slow restore deleted the account's history; clearing the health flag wiped history; saves while locked failed; an unreadable plan file was overwritten; Undo reverted glasses completions.
  - **Glasses:** a result can't mark the wrong session done, the plan changes only after the import commits, a landed import stops retrying, linking stops waiting after 15 s offline, and the rules stop re-linking from an old claim.
  - **Built workouts:** builder, library, five starting points, run now, save, or put in the plan with preview and Undo (TRAINING.md §3, "Workouts the athlete builds"). Train anyway on rest days. Workouts outside the plan show on their day.
  - **Plan states:** missed sessions say so and can't start late; a later session can move to today under the rules; end of block offers the next; Start over is Start a new plan and keeps history.
  - **Progress:** records on every machine (Kesta, glasses, Apple Health), VO2 max projection with range, Riegel race predictions, Apple Health VO2 max history, resting heart rate and heart-rate recovery, easy and hard time this week, all sessions.
  - **Design pass:** one signal colour per screen, hit targets, the big number scales with Dynamic Type, Reduce Motion everywhere, AX layouts, VoiceOver labels, a fitness test result can't be lost, plain-word copy, no decorative icons.
- **Not verified (needs a Mac):** an Xcode 27 build with no warnings, every new screen in the Simulator (Workouts, the builder, Progress sections, the two-plans card, end of block, missed state), and a two-device sync run. The Firestore rules need deploying to the dev project (`firebase deploy --only firestore:rules`) before the new sync works there.
- **Open:**
  - Lens side of the link fixes: echo `plannedSessionId` from the workout in each result, reuse one result ID per finished workout on retry, and delete `lensLinks/{code}` once linked (shared format change, rule 6).
  - The fitness band (FRIEND percentiles), Sign in with Apple ("Keep your progress"), editing weight and heart rates after onboarding, and switching machine on the start screen.

### Nov 26 notes (later)

- **Done:**
  - **Plan editing.** On the Plan tab:
    - "Tell Kesta what changed" (on-device, two small steps: kind, then details; code resolves days; free eval 9 of 9).
    - "Edit machines, days and session length".
    - A before-and-after preview, then Undo.
    - The rules (`Replan.swift`, `PlanEdit.swift`):
      - keep everything done, plus the block's start, fitness and target;
      - keep rating step-backs and still-allowed machines;
      - give a new machine its share of sessions;
      - never put hard days back to back across the edit;
      - refuse intervals on swim or walk, tests on the wrong machine, taken days and the past, with a reason.
  - **Progress tab:**
    - VO2 max chart: real estimates only, target line, next test marked, nothing projected.
    - Best efforts from GPS routes: 1 km to half marathon, and ride distances, from timed routes; `BestEfforts.swift` has tests.
    - Sessions done vs due, hard minutes a week, best sessions, by machine.
  - The first test no longer drops the starting estimate from the history.
- **Verified in the Simulator:** away days, a refused swap (intervals in the pool), a machine change with only the affected sessions moving, Undo, and the Progress tab.
- **Not verified:** a real ride's best efforts (unit-tested only), imperial units.

### Nov 26 notes

- **Done: dark-only redesign around the session shape** (`DESIGN.md`), every screen.
  - Onboarding: the welcome draws a 4 × 4 shape. One question per screen, with a segmented progress bar. A new Apple Health step says what Kesta reads and saves, and fills in the basics when Health is already connected.
  - Building and the reveal: the plan draws in as rows of session shapes. Starting VO2 max counts up, then the target slides in.
  - Today: the week strip has a small shape per day, and the selection slides. The hero shape morphs between days. Each state is designed: planned, fitness test, done (a short receipt, with VO2 max for a test), rest, interrupted, plan changed.
  - Plan: VO2 max now and the target, the whole block as a score, pinned weeks. Rows zoom into the session detail.
  - Session detail and the start screen: the shape, each part and how it should feel, a custom audio control, and calm status rows (voice, GPS, heart rate).
  - Live session: one big countdown, the transcript line, heart-rate alert and coach cards, distance and pace, the live shape.
  - Debrief: a receipt that prints in, with the planned shape and what was done, the route map, the test result as its own receipt, then the rating and the coach's note.
  - Settings as plain rows: audio, heart-rate alerts, Apple Health, Demo, Developer. A custom ink switch, also used in onboarding.
  - Live Activity restyled to match.
- **Verified in the Simulator:**
  - Onboarding end to end, the plan reveal, Today in every state.
  - Plan, session detail, the start screen, a full outdoor fitness test with GPS and guided audio, the debrief with result entry and rating.
  - Crash recovery (pick up and discard), the Dynamic Island (compact and expanded) and the Lock Screen.
- **Found and fixed in review:**
  - The debrief bar covered the result field while typing.
  - The start screen claimed the coach voice when the iPhone voice would play.
  - Basics weren't filled from Health.
  - Mismatched switches.
  - Heart-rate alert copy.
  - Two agents' receipt shapes clashed.
  - Watch heart-rate claims removed everywhere: live heart rate comes from heart-rate AirPods or a Bluetooth strap.
- **Simulator note:** after reinstalling, the Simulator can keep a stale copy of the widget extension and show no Live Activity until the next rebuild. Not a code issue.
- **Open:** large accessibility sizes not re-checked after the redesign (deprioritised); haptics need a phone; plan editing; the VO2 max progress chart.

### Nov 25 notes (night)

- **Done:** the iPhone half of the SPECS link (ARCHITECTURE.md §6). Settings → Link glasses claims a code in one batch; Settings lists what each machine runs and offers Unlink. `TrainingRules.lensWorkout` turns the next planned session per machine into a Lens workout (clamped to the intensity cap, time steps only, steps over an hour split evenly, HRmax measured or the labelled Tanaka estimate) and refuses fitness tests, distance and open steps, steps under 10 s and more than 40 intervals, so that station shows its demo; unit-tested. Workouts resend on every plan change. Results are copied with every field into `users/{uid}/sessions/{resultId}` and deleted from the Lens in one batch; rules for that path deployed to the dev project. A Kesta workout finished in full marks its planned session done, so the next one goes out; demo and ended-early workouts never touch the plan. Today lists the day's glasses workouts ("on your glasses"), and a planned session done on the glasses shows its receipt on Today and Plan.
- **Verified:** with the stand-in script against the dev project: code claimed, all three stations got the right workouts (bike 4 × 3 min, cross trainer aerobic base, treadmill 3 × 4 min), a full bike result and a partial demo treadmill result imported, the planned bike session marked done and the next one sent.
- **Open:** typing a code, the link-screen error states and Unlink were not driven by hand (Simulator input wasn't available to the agent); no `#Preview` for the link screen and the Settings section (they need Firestore). The receipt on a glasses-finished day wasn't screenshotted.

### Nov 25 notes (evening)

- **Done:** guided audio from the plan (Off / Minimal / Guided, opening by context, heart-rate nudges with Mute, transcript), one voice per session, queued lines. Verified by recording every spoken line of full sessions in the Simulator.
- **In progress:** dark-only redesign around the session shape (`DESIGN.md`), screen by screen.
- **Decided:** no Gemini-written session scripts in the product (cost); may be shown for the hackathon demo only.

### Nov 25 notes (later)

- **Done:**
  - **Every machine, the athlete's week:** onboarding asks for the machines (now including swimming), days a week, days ruled out, the long day and the longest session. The planner rotates hard sessions through interval machines and easy ones through all of them, and puts a long aerobic session on the long day. Session rows show the machine.
  - **Fitness tests:** the block's first and last sessions. The athlete picks the test their machines allow; a test step runs until Done (or until GPS measures the distance); the debrief prefills the result and turns it into VO2 max with the test's formula. The first test resets the starting fitness and target. A fitness test never changes the training load (a bug where rating a test "Hard" rewrote the final test was found in the Simulator and fixed, with a test). Fitness history syncs (rules deployed).
  - **Outdoor GPS:** live distance and pace (speed when riding), distance tests that end themselves, a monochrome route map in the debrief and on saved sessions, and the route and distance saved to Apple Health. Verified with simulated routes.
  - **Live Activity and Dynamic Island** (new `KestaWidgets` extension): step, effort, the clock, the step strip and what's next. Verified on the Lock Screen and in the compact and expanded island.
  - **Crash recovery:** a session journal; Today offers to pick up, save or discard. Verified by killing the app mid-session: resumed paused at the right step, and saved to the right debrief.
  - **Haptics:** a Core Haptics vocabulary (work, rest, countdown, halfway, change, done) in place of the generic feedback.
  - **Faster launch:** HealthKit authorization checks blocked the main thread for seconds at launch; they now run off it.
  - Plan weeks no longer have a gap under their header; distance steps read as distances.
  - No Gemini calls this round (13 of the 20 approved used so far).
- **Open:**
  - Haptics need a feel-check on a phone (the Simulator has none).
  - Guided audio (a scripted session voiced by Gemini) waits on the go-ahead after the cost estimate.
  - Plan editing (change machines, talk to the plan) to align on next.
  - The VO2 max progress chart and fitness band.

### Nov 25 notes

- **Done:**
  - **Apple Health** (`HealthService`, `WorkoutRecorder`): HealthKit capability and usage strings. Live heart rate from a Watch or AirPods through an `HKWorkoutSession`, which also keeps the session running with the phone locked; workouts saved to Health (discarded for a false start). The start screen says where heart rate comes from and can connect Health. Settings → Heart rate shows the connection; simulated heart rate is a Demo toggle (on in debug only).
  - Onboarding: "From Apple Health" for starting fitness (VO2 max with its date) and "Fill from Apple Health" for the basics; resting heart rate from Health feeds the profile.
  - New app icon: the 4 × 4 interval profile in the monochrome palette, one rep in the signal colour.
  - Verified in the Simulator: permission sheet, measured heart rate during a session (no demo tag), workout saved to Health, onboarding fill with a partial Health profile.
  - An independent review found 10 issues; all fixed. Collection stops when the session ends (not when the debrief closes); demo and sped-up sessions never record a workout; "Saved to Apple Health" shows only after a successful save; a workout left running by a crash is ended at the next launch; heart rate isn't back-filled after time in the background; Health VO2 max and resting heart rate get the same ranges as typed values, and old VO2 max readings show their year; filling the basics from Health never changes the fitness answer.
  - **Coach voice:** cues rendered by Gemini TTS (`gemini-3.8-flash-lite-tts`) before the session, cached on the iPhone and played locally; the iPhone voice for anything not ready. Verified: 5 lines rendered, 3 hit the free-tier request quota and fell back, cached audio played with the route on-device only. 8 TTS requests used (13 Gemini requests of the 20 approved).
- **Open:**
  - Not yet run on a physical iPhone with a Watch.
  - Gemini TTS free-tier quota is low: a first session's lines may come partly from the iPhone voice until the cache fills.

### Nov 24 notes

- **Done:**
  - **Session engine** (`SessionKit`): `SessionEngine` (steps, pause, skip, extend, finish, cues for each step, halfway and the last three seconds), `DemoHeartRate` (always labelled demo; optionally runs above the zone from the second rep) and `AdaptationMonitor` (the §4 triggers). Unit-tested in `SessionKitTests`.
  - **Session rules** (`TrainingKit/SessionRules.swift`): shortening the remaining reps or lengthening the remaining recoveries, at most two changes a session, effort never raised; after a session, too hard or cut short gives one rep fewer next time (or more rest at the minimum), hard repeats the session, right or easy goes as planned. Unit-tested in `ProgressionTests`.
  - **Live session**: start screen, 3-2-1, the step, countdown, effort, demo heart rate against the zone, the session strip, Easier / Pause / Skip, end with confirmation. Voice cues duck music; haptics on each step, the last three seconds and each change. Dark in every appearance.
  - **Debrief**: a receipt (time, reps, work heart rate, heart-rate trace, rep table, changes), a four-way rating, then the on-device coach note and the plan change. Today shows the change and the finished session.
  - **New design**: monochrome tokens, SF Mono numerals, one signal colour (`DESIGN.md`). Every screen restyled.
  - The on-device adaptation budget is now 4 s (Remote Config `ai_adapt_budget_ms`, deployed). The rules apply the change at once; only the spoken line waits. The model is prewarmed at session start.
  - Debug builds: Settings → Developer → Session speed (1×, 10×, 30×), and any session can be started from its detail screen.
  - Coach prompts tuned with a free on-device eval and a 5-call Gemini eval (`SessionCoachingEval`, `CloudSessionCoachingEval`). The debrief's sentence on what comes next is written by code from the rules' change, so it is always true.
  - Checked at AX5 (the live session caps at AX2), on the iPhone 17e, and in dark mode.
  - Review fixes: a change made for a simulated heart rate never changes the plan; ending with work left counts as ending early, and a cut session steps the next one back even unrated; a false start can be discarded; missed sessions can't be started later; the count-in can be cancelled; finished sessions and the last plan change sync with the block (rules deployed).
- **Open:**
  - The locked-phone playbook (`prepareSessionPlaybook`). Crash-safe state, the Live Activity, GPS and the launch delay are done (Nov 25 notes, later).
  - Edit by talking, benchmarks and the progress chart.

## Lens → Learn AR with SPECS (due Mon Dec 7, 5 PM ET)

| Dates | Milestone | Done when | Status |
|---|---|---|---|
| Nov 17–18 | Plan | The user runs `plan-lens`; `devpost/design-brief.md` is approved | done |
| Nov 18–19 | First build | CLAD builds the brief; LEAF tests for each done criterion run in the preview | done Nov 17: all 5 LEAF scenarios pass in preview (225 checks); open design question on HR color at interval starts |
| Nov 20–Dec 2 | Iterate | Review in the preview against the brief's "After the build" checks; design notes, then fixes; align the session format with iOS | |
| Nov 18–21 | Three stations (brief Amendment 1) | Cross trainer (Zone 2) and treadmill (fartlek) stations with their own panels; one workout at a time; treadmill capture (DEMO); Link Kesta + workouts from the app + Save to Kesta (Amendment 2); LEAF tests for done criteria 6–10 | in progress: three stations built in the scene (stand-ins, panels, treadmill console) and running; linking, app workouts and Save to Kesta written and running in "not set up" mode. Live link test passed Nov 25 in the preview against the dev project (a script played the app): code shown, claimed, all three stations linked, a sent treadmill workout shown as From Kesta, Save to Kesta read back with sources kesta/demo. Fixed the same day: one pinch on Pause also ended the workout (End sat under Pause); Resume now takes Pause's spot, End is smaller below it, and pinches in the 0.6 s after the swap are ignored (C5 passes). Next: a real-glasses run of the iPhone side (built Nov 25), visual pass on new screens, LEAF tests for criteria 6–10, re-run 1–5 |
| Dec 3 | Live review | Submit for the live project review; apply the feedback | |
| Dec 4–5 | Polish and video | Preview recording, design-process segment, edit | |
| Dec 6 | Ship | Devpost form submitted by 6 PM ET | |
| Dec 7 | Buffer | Fixes only, before 5 PM ET | |

## Decisions log

- **2026-11-25:**
  - App Check enforcement turned off for Firestore (now "unenforced"); AI Logic stays enforced. The Lens talks to Firestore over REST and can't attest, so enforcement would refuse every link request. Rules still guard all data. A Snap Cloud relay was considered and rejected for this round (alpha access needed, a second backend, and a Firebase admin key outside Firebase).
  - Lens link set up locally: `KestaFirebaseConfig.ts` filled (not committed; it uses the iOS app's API key, which Firebase Auth and Firestore accept from the Lens), rules confirmed deployed, and the round trip verified in the preview. The iPhone side (Settings → Link glasses, sending workouts, importing results) is still not built.

- **2026-11-18:**
  - Lens Amendment 1: bike, cross trainer and treadmill stations. Cross trainer runs Zone 2 (`easy_aerobic`), treadmill runs fartlek (new `fartlek` archetype in TRAINING.md). Each demo workout is 5:00.
  - Treadmill capture in the preview reads the virtual console (labeled DEMO, source `demo`). Real camera capture is not built.
  - Lens Amendment 2: the Lens links to the user's account through a one-time code (`lensLinks/{code}` → `lenses/{lensUid}`). The app sends workouts per machine (`lenses/{lensUid}/workouts/{machine}`) and imports finished ones (`lenses/{lensUid}/results`). Contract: ARCHITECTURE.md §6 and `firebase/firestore.rules`. This replaces the earlier per-workout handoff code.
  - **Tracked for iOS (separate agent):** Settings → Link glasses (enter code, link, unlink); send the next planned session per machine after `TrainingRules`; import results into `users/{uid}/sessions` and delete them. Built Nov 25 (see Nov 25 notes, night).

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
- **2026-11-17 (iOS skeleton):**
  - The Firebase account was at its project quota, so Kesta uses an existing development project that was repurposed for it. The project ID is kept out of the repo (`.firebaserc` and `GoogleService-Info.plist` are git-ignored).
  - The Xcode project lives at `ios/Kesta/` (the Xcode 27 default layout), not `ios/` directly.
  - `CoachKitTests` was added beside `TrainingKitTests`, because the router's fallback order is safety-relevant and the testing strategy names it.
  - The app opened on the System check until onboarding landed. It now lives in Settings → Developer (debug builds only).
