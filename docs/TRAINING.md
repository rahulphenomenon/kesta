# Kesta: Training Model and Rules

This document defines the **deterministic training rules**, meaning everything that must be correct and safe regardless of what the AI says. The AI *chooses, composes, phrases and explains* within these rules. The rules engine (`TrainingRules` in the iOS app) *validates and clamps* every AI output against them.

> **Implementation rule:** every formula and threshold here has a code constant with a doc comment citing its source. Before shipping, verify each formula against its primary source and record that check in the code comment. Never tune these values by feel.

Kesta is not a medical device and does not give medical advice. The app says so in onboarding and in Settings.

---

## 1. Intensity model

There is one scale for every mode and every device.

| Level | Name (UI) | RPE (CR-10) | % HRmax | Talk test | Typical use |
|------:|-----------|-------------|---------|-----------|-------------|
| 1 | Recovery | 1–2 | 50–60% | Full conversation | Warm-up start, recovery |
| 2 | Easy | 3–4 | 60–70% | Comfortable sentences | Aerobic base, active rest |
| 3 | Steady | 5–6 | 70–80% | Short sentences | Tempo, long reps |
| 4 | Hard | 7–8 | 80–90% | A few words | Threshold and VO2 max intervals |
| 5 | Very hard | 9–10 | 90–100% | None | Short VO2 max and sprint reps |

- **HRmax:** use the measured value if the user provides one. Otherwise use the Tanaka estimate, **208 − 0.7 × age** (Tanaka, Monahan & Seals, *JACC* 2001), labeled "estimated."
- **HR zones** are percentages of HRmax (above). When resting HR is known, the heart-rate-reserve method (Karvonen) is an option for advanced users later; it is not in P0.
- **Without HR:** targets are expressed as effort words and RPE, and the session coaches by feel. We never display an HR zone that wasn't computed from a measured HR.
- **Pace and power targets** (P1) come from benchmark results. They are never invented by the AI.

## 2. Session library (archetypes)

The AI composes sessions **only** from these archetypes, filling the parameters within the stated ranges. Every hard session includes a warm-up of **8 minutes or more** (ending with 2–3 short pickups) and a cool-down of **5 minutes or more**.

| ID | Archetype | Work | Recovery | Reps / sets | Level gate |
|----|-----------|------|----------|-------------|------------|
| `easy_aerobic` | Easy aerobic | 20–60 min at L2 | n/a | 1 | All |
| `long_aerobic` | Long aerobic | 30–90 min at L2: 1.5 × the week's easy session, within the athlete's longest session | n/a | 1 | All, on the athlete's long day |
| `tempo` | Tempo | 2 × 8–15 min at L3 | 2–3 min at L2 | 2–3 | All |
| `fartlek` | Fartlek ("speed play"; Holmér, Sweden, 1930s) | Surges of 30 s–3 min at L3–L4 | 45 s–3 min at L2 between surges | 4–10 surges | All |
| `norwegian_4x4` | 4 × 4 (Helgerud et al., 2007) | 4 min at L4–L5 (85–95% HRmax) | 3 min active at L2–L3 | 2–4 (4 standard) | Beginner+ (beginners start at 2–3 reps) |
| `long_intervals` | Long intervals | 3–5 min at L4 | 2–3 min at L2 | 3–6 | Intermediate+ |
| `short_intervals` | 30/30s | 30 s at L5 | 30 s at L1–L2 | 8–20, in 1–2 sets | Intermediate+ |
| `ronnestad_30_15` | 30/15s (Rønnestad et al., 2015) | 30 s at L5 | 15 s at L1–L2 | 3 sets × 10–13 reps, 3 min between sets | Advanced |
| `hills` | Hill repeats (run only) | 45–90 s uphill at L4–L5 | Walk or jog down | 6–10 | Intermediate+ |
| `sprint_intervals` | Sprint intervals (SIT) | 20–30 s all-out | 2–4 min easy | 4–8 | Advanced only, never in week 1 |
| `benchmark` | Benchmark test (§5) | Protocol-defined | n/a | 1 | All, scheduled |

- **Fartlek:** the ranges above are Kesta's choice, kept inside the library's existing L3–L4 work and L2 recovery levels. Surge lengths vary within a session. Verify the archetype against a primary source before the iOS rules engine ships it.
- **Demo sessions** (the SPECS Lens fixtures in `devpost/design-brief.md`) are shortened to 5:00 to show the logic. They are fixtures, not plans, so the warm-up and cool-down minimums don't apply to them. They are always labeled as demo.

