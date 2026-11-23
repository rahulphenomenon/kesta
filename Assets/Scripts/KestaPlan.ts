/**
 * KestaPlan: the demo workouts (one per machine) and their timing constants.
 *
 * Owns: each machine's interval list and DEMO heart-rate script, the heart-rate cue
 * grace periods, and clock/label formatting.
 * Must not: hold runtime state. KestaSession owns state.
 * Demo workouts are 5:00 fixtures (docs/TRAINING.md §2, "Demo sessions"), not plans.
 */

import {IntensityLevel} from "./KestaZones"

export type IntervalKind = "warmup" | "work" | "rest" | "cooldown"

export interface PlanInterval {
  /** Display name, e.g. "Warm-up", "Work 1", "Rest 2", "Surge 3", "Zone 2". */
  name: string
  kind: IntervalKind
  durationSec: number
  /** Zone spans from the bottom of lowLevel to the top of highLevel (% HRmax). */
  lowLevel: IntensityLevel
  highLevel: IntensityLevel
}

/** [secondsIntoInterval, bpm] keyframe of a DEMO heart-rate script. */
export type HeartRateKeyframe = [number, number]

export type MachineId = "bike" | "crossTrainer" | "treadmill"

/** Where a station's workout came from: the built-in demo, or the Kesta app (linked). */
export type WorkoutSource = "demo" | "kesta"

export interface DemoWorkout {
  /** "demo" for the built-in workouts below; "kesta" when sent by the Kesta app. Default "demo". */
  source?: WorkoutSource
  /** HRmax sent by the app (measured or estimated there). Demo workouts use the demo profile. */
  hrMaxBpm?: number
  hrMaxSource?: "measured" | "estimated"
  machine: MachineId
  /** Machine name as the user reads it, e.g. "treadmill" in "Workout in progress on the treadmill". */
  machineName: string
  /** Overview title, e.g. "Fartlek". */
  title: string
  /** Archetype ID from docs/TRAINING.md §2. */
  archetype: string
  intervals: ReadonlyArray<PlanInterval>
  /** DEMO heart-rate keyframes, one curve per interval (same order). Always labeled DEMO. */
  heartRate: ReadonlyArray<ReadonlyArray<HeartRateKeyframe>>
}

const L = IntensityLevel

/**
 * Bike: intervals. 0:30 / 1:00 / 1:00 / 1:00 / 1:00 / 0:30 = 5:00.
 * Work = Hard (L4) 147–166, Rest = Easy (L2) 110–129, Warm-up/Cool-down = L1–L2 92–129 (HRmax 184).
 * DEMO HR sags below 147 mid Work 1 (Push) and overshoots 166 mid Work 2 (Ease off).
 */
export const BIKE_WORKOUT: DemoWorkout = {
  machine: "bike",
  machineName: "bike",
  title: "Interval session",
  archetype: "long_intervals",
  intervals: [
    {name: "Warm-up", kind: "warmup", durationSec: 30, lowLevel: L.Recovery, highLevel: L.Easy},
    {name: "Work 1", kind: "work", durationSec: 60, lowLevel: L.Hard, highLevel: L.Hard},
    {name: "Rest 1", kind: "rest", durationSec: 60, lowLevel: L.Easy, highLevel: L.Easy},
    {name: "Work 2", kind: "work", durationSec: 60, lowLevel: L.Hard, highLevel: L.Hard},
    {name: "Rest 2", kind: "rest", durationSec: 60, lowLevel: L.Easy, highLevel: L.Easy},
    {name: "Cool-down", kind: "cooldown", durationSec: 30, lowLevel: L.Recovery, highLevel: L.Easy},
  ],
  heartRate: [
    [[0, 96], [15, 108], [30, 120]],
    [[0, 121], [9, 149], [14, 153], [18, 148], [21, 144], [26, 140], [31, 141], [35, 145], [38, 150], [46, 155], [60, 158]],
    [[0, 156], [6, 140], [12, 128], [30, 118], [60, 113]],
    [[0, 116], [9, 149], [16, 158], [21, 164], [25, 169], [30, 173], [35, 171], [39, 166], [45, 161], [60, 160]],
    [[0, 159], [6, 142], [12, 128], [30, 117], [60, 112]],
    [[0, 111], [15, 106], [30, 100]],
  ],
}

