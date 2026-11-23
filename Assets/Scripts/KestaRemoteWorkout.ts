/**
 * KestaRemoteWorkout: turns a workout sent by the Kesta app into one a station can run.
 *
 * Owns: validation of lenses/{lensUid}/workouts/{machine} (docs/ARCHITECTURE.md §6) and
 * the DEMO heart-rate script for it. Zones come from the sent HRmax and each interval's
 * levels through the same %HRmax table (KestaZones), never from the document.
 * Must not: trust the document. Anything outside the bounds below is refused, and the
 * station keeps its demo workout.
 */

import {DEMO_WORKOUTS, DemoWorkout, HeartRateKeyframe, IntervalKind, MachineId, PlanInterval} from "./KestaPlan"
import {HeartRateZone, IntensityLevel, zoneForLevels} from "./KestaZones"

/** Bounds a sent workout must meet (match the Firestore rules and the design brief). */
export const REMOTE_LIMITS = {
  maxIntervals: 40,
  minIntervalSec: 10,
  maxIntervalSec: 3600,
  minHrMax: 100,
  maxHrMax: 230,
  maxTitle: 40,
}

const KINDS: IntervalKind[] = ["warmup", "work", "rest", "cooldown"]

export type RemoteResult = {ok: true; workout: DemoWorkout} | {ok: false; reason: string}

/** Validate a decoded workout document for `machine`. */
export function parseRemoteWorkout(machine: MachineId, doc: Record<string, any> | null): RemoteResult {
  if (!doc) return {ok: false, reason: "missing"}
  if (doc.schemaVersion !== 1) return {ok: false, reason: "schemaVersion"}
  if (doc.machine !== machine) return {ok: false, reason: "machine"}
  const title = typeof doc.title === "string" ? doc.title.trim() : ""
  if (!title || title.length > REMOTE_LIMITS.maxTitle) return {ok: false, reason: "title"}
  const hrMax = doc.hrMaxBpm
  if (!Number.isInteger(hrMax) || hrMax < REMOTE_LIMITS.minHrMax || hrMax > REMOTE_LIMITS.maxHrMax) return {ok: false, reason: "hrMaxBpm"}
  if (doc.hrMaxSource !== "measured" && doc.hrMaxSource !== "estimated") return {ok: false, reason: "hrMaxSource"}
  const raw = doc.intervals
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > REMOTE_LIMITS.maxIntervals) return {ok: false, reason: "intervals"}
  const intervals: PlanInterval[] = []
  for (const r of raw) {
    if (!r || typeof r !== "object") return {ok: false, reason: "interval"}
    const name = typeof r.name === "string" ? r.name.trim() : ""
    if (!name || name.length > REMOTE_LIMITS.maxTitle) return {ok: false, reason: "interval.name"}
    if (KINDS.indexOf(r.kind) < 0) return {ok: false, reason: "interval.kind"}
    if (!Number.isInteger(r.durationSec) || r.durationSec < REMOTE_LIMITS.minIntervalSec || r.durationSec > REMOTE_LIMITS.maxIntervalSec) {
      return {ok: false, reason: "interval.durationSec"}
    }
    if (!isLevel(r.lowLevel) || !isLevel(r.highLevel) || r.lowLevel > r.highLevel) return {ok: false, reason: "interval.levels"}
    intervals.push({name, kind: r.kind, durationSec: r.durationSec, lowLevel: r.lowLevel, highLevel: r.highLevel})
  }
  const zones = intervals.map((i) => zoneForLevels(hrMax, i.lowLevel, i.highLevel))
  return {
    ok: true,
    workout: {
      source: "kesta",
      hrMaxBpm: hrMax,
      hrMaxSource: doc.hrMaxSource,
      machine,
      machineName: DEMO_WORKOUTS[machine].machineName,
      title,
      archetype: typeof doc.archetype === "string" ? doc.archetype : "",
      intervals,
      heartRate: scriptDemoHeartRate(intervals, zones),
    },
  }
}

function isLevel(v: any): v is IntensityLevel {
  return Number.isInteger(v) && v >= 1 && v <= 5
}

/** How far outside the zone the scripted drift goes, bpm. */
const DRIFT_BPM = 6

/**
 * DEMO heart-rate keyframes for any workout: each interval eases from the previous value
 * toward its zone's middle (lag), the first work block sags below its zone and the last
 * overshoots above it (when long enough for the cue grace periods), then both settle back.
 * Always labeled DEMO wherever shown.
 */
export function scriptDemoHeartRate(
  intervals: ReadonlyArray<PlanInterval>,
  zones: ReadonlyArray<HeartRateZone>
): HeartRateKeyframe[][] {
  const workIdx = intervals.map((i, k) => (i.kind === "work" ? k : -1)).filter((k) => k >= 0)
  const firstWork = workIdx.length ? workIdx[0] : -1
  const lastWork = workIdx.length > 1 ? workIdx[workIdx.length - 1] : -1
  let hr = Math.max(80, (zones[0]?.lowBpm ?? 100) - 2)
  const curves: HeartRateKeyframe[][] = []
  for (let k = 0; k < intervals.length; k++) {
    const d = intervals[k].durationSec
    const z = zones[k]
    const mid = Math.round((z.lowBpm + z.highBpm) / 2)
    const ramp = Math.min(40, Math.max(6, Math.round(d * 0.3)))
    const curve: HeartRateKeyframe[] = [[0, hr], [ramp, mid]]
    // Drift needs ~20 s after the 15 s work grace period to show its chime.
    const canDrift = d >= 45
    if (k === firstWork && canDrift) {
      const low = z.lowBpm - DRIFT_BPM
      curve.push([Math.round(d * 0.45), mid - 2], [Math.round(d * 0.55), low], [Math.round(d * 0.75), low], [Math.round(d * 0.85), mid])
    } else if (k === lastWork && canDrift) {
      const high = z.highBpm + DRIFT_BPM
      curve.push([Math.round(d * 0.45), mid + 2], [Math.round(d * 0.55), high], [Math.round(d * 0.75), high], [Math.round(d * 0.85), mid])
    }
    curve.push([d, mid + 1])
    curves.push(dedupe(curve))
    hr = mid + 1
  }
  return curves
}

/** Keep keyframe times strictly increasing (short intervals can round onto each other). */
function dedupe(curve: HeartRateKeyframe[]): HeartRateKeyframe[] {
  const out: HeartRateKeyframe[] = []
  for (const kf of curve) {
    if (out.length && kf[0] <= out[out.length - 1][0]) continue
    out.push(kf)
  }
  return out
}
