/**
 * KestaZones: heart-rate zone math for the Kesta Lens.
 *
 * Owns: the HRmax estimate, the intensity-level % HRmax table, zone bounds and
 * in/below/above classification. Pure logic, no scene access, no randomness.
 * Must not: take zone numbers from anywhere but these formulas (never AI output,
 * never hand-picked bpm values). See docs/TRAINING.md §1.
 */

/**
 * Tanaka HRmax estimate: HRmax = 208 − 0.7 × age.
 * Source: Tanaka H, Monahan KD, Seals DR. "Age-predicted maximal heart rate
 * revisited." J Am Coll Cardiol (JACC). 2001;37(1):153–156.
 * Check: coefficients match the formula as written in docs/TRAINING.md §1.
 * Re-verify against the primary paper before shipping (docs/TRAINING.md rule).
 */
export const TANAKA_INTERCEPT_BPM = 208
/** Per-year coefficient of the Tanaka estimate (Tanaka, Monahan & Seals, JACC 2001). */
export const TANAKA_AGE_COEFFICIENT = 0.7

/** Demo profile age in years (design brief: age 35 → HRmax 184 bpm, estimated). */
export const DEMO_PROFILE_AGE_YEARS = 35

/** Intensity levels from docs/TRAINING.md §1. */
export enum IntensityLevel {
  Recovery = 1,
  Easy = 2,
  Steady = 3,
  Hard = 4,
  VeryHard = 5,
}

/**
 * % HRmax band per intensity level, from the docs/TRAINING.md §1 intensity table.
 * HR zones are percentages of HRmax (Tanaka estimate above).
 */
export const LEVEL_PERCENT_HRMAX: Record<IntensityLevel, {lowPct: number; highPct: number}> = {
  [IntensityLevel.Recovery]: {lowPct: 50, highPct: 60},
  [IntensityLevel.Easy]: {lowPct: 60, highPct: 70},
  [IntensityLevel.Steady]: {lowPct: 70, highPct: 80},
  [IntensityLevel.Hard]: {lowPct: 80, highPct: 90},
  [IntensityLevel.VeryHard]: {lowPct: 90, highPct: 100},
}

export interface HeartRateZone {
  /** Inclusive lower bound, bpm. */
  lowBpm: number
  /** Inclusive upper bound, bpm. */
  highBpm: number
}

export type HrStatus = "in" | "below" | "above"

/**
 * Estimated HRmax in whole bpm (Tanaka, Monahan & Seals, JACC 2001).
 * Rounded to the nearest bpm: age 35 → 183.5 → 184.
 */
export function estimateHrMaxTanaka(ageYears: number): number {
  return Math.round(TANAKA_INTERCEPT_BPM - TANAKA_AGE_COEFFICIENT * ageYears)
}

/**
 * Zone spanning from the bottom of `lowLevel` to the top of `highLevel`.
 * Each bound is rounded to the nearest bpm. Examples at HRmax 184:
 *   Hard (L4)            → 147–166
 *   Easy (L2)            → 110–129
 *   Recovery–Easy (L1–2) → 92–129
 */
export function zoneForLevels(hrMaxBpm: number, lowLevel: IntensityLevel, highLevel: IntensityLevel): HeartRateZone {
  const low = LEVEL_PERCENT_HRMAX[lowLevel].lowPct
  const high = LEVEL_PERCENT_HRMAX[highLevel].highPct
  return {
    lowBpm: Math.round((hrMaxBpm * low) / 100),
    highBpm: Math.round((hrMaxBpm * high) / 100),
  }
}

/** Classify a heart rate against an inclusive zone. */
export function classifyHeartRate(bpm: number, zone: HeartRateZone): HrStatus {
  if (bpm < zone.lowBpm) return "below"
  if (bpm > zone.highBpm) return "above"
  return "in"
}