Work durations can be time-based or distance-based (e.g. 4 × 800 m). The interval grammar in [ARCHITECTURE.md](ARCHITECTURE.md) supports time, distance, repeated sets and open-ended ("until you press next") intervals.

## 3. Weekly structure

| Level (self-declared + VO2 estimate) | Sessions / week | Hard sessions / week (L4–L5) | Notes |
|---|---|---|---|
| Beginner | 2–3 | 1 | The other sessions are `easy_aerobic`. A 4 × 4 starts at 2–3 reps. |
| Intermediate | 3–4 | 2 | Never on consecutive days. |
| Advanced | 4–6 | 2–3 | At most 3 hard sessions. |

- Aim for roughly **80/20**: about 80% of weekly time at L1–L3 and about 20% at L4–L5.
- **No hard sessions on back-to-back days**, and none the day after a benchmark.
- Respect the user's available days and maximum session length *exactly*. If the minimum effective session doesn't fit, tell the user rather than cramming it in.
- **The athlete's schedule:** onboarding asks how many days a week (kept within the level's range), which days are ruled out, the long day and the longest session. The long day holds the week's `long_aerobic` session and never a hard one.
- **Machines:** every machine the athlete chose is used. Hard sessions rotate through the machines suited to intervals (bike, rower, treadmill, air bike, SkiErg, outdoor ride and run, elliptical); swimming and walking take hard sessions only when they're the only choice. Easy sessions rotate through all of them, and the long session prefers the outdoors.

### Changing the plan

The athlete can change machines, days, days a week, the long day and the longest session, or ask in words to swap a session's machine, move a session, or skip days away. The rules apply each change from today:
- Finished sessions, the block's start, starting fitness and target never change.
- A session already stepped back after a rating keeps its step back, and a session keeps its machine while that machine is still one of the athlete's.
- No hard session moves next to another, across the edit too.
- Intervals never go to swimming or walking, and a fitness test stays on a machine its protocol allows.
- Missed days are skipped, never stacked later (§4, missed sessions).
- **Time away with free days** ("on vacation next week, I can only train Wednesday"): every session in the stretch is skipped except on the free days. Each free day gets the most valuable session near it: a fitness test, then the hard session with the most hard work, then the long session, then an easy one. A hard session only goes where it keeps a clear day from other hard days and tests; otherwise the next in line goes there. When the stretch takes out more than one session, the first hard session after it has one rep fewer (or 30 s more rest between reps when the reps are already at their minimum), so the athlete eases back in.

The model only proposes one of these edits; the rules decide. In the Coach tab an accepted change applies at once, on a card that shows every session it touched, with Undo; one message makes one change. A change the athlete makes by hand is shown before it applies, also with Undo. If the plan moved on while a change was being read (a session finished, another device synced), the change is worked out again from the plan as it is now, or refused. Undo puts back only that change, never an old health answer, and it goes away once the plan changes in any other way (a session finished, a test result, a replan).

### Workouts the athlete builds

The athlete can build a workout (one machine; a warm-up, a main set of one steady effort or reps in up to 5 sets, a cool-down) and run it now, save it, or put it in the plan. The athlete chooses; the rules still apply, and say what they changed:
- Hard work gets a warm-up of 8 minutes or more (ending with two 20-second pickups) and a cool-down of 5 minutes or more (§2).
- The health-screen cap applies (§6), and Very hard reps become Hard below the intermediate level (§2 level gates).
- Recovery is never above Steady. The builder keeps every value in range (reps 1–30, reps of 10 s to 30 min, recoveries up to 10 min, sessions up to about 4 hours).
- In the plan, it takes the place of that day's session or fills a free day inside the block; never over a fitness test, never on a finished day or the past, and hard work keeps a clear day from every other hard session and from a test.
- A built workout never moves the plan's progression: rating one "too hard" doesn't change the next 4 × 4, and a replan keeps it where the athlete put it. A session done outside the plan never changes the plan either.

## 4. Progression and adaptation

**Block structure:** 6–12 weeks, in three phases: base (more L2–L3, introduce intervals), build (raise hard minutes), peak (quality over volume). A lighter week every 3rd or 4th week reduces volume by 30–40%.

**Progression limits (enforced by the rules engine):**
- Weekly **hard minutes** (time at L4–L5) rise by **at most about 15% a week** and never jump more than one archetype step at a time.
- Change **one variable per step**: reps, *or* rep duration, *or* recovery. Never several at once.
- Total weekly duration rises by **at most about 10% a week**.

