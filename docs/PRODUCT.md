# Kesta: Product Spec

> Kesta is an interval-training coach for cardiovascular fitness. It plans the right session for you, guides you through it hands-free, and adapts as you go.

Status: living document. Owner: product/engineering (agent-maintained). Last major revision: 2026-11-17.

---

## 1. Who it's for

Adults who want **measurably better cardio fitness** and will do structured cardio 2–5 times a week. The experience fits every level, from "I jog now and then" to "I race."

- **Any cardio:** running (outdoor and treadmill), cycling (outdoor and indoor), rowing, ski erg, elliptical, air bike, brisk walking or hiking, and swimming for easy sessions (the phone stays poolside, so no live heart rate or GPS, and cues need waterproof headphones).
- **The number we optimize:** VO2 max, the body's maximum rate of oxygen use. It is one of the strongest measurable predictors of long-term health, and interval training is the most time-efficient way to raise it.
- **The promise we sell:** *your heart and lungs get fitter, and you can see it.* Most people have never had a lab VO2 max test, so Kesta estimates it honestly, labels its source, and improves the estimate with benchmark tests. Because VO2 max is hard to measure, Kesta also shows the things that move with it: speed and endurance on each machine (the longest, farthest and fastest workouts), resting heart rate and heart-rate recovery from Apple Health, and a projection of where the trend is heading.

## 2. The problem, from first principles

1. **Intervals work, but doing them right is hard.** You have to pick the right session for your level, hit the right intensity, know when each rep starts and ends, and progress without getting hurt or burning out.
2. **Generic plans don't fit your level or your week.** Life happens and the plan breaks. Most apps then either guilt you or silently drift.
3. **You can't read a phone during a hard interval.** Your eyes and hands are busy and your heart rate is 170. Guidance has to come through sound, haptics, a glance, or glasses.
4. **Fitness data is often dishonest.** Apps show zones and heart rates they never measured. Trust dies the first time a number is obviously wrong.

## 3. Product principles

These are tie-breakers. When a design decision is unclear, the earlier principle wins.

1. **Safe by default.** Hard-coded training rules cap intensity and load progression. The AI proposes and the rules decide. See [TRAINING.md](TRAINING.md).
2. **Honest data.** Never show a number we didn't measure. Estimates are labeled with their source. If there's no heart rate, the UI says so and coaches by perceived effort instead.
3. **Value before effort.** The first workout is ready within about 2 minutes of opening the app. We never ask a question we don't use, and every question says why we ask it.
4. **One clear next action.** The Today screen always says what to do and why it matters today.
5. **Eyes up, hands free.** During a session, voice and haptics carry the guidance. Screens are glanceable at arm's length and touch targets are big. Glasses and watches are first-class views.
6. **Talk to it like a coach.** You change the plan in plain language. Kesta replies with a small, precise preview of what will change. Changes are applied on confirmation and can be undone.
7. **Adapts, never punishes.** Missed sessions reshape the plan. No streak guilt, and no cramming missed hard sessions.
8. **Works offline.** Training happens in basements, hotel gyms and trails. The core loop works with no network.
9. **Device-neutral.** The *session* is the product. Phone, watch and glasses are views onto the same live session.

## 4. Core loop

```
Onboard ──► Today ──► Session ──► Debrief ──► Adapt ──┐
              ▲                                       │
              └────────────── next session ◄──────────┘
                     every 4–6 weeks: Benchmark ──► Progress
```

## 5. iPhone experience

### 5.1 Onboarding: first workout in about 2 minutes

There are about 7 short steps, one decision per screen, and each one shows why we ask it. Anonymous sign-in happens silently at launch. **Sign in with Apple** is offered after the first session ("Keep your progress"), not before any value.

| # | Step | What we ask | Why we ask (shown to the user) | Used for |
|---|------|-------------|--------------------------------|----------|
| 1 | Goal | What you want: get fitter overall, train for an event, or come back from a break | "So the plan aims at the right target." | Block shape, tone |
| 2 | Cardio | Which cardio you do or have access to (multi-select modes, indoor/outdoor) | "We'll only plan sessions you can actually do." | Session mode selection |
| 3 | Current level | Sessions per week now, typical duration, and how hard (self-declared) | "Your plan starts where you are." | Starting load, level |
| 4 | Fitness | Do you know your fitness? Choose one: import VO2 max from Apple Health, enter a recent result (e.g. 5 km time or 12-min distance), or "not sure" | "This sets your starting VO2 max." | Starting VO2 max and its source |
| 5 | Body | Birth year, sex, weight (optionally resting and max heart rate) | "Heart-rate zones and fitness norms depend on these." | HR zones, norms, formulas |
| 6 | Schedule | Days per week, time per session, fixed or flexible days | "We fit the plan to your week." | Weekly structure |
| 7 | Health check | A short PAR-Q+-style screen (heart conditions, chest pain, dizziness, injuries, pregnancy) | "Intervals are demanding; this keeps you safe." | A "yes" on any item shows a doctor-clearance recommendation and caps intensity at moderate until the user confirms clearance |

