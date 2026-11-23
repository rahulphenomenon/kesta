/**
 * KestaDemoHeartRate: samples the scripted, clearly labeled DEMO heart-rate signal.
 *
 * Owns: interpolation of a workout's DEMO keyframes (defined per workout in KestaPlan)
 * plus a small deterministic wobble.
 * Must not: be presented as a measurement. Every surface that shows it says DEMO.
 * The real version reads live heart rate from a watch; that is out of scope here.
 */

import {HeartRateKeyframe} from "./KestaPlan"
import {HeartRateZone} from "./KestaZones"

/** Label shown next to every simulated value. */
export const DEMO_SIGNAL_LABEL = "DEMO"

type Keyframe = HeartRateKeyframe

/** No wobble within this many bpm of a zone edge, so crossings stay clean. */
const WOBBLE_EDGE_MARGIN_BPM = 3

function interpolate(curve: ReadonlyArray<Keyframe>, t: number): number {
  if (curve.length === 0) return 0
  if (t <= curve[0][0]) return curve[0][1]
  for (let i = 1; i < curve.length; i++) {
    const [t1, b1] = curve[i]
    if (t <= t1) {
      const [t0, b0] = curve[i - 1]
      const f = (t - t0) / Math.max(1e-6, t1 - t0)
      return b0 + (b1 - b0) * f
    }
  }
  return curve[curve.length - 1][1]
}

/**
 * DEMO heart rate in whole bpm for an interval at a whole second.
 * Deterministic: the same inputs always give the same value.
 */
export function sampleDemoHeartRate(
  curves: ReadonlyArray<ReadonlyArray<Keyframe>>,
  intervalIndex: number,
  secondInInterval: number,
  zone: HeartRateZone
): number {
  const curve = curves[Math.max(0, Math.min(curves.length - 1, intervalIndex))]
  const base = interpolate(curve, secondInInterval)
  const nearEdge =
    Math.abs(base - zone.lowBpm) < WOBBLE_EDGE_MARGIN_BPM || Math.abs(base - zone.highBpm) < WOBBLE_EDGE_MARGIN_BPM
  // Small deterministic wobble so a flat stretch still reads as a live number.
  const wobble = nearEdge ? 0 : Math.sin(secondInInterval * 1.9 + intervalIndex) * 1.2
  return Math.round(base + wobble)
}