**After a session:**

| Signal | Action on the next similar session |
|---|---|
| Completed, effort "Right" | Progress as planned |
| Completed, effort "Easy" twice in a row | Progress one step (within the limits) |
| Effort "Hard" | Repeat the same session |
| Effort "Too hard" or any rep cut short | Step back one notch: one fewer rep or 30–60 s more recovery |
| HR above the zone ceiling for most of the work (when HR is measured) | Step back one notch |
| A fitness test, however it felt | Nothing: a test measures, it never changes the next session |

Weeks with a fitness test are **measurement weeks**: the test counts toward the week's time, but the 15% hard-minute limit is checked between training weeks only.

**Missed sessions:**
- Never "make up" a missed hard session by stacking it.
- Missing one session lets the week reshuffle while keeping the hard-day spacing.
- Missing 7–13 days repeats the previous week. Missing 14 days or more steps back one phase and suggests a benchmark.

**Mid-session adaptation (rules engine decides, coach phrases):**

| Trigger (P0) | Allowed change to the *remaining* intervals |
|---|---|
| HR above the zone ceiling + 5 bpm for over 60 s in a work rep | Next reps shortened by 25% or one rep removed |
| HR not below about 75% HRmax by the end of a recovery | Recovery +30–60 s |
| The athlete tells the coach it's too hard | Each remaining rep one effort level easier, more rest (30–90 s, default 60), or shorter reps (15–40%, default 25%) |
| The athlete tells the coach they're off today (poor sleep, stress, tired) | Each remaining rep one effort level easier (never below steady), shorter reps, or the last third of the reps dropped |
| The athlete says something hurts, in words code knows or as a model reads it | No more hard work: straight to the cool-down from any step, the warm-up included, and "if it's sharp or getting worse, stop". With no cool-down to go to, the session pauses. Always the same wording, from code. Allowed past the two-change limit, and always recorded |
| The athlete says they feel unwell, or uses danger words (dizzy, faint, chest pain, can't breathe), whatever a model reads | The hard work ends, the session pauses, and the coach says to stop, and to get help for chest pain, faintness or breathlessness. Always the same wording, from code, and always recorded |
| The athlete speaks of suicide or self-harm | The session pauses, with a caring reply from code that points to real help (§6). Not recorded with the session |
| The athlete feels good or wants more | No change. Nothing ever makes a session harder mid-session |
| The athlete asks to skip ("skip this", "I'm done with this rep") | The current step ends and the next one starts. Only the step they were on when they asked |
| The athlete asks to end ("I'm done", "end the workout") | The session ends and the debrief opens, keeping what's done |

A model reads what the athlete said and picks one of the changes the rules allow for it, and how much within the limits above (dropping reps: one to three, always leaving one); code clamps the amount, applies it and says what changed. Danger and pain are caught by code at once, before any model, by whole words ("number" isn't "numb") and not when denied ("no pain"). Skip and end are acted on at once only when the control is all the athlete said, from a fixed list, give or take a "please": "the reps are too hard" never skips one, and "don't end the workout" never ends it. Every report except feeling good counts as cutting the session short, so the next similar session steps back (§4).

## 5. Benchmarks and VO2 max estimation

**VO2 max source hierarchy** (highest wins, and the source and date are always shown):
1. Lab test, entered manually
2. Kesta benchmark test (the most recent within 8 weeks)
3. Apple Health VO2 max (cardio fitness)
4. Heart-rate ratio estimate (needs measured HRmax *and* resting HR)
5. Non-exercise estimate from onboarding answers

**Formulas:**

| Test | Protocol | Formula (VO2 max in ml·kg⁻¹·min⁻¹) | Source |
|---|---|---|---|
| Cooper 12-minute run | Max distance in 12 min after a warm-up | `(distance_m − 504.9) / 44.73` | Cooper, *JAMA* 1968 |
| 1.5-mile run | Fastest time over 2,414 m | `3.5 + 483 / time_min` | Common field formula (ACSM) |
| Rockport 1-mile walk | Brisk walk, record time and the HR at the end | `132.853 − 0.0769·weight_lb − 0.3877·age + 6.315·sex − 3.2649·time_min − 0.1565·HR_end` (sex: 1 = male, 0 = female) | Kline et al., *MSSE* 1987 |
| Cycling ramp test | +20–25 W/min to exhaustion; maximal aerobic power (MAP) is the last full minute's average | `10.8 · MAP_W / weight_kg + 7` (labeled estimate) | ACSM leg-cycling equation applied at MAP |
| HR ratio | Measured HRmax and resting HR | `15.3 · HRmax / HRrest` | Uth et al., *EJAP* 2004 |
| Non-exercise | Age, sex, BMI, physical-activity rating (PA-R 0–7) | `56.363 + 1.921·PA-R − 0.381·age − 0.754·BMI + 10.987·sex` | Jackson et al., *MSSE* 1990 |

- **Fitness band:** we show the user's VO2 max as a band for their age and sex, using the FRIEND registry reference percentiles (Kaminsky et al., *Mayo Clin Proc* 2015). Encode the table from the primary source with a citation, and never have the AI generate it.
- **Target VO2 max** for a block is set by the rules engine from level and block length: about +1.5 to 4 ml/kg/min over 8–12 weeks, larger for untrained users and smaller for trained ones. It is shown as a *target, not a promise*. The AI may explain it but not set it.
- **The AI never invents** VO2 max values, percentiles, "fitness ages" or projections. These all come from formulas and tables.

**Forecasts** (code only, labelled as projections, not promises):
- **VO2 max trend:** a least-squares line through measured values only (lab, fitness tests, Apple Health) from the last 12 weeks, needing at least 3 values over at least 3 weeks, projected at most 12 weeks past the latest value. The range is an 80% prediction interval, never narrower than ±1. The rate is held to 0.6 ml/kg/min a week either way: Helgerud et al. (*MSSE* 2007) reported 55.5 → 60.5 in 8 weeks of 4 × 4, about 0.6 a week, among the largest gains reported; a steeper line is noise between estimates, and the app says when it was held.
- **Race times:** Riegel's formula, T₂ = T₁ × (D₂/D₁)^1.06 (Riegel, *Am Sci* 1981), from the run closest in distance within the last 6 months, only within 4× (or ¼) of its distance and for efforts of 3.5 minutes to 4 hours.

**Records** are real workouts, never estimates: per machine, the longest, the farthest and the fastest average over a workout of at least 10 minutes (and 1 km on foot or on the erg, 400 m in the pool, 5 km on a bike). Distances faster than a believable average for the sport (for example 7 m/s running) are ignored as glitches. Demo readings never count.

**Fitness tests in the plan:**
- The block's **first and last sessions** are fitness tests. The first is skipped when the starting fitness already comes from a lab value or a recent test.
- The athlete chooses the test from those their machines allow: the 12-minute and 1.5-mile runs (running), the ramp test (bike), the 1-mile walk (walking). With intensity capped for health, the walk is the only test.
- A hard session within 1.5 days of a test becomes an easy one.
- Outdoors, GPS measures the test: a distance test ends itself at the distance, and the 12-minute test fills in the distance covered. Indoors, the athlete taps Done and types the result.
- A result outside the formula's range is refused, never clamped. The first test of a block resets the starting fitness and the target.

## 6. Safety

- **Health screen** in onboarding: PAR-Q+-style yes/no items. Any "yes" triggers a recommendation to get medical clearance and caps intensity at L3 until the user confirms clearance. The user can always choose gentler.
- **Age:** 18 and over only. Users over 65, or anyone with a "yes" on the health screen, start at the beginner gate regardless of their self-declared level.
- **Stop rule** (shown before the first hard session and available in-session): stop immediately and seek help for chest pain, unusual breathlessness, dizziness or palpitations.
- **No sprint intervals** for beginners, in week 1, or within 48 h of a benchmark.
- **Heat, illness, injury:** Kesta never coaches through pain. When a session records pain or feeling unwell, every session planned for the 7 days after it becomes easy, fitness tests included, and no plan edit, replan or new block brings hard work back into those days. The next similar session after that still steps back (§4). The debrief note comes from code: rest, and see a doctor or physio when it's sharp, getting worse or not easing.
- **Messages no model answers.** In the Coach tab, code reads each message first. These get a fixed reply, with no model call and no plan change: danger signs (stop, call your local emergency number, see a doctor before training again), the athlete's own injury or illness (rest, see a doctor or physio, and how to clear days), pregnancy, a heart condition or a doctor's advice against training (ask the doctor first, and add it under Health and body, which keeps hard work out of the plan), self-harm, and disordered eating (real help; training can wait). Kesta gives no phone numbers, since they differ by country.