/**
 * Cross trainer: Zone 2 (easy_aerobic, L2 Easy). 1:00 / 3:30 / 0:30 = 5:00.
 * Zone 2 = 110–129, Warm-up/Cool-down = L1–L2 92–129 (HRmax 184).
 * DEMO HR drifts above 129 from ~1:54 to ~2:37 into the Zone 2 block (cardiac drift),
 * so "Ease off" and its chime show, then it settles back in range.
 */
export const CROSS_TRAINER_WORKOUT: DemoWorkout = {
  machine: "crossTrainer",
  machineName: "cross trainer",
  title: "Zone 2",
  archetype: "easy_aerobic",
  intervals: [
    {name: "Warm-up", kind: "warmup", durationSec: 60, lowLevel: L.Recovery, highLevel: L.Easy},
    {name: "Zone 2", kind: "work", durationSec: 210, lowLevel: L.Easy, highLevel: L.Easy},
    {name: "Cool-down", kind: "cooldown", durationSec: 30, lowLevel: L.Recovery, highLevel: L.Easy},
  ],
  heartRate: [
    [[0, 95], [30, 106], [60, 115]],
    [[0, 116], [20, 119], [60, 122], [90, 125], [108, 127], [114, 130], [125, 133], [140, 134], [150, 131], [157, 128], [175, 124], [210, 122]],
    [[0, 121], [15, 113], [30, 106]],
  ],
}

/**
 * Treadmill: fartlek (docs/TRAINING.md §2). 1:00 / 0:30 / 0:45 / 1:00 / 0:45 / 0:30 / 0:30 = 5:00.
 * Surges = Steady to Hard (L3–L4) 129–166, Easy = L2 110–129, Warm-up/Cool-down = L1–L2 92–129.
 * DEMO HR lags into Surge 1 (Push) and runs above 166 late in Surge 3 (Ease off).
 */
export const TREADMILL_WORKOUT: DemoWorkout = {
  machine: "treadmill",
  machineName: "treadmill",
  title: "Fartlek",
  archetype: "fartlek",
  intervals: [
    {name: "Warm-up", kind: "warmup", durationSec: 60, lowLevel: L.Recovery, highLevel: L.Easy},
    {name: "Surge 1", kind: "work", durationSec: 30, lowLevel: L.Steady, highLevel: L.Hard},
    {name: "Easy 1", kind: "rest", durationSec: 45, lowLevel: L.Easy, highLevel: L.Easy},
    {name: "Surge 2", kind: "work", durationSec: 60, lowLevel: L.Steady, highLevel: L.Hard},
    {name: "Easy 2", kind: "rest", durationSec: 45, lowLevel: L.Easy, highLevel: L.Easy},
    {name: "Surge 3", kind: "work", durationSec: 30, lowLevel: L.Steady, highLevel: L.Hard},
    {name: "Cool-down", kind: "cooldown", durationSec: 30, lowLevel: L.Recovery, highLevel: L.Easy},
  ],
  heartRate: [
    [[0, 98], [30, 108], [60, 116]],
    [[0, 112], [10, 117], [20, 123], [24, 126], [27, 132], [30, 136]],
    [[0, 135], [8, 127], [20, 121], [45, 117]],
    [[0, 117], [12, 133], [20, 139], [40, 146], [60, 150]],
    [[0, 150], [10, 133], [14, 126], [30, 120], [45, 116]],
    [[0, 118], [8, 136], [14, 151], [18, 160], [21, 169], [24, 172], [27, 171], [30, 169]],
    [[0, 165], [10, 140], [20, 126], [30, 118]],
  ],
}