Then comes **the plan reveal.** This week's sessions appear immediately and the first session is startable today. The later weeks of the block fill in while the user reads, with no blocking spinner. Apple Health permissions are requested in context (step 4, or when first connecting heart rate), never as a wall.

### 5.2 Plan

- A **training block** runs 6–12 weeks toward a target VO2 max. It is built from phases (base, build, peak) with a lighter week every 3–4 weeks.
- **Rolling detail:** the next 1–2 weeks are fully specified (every interval). Later weeks are outlined by session type and get filled in as they approach. Adapting therefore feels natural instead of like constant rewriting.
- **Week view:** each session shows its name ("4 × 4 min", "Aerobic base", "Fitness test"), its duration, its effort, and an intensity strip. The name never repeats the duration or effort shown beside it.
- **Edit by talking:**
  - Examples: "Move Thursday to Friday." "I'm travelling 15–22 Dec, hotel gym only." "Keep sessions under 30 minutes." "Swap Saturday's run for the bike."
  - Kesta shows a **change preview** (moved, removed or changed items, each with a one-line reason). The user chooses Apply or Cancel. Applied edits can be undone.
  - Edits are *small changes*, never a silent regeneration of the whole plan.

### 5.3 Today

- **Session card:** the name, the duration, *why today* ("builds your top-end aerobic power"), a structure strip (interval blocks colored by intensity), the mode and equipment, and a Start button.
- **Rest day:** a short note on why rest matters, the next session, and "Train anyway" (which suggests an easy session).
- **Adjustment notices:** when Kesta has changed something, it says so in one line, for example "Thursday adjusted: 5 reps → 4, since you rated Monday *too hard*."

### 5.4 Session (the hero experience)

**Before the start** is a single screen. The mode is pre-selected. Signal sources are shown honestly: GPS (outdoor), heart rate (source or "none"), and *Demo signals* when demo mode is on. There is an audio cues toggle and one big Start.

