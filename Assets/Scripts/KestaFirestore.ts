/**
 * KestaFirestore: Firestore REST value encoding, the finished-workout result, and link codes.
 *
 * Owns: plain JS ↔ Firestore REST `Value` conversion, the result payload sent to
 * lenses/{lensUid}/results (docs/ARCHITECTURE.md §6, firebase/firestore.rules), and the
 * one-time link code alphabet. Pure logic, no network (KestaCloud sends).
 * Must not: drop a value's source. Simulated values stay marked "demo".
 */

import {MachineId} from "./KestaPlan"

/** Letters and digits without look-alikes (no I, O, 0, 1); matches the Firestore rules. */
export const LINK_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
export const LINK_CODE_LENGTH = 6
/** Matches firebase/firestore.rules (results and workouts). */
export const SCHEMA_VERSION = 1

export type ValueSource = "demo" | "watch" | "camera"
export type WorkoutSourceTag = "kesta" | "demo"

/** A one-time link code. `random` is injectable so tests can make it deterministic. */
export function newLinkCode(random: () => number = Math.random): string {
  let code = ""
  for (let i = 0; i < LINK_CODE_LENGTH; i++) {
    code += LINK_CODE_ALPHABET[Math.floor(random() * LINK_CODE_ALPHABET.length) % LINK_CODE_ALPHABET.length]
  }
  return code
}

/** A Firestore auto-ID-style document ID (20 characters). */
export function newDocId(random: () => number = Math.random): string {
  const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
  let id = ""
  for (let i = 0; i < 20; i++) id += chars[Math.floor(random() * chars.length) % chars.length]
  return id
}

// ── Finished-workout result (Lens → app) ────────────────────────────────────
export interface ResultSession {
  machine: MachineId
  /** Workout title, e.g. "Fartlek". */
  workout: string
  /** "kesta" when the workout came from the app, "demo" for a built-in demo workout. */
  workoutSource: WorkoutSourceTag
  activeSeconds: number
  intervalsCompleted: number
  intervalsPlanned: number
  completed: boolean
  heartRateSource: ValueSource
}

/** A treadmill screen reading. speedKmh is the average speed shown on the console's summary. */
export interface TreadmillReading {
  source: ValueSource
  speedKmh: number
  paceSecPerKm: number
  distanceM: number
  timeSec: number
}

export interface ResultPayload {
  session: ResultSession
  treadmill?: TreadmillReading
}

/** Fields for lenses/{lensUid}/results/{id}. `createdAt` is set by the server. */
export function resultFields(payload: ResultPayload): Record<string, FsValue> {
  const s = payload.session
  const fields: Record<string, FsValue> = {
    schemaVersion: int(SCHEMA_VERSION),
    session: map({
      machine: str(s.machine),
      workout: str(s.workout),
      workoutSource: str(s.workoutSource),
      activeSeconds: int(s.activeSeconds),
      intervalsCompleted: int(s.intervalsCompleted),
      intervalsPlanned: int(s.intervalsPlanned),
      completed: bool(s.completed),
      heartRateSource: str(s.heartRateSource),
    }),
  }
  const t = payload.treadmill
  if (t) {
    fields.treadmill = map({
      source: str(t.source),
      speedKmh: dbl(t.speedKmh),
      paceSecPerKm: int(t.paceSecPerKm),
      distanceM: int(t.distanceM),
      timeSec: int(t.timeSec),
    })
  }
  return fields
}

// ── Firestore REST values ───────────────────────────────────────────────────
export type FsValue =
  | {stringValue: string}
  | {integerValue: string}
  | {doubleValue: number}
  | {booleanValue: boolean}
  | {nullValue: null}
  | {timestampValue: string}
  | {arrayValue: {values?: FsValue[]}}
  | {mapValue: {fields?: Record<string, FsValue>}}

export const str = (v: string): FsValue => ({stringValue: v})
export const int = (v: number): FsValue => ({integerValue: "" + Math.round(v)})
export const dbl = (v: number): FsValue => ({doubleValue: v})
export const bool = (v: boolean): FsValue => ({booleanValue: v})
export const map = (fields: Record<string, FsValue>): FsValue => ({mapValue: {fields}})

/** Firestore REST value → plain JS (integers as numbers, timestamps as ISO strings). */
export function decodeValue(v: any): any {
  if (v === null || v === undefined) return null
  if ("stringValue" in v) return v.stringValue
  if ("integerValue" in v) return parseInt(v.integerValue, 10)
  if ("doubleValue" in v) return Number(v.doubleValue)
  if ("booleanValue" in v) return v.booleanValue
  if ("nullValue" in v) return null
  if ("timestampValue" in v) return v.timestampValue
  if ("arrayValue" in v) return (v.arrayValue.values ?? []).map(decodeValue)
  if ("mapValue" in v) return decodeFields(v.mapValue.fields ?? {})
  return null
}

/** A document's `fields` → plain JS object. */
export function decodeFields(fields: any): Record<string, any> {
  const out: Record<string, any> = {}
  if (!fields) return out
  for (const k of Object.keys(fields)) out[k] = decodeValue(fields[k])
  return out
}
