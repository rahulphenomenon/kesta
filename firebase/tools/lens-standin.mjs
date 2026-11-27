#!/usr/bin/env node
// Plays the SPECS Lens's side of the link against a Firebase project, for testing the iPhone
// app without glasses (docs/ARCHITECTURE.md §6). It does what the Lens does, over the same REST
// APIs: anonymous sign-in, a link code, reading workouts, saving a finished workout.
//
//   node firebase/tools/lens-standin.mjs link              show a code, wait for the app to claim it
//   node firebase/tools/lens-standin.mjs status            is the link there?
//   node firebase/tools/lens-standin.mjs workouts          the workout each machine has
//   node firebase/tools/lens-standin.mjs result <machine> [--demo] [--partial]
//                                                          save a finished workout (bike, crossTrainer, treadmill)
//   node firebase/tools/lens-standin.mjs reset             forget this stand-in Lens
//
// The project ID and API key come from the iOS app's GoogleService-Info.plist (git-ignored).
// The stand-in's sign-in is kept in $KESTA_LENS_STATE (default: the system temp folder).
// Every value it sends is labelled demo, like the Lens's own simulated values.

import {execFileSync} from "node:child_process"
import {randomInt} from "node:crypto"
import {existsSync, readFileSync, rmSync, writeFileSync} from "node:fs"
import {tmpdir} from "node:os"
import {dirname, join} from "node:path"
import {fileURLToPath} from "node:url"

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..")
const plist = join(root, "ios/Kesta/Kesta/Resources/GoogleService-Info.plist")
const statePath = process.env.KESTA_LENS_STATE ?? join(tmpdir(), "kesta-lens-standin.json")
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const MACHINES = ["bike", "crossTrainer", "treadmill"]

function plistValue(key) {
  return execFileSync("plutil", ["-extract", key, "raw", "-o", "-", plist], {encoding: "utf8"}).trim()
}