**Live screen** (designed to read at arm's length):
- The current interval name and a large countdown (time or distance left).
- **Target vs. actual:** the target effort as a zone color, an effort word (*Easy, Steady, Hard, Very hard*), an RPE number, and the HR range when HR exists. Beside it, the actual reading: HR if we have it, pace and route outdoors. With no measured signal, it prompts for effort.
- A whole-session progress strip, "next up," and big Pause / Skip / +1 min controls.
- When the phone is locked, a Live Activity shows the same essentials.

**Voice and haptics** carry the session:
- Interval start: "Rep 2 of 4. Four minutes, hard. Aim for 165 to 175."
- Halfway, a last-10-seconds countdown, and the interval end.
- Audio ducks music instead of stopping it.

**Adapts in the moment:**
- **Triggers:** HR stays above the target ceiling during work, HR fails to recover during rest, or the user taps *Too hard*.
- Kesta changes the *remaining* intervals (shorter reps, longer rest, or one fewer rep), announces it in one sentence, and logs why.
- The rules engine decides whether to adjust and what is allowed. The coach phrases it.
- This works offline and with the phone locked. The coach prepares its responses on-device when the session starts.

**Ends** with an automatic cooldown and a gentle prompt to rate the session.

### 5.5 Debrief

- **Effort check:** one tap per hard interval (*Easy / Right / Hard / Too hard*), or one overall rating if the user is in a hurry.
- **Summary:** planned vs. done, time in the target zone (only when HR was measured), an HR or pace chart for measured signals only, and the route outdoors.
- **Coach note:** 2–3 sentences on what this session means and what comes next. It is specific, uses the numbers, and never hypes.
- The workout is saved to Apple Health when permitted.

### 5.6 Adapt

- After every session, the upcoming similar sessions are adjusted using completion, effort ratings and HR response, within the progression rules. The change shows up on Today.
- **Missed sessions:** the week reshuffles without cramming. Two or more missed weeks step the block back a phase.
- **Big changes** (travel, illness, a new goal) go through *Edit by talking*.

### 5.7 Benchmarks and progress

- **Benchmarks** are guided exactly like sessions, using a validated test per mode: the 12-minute Cooper run, the 1.5-mile run, the 1-mile Rockport walk, and a cycling ramp test. They are scheduled in week 1 (if there's no known VO2 max) and then every 4–6 weeks.
- **Progress screen:**
  - A cardio fitness (VO2 max) trend. Each point is labeled by source (benchmark, Apple Health, estimate) and date. With enough measured values, a projection to the block's end with its range, said as a projection, not a promise.
  - Records on every machine (longest, farthest, fastest), from Kesta, the glasses and other apps' workouts in Apple Health; GPS best efforts outdoors; race times predicted from recent runs.
  - Easy and hard time this week against the 80/20 aim, and resting heart rate and heart-rate recovery from Apple Health.
  - Every finished session, by month.
  - A fitness band for your age and sex.
  - Weekly hard-minutes and consistency.
  - Planned vs. achieved target.

### 5.8 Workouts outside the plan

- **Build a workout** (Today or Plan, +): a machine, a warm-up, a main set (one steady effort, or reps in sets), a cool-down. The shape draws as it's built, and the rules say what they changed (a longer warm-up before hard work, say). Run it now, save it, or put it in the plan with a preview and Undo.
- **Start from** five well-known sessions: zone 2, long easy, 4 × 4, tempo and 30/30s.
- **Train anyway** on a rest day opens the same list. Workouts outside the plan count toward the week, records and history, and never change the plan.

### 5.9 Devices

- **Sessions are device-neutral.** Sources feed a session (timer, GPS, heart rate, demo signals) and displays render it (iPhone, Live Activity, Specs; Apple Watch later).
- **Settings → Devices:**
  - *Apple Watch:* coming soon. It will be the primary heart-rate source and a session display.
  - *Specs:* the glasses session view.
  - *Demo signals:* simulated, clearly labeled.

## 6. Specs (glasses) experience

The full design is owned by the Lens planning brief in `devpost/design-brief.md`, written with the Devpost `plan-lens` skill. This section is only the product framing.

- **The moment:** mid-session on an indoor bike, the essentials are in your view, with no phone to pick up and no wrist to check.
- **In view:** the current interval and countdown, target vs. current heart rate, what's next, and clear start/end cues.
- **Hands-free:** at most, a pinch to pause or skip.
- When the session ends, a short summary appears in view.
- In the Lens Studio preview, session and heart-rate data are simulated, in the same session format the iPhone app uses (see [ARCHITECTURE.md](ARCHITECTURE.md)).

## 7. Scope for the first release

**P0, must ship by 2026-11-29 (iPhone):**
- Onboarding, plan generation with progressive reveal, the week view, and Today.
- Guided session:
  - Timer engine and voice and haptic cues.
  - Demo heart-rate signal, plus outdoor GPS pace and route (simulated route in the Simulator).
  - Mid-session adaptation.
- Debrief with effort check and coach note.
- Adaptation after each session.
- Edit by talking with a change preview and undo.
- Benchmarks: Cooper, 1.5-mile, and the cycling ramp test, plus the VO2 max progress chart.
- Firebase: Authentication (anonymous, then Sign in with Apple), Firestore, App Check, and Remote Config.
- Visible hybrid indicator: a small "on-device / cloud" badge on AI output, plus a debug switch that forces either path.

**P1, if time allows:** a Live Activity, Apple Health workout write-back, Apple Health VO2 max import, and the Rockport walk test.

**Not now:** an Apple Watch app, Bluetooth sensors, social features, Android, and web.

**Kesta Pro:** the first three finished sessions are free, with everything in them. After that, starting a session, messaging Kai and building a new plan need Kesta Pro (yearly or monthly, through the App Store). Always free: seeing and moving the plan, history, progress, settings, and deleting everything. The paywall is shown once after onboarding, easy to put away, and never during a session. If Kesta can't tell whether someone has paid, it lets them train.

**Specs Lens:** scoped by `devpost/design-brief.md`. Due 2026-12-07.

## 8. Quality bar

- **Speed:** first launch to session started in under 2 minutes. A plain-language edit returns a preview in under 10 s, and the on-device path should feel instant.
- **Accessibility:** every screen works with Dynamic Type (up to AX sizes), VoiceOver and Reduce Motion. Intensity is never conveyed by color alone (effort words and RPE numbers are always shown).
- **Reliability:** a session survives app backgrounding, phone lock and a crash. State is persisted locally every few seconds.
- **No dead ends and no placeholder UI** in the build we demo. Anything unfinished is hidden, not stubbed.
- **Copy voice:**
  - Calm, precise and warm, like a good coach. Short sentences.
  - Numbers over adjectives.
  - No hype, no exclamation marks, no guilt.

## 9. Design direction (to be refined into a design system during the build)

- **One intensity scale everywhere:** five effort levels, each with a consistent color, word and RPE range. They look identical on iPhone, Live Activity and Specs, so a glance means the same thing on every device.
- **The session UI is a different mode from the rest of the app.** It is high-contrast and dark, with large monospaced numerals and minimal chrome.
- **The rest of the app** follows native iOS 27 design (Liquid Glass for navigation chrome only). The content is calm and roomy, and typography carries the hierarchy.
- **Motion** communicates state changes (interval start/end, an adjustment applied), never decoration. It respects Reduce Motion.
- **Haptics** form a small, consistent vocabulary: interval start, last-10-seconds tick, interval end, and adjustment applied.