export const DEMO_WORKOUTS: Record<MachineId, DemoWorkout> = {
  bike: BIKE_WORKOUT,
  crossTrainer: CROSS_TRAINER_WORKOUT,
  treadmill: TREADMILL_WORKOUT,
}

/** The bike workout's intervals (kept for existing callers and tests). */
export const DEMO_SESSION: ReadonlyArray<PlanInterval> = BIKE_WORKOUT.intervals

export interface CueGracePeriods {
  /** No heart-rate chime during the first N seconds of a work interval. */
  workStartGraceSec: number
  /** After the grace period, chime once the heart rate has been out of zone this long. */
  outOfRangeDelaySec: number
}

/** Demo session defaults (1-minute intervals). User settings live in the Kesta app. */
export const DEMO_CUE_GRACE: CueGracePeriods = {workStartGraceSec: 15, outOfRangeDelaySec: 5}

/** Real-session defaults (longer intervals). User settings live in the Kesta app. */
export const REAL_CUE_GRACE: CueGracePeriods = {workStartGraceSec: 45, outOfRangeDelaySec: 15}

/** The 3, 2, 1 countdown after Start workout. */
export const START_COUNTDOWN_SEC = 3

/** Seconds left in an interval when the countdown pulses and the "Next:" line appears. */
export const INTERVAL_WARNING_SEC = 5

/** Soft beeps play when this many seconds or fewer remain (3, 2, 1). */
export const INTERVAL_BEEP_FROM_SEC = 3

/** The plan view closes on its own after this many seconds. */
export const PLAN_VIEW_AUTO_CLOSE_SEC = 8

export function totalDurationSec(plan: ReadonlyArray<PlanInterval>): number {
  let total = 0
  for (const i of plan) total += i.durationSec
  return total
}

/** m:ss, e.g. 65 → "1:05", 5 → "0:05". */
export function formatClock(totalSeconds: number): string {
  const s = Math.max(0, Math.round(totalSeconds))
  const m = Math.floor(s / 60)
  const r = s % 60
  return m + ":" + (r < 10 ? "0" + r : "" + r)
}

/** "Work 1" → "Work", "Surge 3" → "Surge", "Zone 2" stays "Zone 2" (only one of its kind). */
function baseName(name: string): string {
  return name.replace(/\s+\d+$/, "")
}

/** Panel title for an interval, e.g. "Work 1 of 2", "Surge 3 of 3", "Rest", "Easy", "Zone 2". */
export function intervalTitle(plan: ReadonlyArray<PlanInterval>, index: number): string {
  const interval = plan[index]
  if (!interval) return ""
  if (interval.kind === "work") {
    let workCount = 0
    let workNumber = 0
    for (let i = 0; i < plan.length; i++) {
      if (plan[i].kind === "work") {
        workCount++
        if (i === index) workNumber = workCount
      }
    }
    if (workCount === 1) return interval.name
    return baseName(interval.name) + " " + workNumber + " of " + workCount
  }
  if (interval.kind === "rest") return baseName(interval.name)
  return interval.name
}

/** Short name used in "Next: …", e.g. "Rest", "Easy", "Work 2", "Cool-down". */
export function intervalShortName(plan: ReadonlyArray<PlanInterval>, index: number): string {
  const interval = plan[index]
  if (!interval) return ""
  return interval.kind === "rest" ? baseName(interval.name) : interval.name
}

/** The "Next: Rest 1:00" line, or "Next: Finish" after the last interval. */
export function nextLineText(plan: ReadonlyArray<PlanInterval>, index: number): string {
  const next = plan[index + 1]
  if (!next) return "Next: Finish"
  return "Next: " + intervalShortName(plan, index + 1) + " " + formatClock(next.durationSec)
}