const projectId = plistValue("PROJECT_ID")
const apiKey = plistValue("API_KEY")
const documents = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`

async function call(url, options = {}) {
  const response = await fetch(url, options)
  const text = await response.text()
  const body = text ? JSON.parse(text) : {}
  if (!response.ok) {
    const error = new Error(`${response.status} ${body.error?.status ?? ""}: ${body.error?.message ?? text}`)
    error.status = response.status
    throw error
  }
  return body
}

// ── Auth ────────────────────────────────────────────────────────────────────────────────────

function loadState() {
  return existsSync(statePath) ? JSON.parse(readFileSync(statePath, "utf8")) : null
}

function saveState(state) {
  writeFileSync(statePath, JSON.stringify(state, null, 2), {mode: 0o600})
}

async function session() {
  let state = loadState()
  if (!state) {
    const body = await call(`https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${apiKey}`, {
      method: "POST",
      headers: {"Content-Type": "application/json"},
      body: JSON.stringify({returnSecureToken: true}),
    })
    state = {uid: body.localId, refreshToken: body.refreshToken, idToken: body.idToken, expiresAt: Date.now() + Number(body.expiresIn) * 1000}
    saveState(state)
    console.log(`Signed in anonymously as a new Lens (${state.uid.slice(0, 6)}…).`)
  }
  if (Date.now() > state.expiresAt - 60_000) {
    const body = await call(`https://securetoken.googleapis.com/v1/token?key=${apiKey}`, {
      method: "POST",
      headers: {"Content-Type": "application/x-www-form-urlencoded"},
      body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(state.refreshToken)}`,
    })
    state = {...state, idToken: body.id_token, refreshToken: body.refresh_token, expiresAt: Date.now() + Number(body.expires_in) * 1000}
    saveState(state)
  }
  return state
}

const auth = (state) => ({Authorization: `Bearer ${state.idToken}`, "Content-Type": "application/json"})

// ── Firestore values ───────────────────────────────────────────────────────────────────────

function encode(value) {
  if (typeof value === "string") return {stringValue: value}
  if (typeof value === "boolean") return {booleanValue: value}
  if (Number.isInteger(value)) return {integerValue: String(value)}
  if (typeof value === "number") return {doubleValue: value}
  if (Array.isArray(value)) return {arrayValue: {values: value.map(encode)}}
  return {mapValue: {fields: fields(value)}}
}

const fields = (object) => Object.fromEntries(Object.entries(object).map(([k, v]) => [k, encode(v)]))

function decode(value) {
  if ("stringValue" in value) return value.stringValue
  if ("booleanValue" in value) return value.booleanValue
  if ("integerValue" in value) return Number(value.integerValue)
  if ("doubleValue" in value) return value.doubleValue
  if ("timestampValue" in value) return value.timestampValue
  if ("nullValue" in value) return null
  if ("arrayValue" in value) return (value.arrayValue.values ?? []).map(decode)
  if ("mapValue" in value) return decodeFields(value.mapValue.fields ?? {})
  return value
}

const decodeFields = (f) => Object.fromEntries(Object.entries(f).map(([k, v]) => [k, decode(v)]))

async function getDocument(state, path) {
  try {
    const body = await call(`${documents}/${path}`, {headers: auth(state)})
    return decodeFields(body.fields ?? {})
  } catch (error) {
    if (error.status === 404) return null
    throw error
  }
}

/** Creates a document with `createdAt` set to the server's time, as the Lens does. */
async function create(state, path, data) {
  await call(`${documents}:commit`, {
    method: "POST",
    headers: auth(state),
    body: JSON.stringify({
      writes: [{
        update: {name: `projects/${projectId}/databases/(default)/documents/${path}`, fields: fields(data)},
        updateTransforms: [{fieldPath: "createdAt", setToServerValue: "REQUEST_TIME"}],
        currentDocument: {exists: false},
      }],
    }),
  })
}

// ── Commands ───────────────────────────────────────────────────────────────────────────────

async function link() {
  const state = await session()
  const code = Array.from({length: 6}, () => ALPHABET[randomInt(ALPHABET.length)]).join("")
  await create(state, `lensLinks/${code}`, {lensUid: state.uid})
  console.log(`\nEnter ${code} in Kesta (Settings → Link glasses). Waiting up to 10 minutes…`)
  const deadline = Date.now() + 10 * 60_000
  while (Date.now() < deadline) {
    await new Promise((resolve) => setTimeout(resolve, 3000))
    const request = await getDocument(await session(), `lensLinks/${code}`)
    if (request?.linkedUid) {
      const link = await getDocument(await session(), `lenses/${state.uid}`)
      console.log(link ? `Linked at ${link.linkedAt}.` : "The code was claimed, but there's no link document.")
      return
    }
  }
  console.log("The code expired.")
}

async function status() {
  const state = await session()
  const link = await getDocument(state, `lenses/${state.uid}`)
  console.log(link ? `Linked since ${link.linkedAt} (code ${link.linkCode}).` : "Not linked.")
}

async function workouts() {
  const state = await session()
  for (const machine of MACHINES) {
    try {
      const workout = await getDocument(state, `lenses/${state.uid}/workouts/${machine}`)
      if (!workout) {
        console.log(`${machine}: no workout (the Lens shows its demo)`)
        continue
      }
      const total = workout.intervals.reduce((sum, i) => sum + i.durationSec, 0)
      console.log(`${machine}: "${workout.title}" (${workout.archetype}), ${workout.intervals.length} intervals, ${Math.round(total / 60)} min, HRmax ${workout.hrMaxBpm} ${workout.hrMaxSource}`)
      for (const i of workout.intervals) console.log(`    ${i.kind.padEnd(8)} ${String(i.durationSec).padStart(5)} s  L${i.lowLevel}–${i.highLevel}  ${i.name}`)
    } catch (error) {
      console.log(`${machine}: ${error.message}`)
    }
  }
}

async function result(machine, flags) {
  if (!MACHINES.includes(machine)) throw new Error(`Machine is one of ${MACHINES.join(", ")}`)
  const state = await session()
  const workout = flags.has("--demo") ? null : await getDocument(state, `lenses/${state.uid}/workouts/${machine}`)
  const demo = {bike: ["Long intervals", 6], crossTrainer: ["Zone 2", 3], treadmill: ["Fartlek", 7]}[machine]
  const planned = workout ? workout.intervals.length : demo[1]
  const partial = flags.has("--partial")
  const done = partial ? Math.max(1, Math.floor(planned / 2)) : planned
  const seconds = workout ? workout.intervals.slice(0, done).reduce((sum, i) => sum + i.durationSec, 0) : done * 50
  const data = {
    schemaVersion: 1,
    session: {
      machine,
      workout: workout ? workout.title : demo[0],
      workoutSource: workout ? "kesta" : "demo",
      activeSeconds: seconds,
      intervalsCompleted: done,
      intervalsPlanned: planned,
      completed: !partial,
      heartRateSource: "demo",
    },
  }
  if (machine === "treadmill") {
    const speedKmh = 10.8
    data.treadmill = {source: "demo", speedKmh, paceSecPerKm: Math.round(3600 / speedKmh), distanceM: Math.round((speedKmh * 1000 * seconds) / 3600), timeSec: seconds}
  }
  const id = Array.from({length: 20}, () => "abcdefghijklmnopqrstuvwxyz0123456789"[randomInt(36)]).join("")
  await create(state, `lenses/${state.uid}/results/${id}`, data)
  console.log(`Saved "${data.session.workout}" on the ${machine}: ${done}/${planned} intervals, ${seconds} s, ${data.session.workoutSource}.`)
}

const [command, ...rest] = process.argv.slice(2)
try {
  switch (command) {
    case "link": await link(); break
    case "status": await status(); break
    case "workouts": await workouts(); break
    case "result": await result(rest[0], new Set(rest.slice(1))); break
    case "reset": rmSync(statePath, {force: true}); console.log("Forgot the stand-in Lens."); break
    default: console.log("Usage: lens-standin.mjs link | status | workouts | result <machine> [--demo] [--partial] | reset")
  }
} catch (error) {
  console.error(error.message)
  process.exit(1)
}
