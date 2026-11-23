/**
 * KestaTreadmillConsole: the simulated treadmill console (speed, pace, distance, time).
 *
 * Owns: the DEMO belt speed per interval kind and the console readout derived from
 * session progress. Deterministic, pure logic, no scene access.
 * Must not: be presented as a measurement. The console screen and every captured
 * value are labeled DEMO, and a capture is stored with source "demo".
 * On real glasses the reading would come from the camera; that is not built here.
 */

import {IntervalKind, PlanInterval} from "./KestaPlan"

/** DEMO belt speed per interval kind, km/h (a plausible easy-to-surge fartlek on a treadmill). */
export const DEMO_BELT_SPEED_KMH: Record<IntervalKind, number> = {
  warmup: 7.0,
  work: 12.0,
  rest: 8.5,
  cooldown: 6.0,
}

export interface TreadmillReadout {
  /** Current belt speed, km/h (0 once the belt stops). */
  speedKmh: number
  /** Average speed so far, km/h, one decimal. */
  avgSpeedKmh: number
  /** Average pace so far, whole seconds per km (0 before any distance). */
  paceSecPerKm: number
  /** Distance so far, whole meters. */
  distanceM: number
  /** Elapsed belt time, whole seconds. */
  timeSec: number
}

/**
 * Console readout after `elapsedInIntervalSec` of interval `intervalIndex`.
 * Before the first interval (index < 0) the belt is stopped.
 */
export function treadmillReadout(
  plan: ReadonlyArray<PlanInterval>,
  intervalIndex: number,
  elapsedInIntervalSec: number,
  running: boolean
): TreadmillReadout {
  if (intervalIndex < 0 || plan.length === 0) return {speedKmh: 0, avgSpeedKmh: 0, paceSecPerKm: 0, distanceM: 0, timeSec: 0}
  const last = Math.min(intervalIndex, plan.length - 1)
  let meters = 0
  let seconds = 0
  for (let i = 0; i < last; i++) {
    meters += (DEMO_BELT_SPEED_KMH[plan[i].kind] / 3.6) * plan[i].durationSec
    seconds += plan[i].durationSec
  }
  const current = plan[last]
  const inInterval = Math.max(0, Math.min(current.durationSec, elapsedInIntervalSec))
  meters += (DEMO_BELT_SPEED_KMH[current.kind] / 3.6) * inInterval
  seconds += inInterval
  const pace = meters > 0 ? Math.round(seconds / (meters / 1000)) : 0
  return {
    speedKmh: running ? DEMO_BELT_SPEED_KMH[current.kind] : 0,
    avgSpeedKmh: seconds > 0 ? Math.round((meters / seconds) * 3.6 * 10) / 10 : 0,
    paceSecPerKm: pace,
    distanceM: Math.round(meters),
    timeSec: Math.floor(seconds),
  }
}

/** "12.0 km/h" */
export function formatSpeed(kmh: number): string {
  return kmh.toFixed(1) + " km/h"
}

/** "5:42 /km", or "--:-- /km" before any distance. */
export function formatPace(secPerKm: number): string {
  if (secPerKm <= 0) return "--:-- /km"
  const m = Math.floor(secPerKm / 60)
  const s = secPerKm % 60
  return m + ":" + (s < 10 ? "0" + s : "" + s) + " /km"
}

/** "0.78 km" */
export function formatDistance(meters: number): string {
  return (meters / 1000).toFixed(2) + " km"
}
