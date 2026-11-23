/**
 * KestaTestKit: shared helpers for the Kesta LEAF scenarios (test-only).
 *
 * - Finds the KestaMain component and named scene objects / texts.
 * - Drives user input through simulated SIK input: a LEAF simulated hand first,
 *   then the LEAF default SIK interactor if the hand cannot reach the target.
 *   Every input records which path was used so the report can say so.
 * - A soft-check collector: each check prints a PASS/FAIL line and the scenario
 *   fails at the end (via LEAF expect) if any check failed, so one run reports
 *   every finding instead of stopping at the first.
 */

import {Interactable} from "InteractionKit.lspkg/Components/Interaction/Interactable/Interactable"
import {findInteractableByName} from "Leaf.lspkg/Interactors/InteractableUtils"
import {DefaultLeafInteractor} from "Leaf.lspkg/Interactors/interactor/DefaultLeafInteractor"
import {LeafHandInteractor} from "Leaf.lspkg/Interactors/interactor/LeafTwoHandInteractor"
import {expect} from "Leaf.lspkg/Utils/common/Expect"
import {findSceneObjectByName, nextFrame, sleep} from "Leaf.lspkg/Utils/common/Utils"

import {KestaMain, KestaSnapshot} from "../Scripts/KestaMain"

export const TAG = "[KestaTest]"

export function log(msg: string): void {
  print(TAG + " " + msg)
}

/** Soft-assertion collector. */
export class Checks {
  private failures: string[] = []
  private passes = 0
  constructor(private readonly scenario: string) {}

  check(ok: boolean, what: string, detail: string = ""): boolean {
    if (ok) {
      this.passes++
      log(this.scenario + " PASS " + what + (detail ? " | " + detail : ""))
    } else {
      this.failures.push(what + (detail ? " (" + detail + ")" : ""))
      log(this.scenario + " FAIL " + what + (detail ? " | " + detail : ""))
    }
    return ok
  }

  eq(actual: any, expected: any, what: string): boolean {
    return this.check(actual === expected, what, "got=" + JSON.stringify(actual) + " expected=" + JSON.stringify(expected))
  }

  note(msg: string): void {
    log(this.scenario + " NOTE " + msg)
  }

  /** Throws (LEAF expect) if anything failed. */
  finish(): void {
    log(this.scenario + " SUMMARY passed=" + this.passes + " failed=" + this.failures.length)
    for (const f of this.failures) log(this.scenario + " FAILED-CHECK " + f)
    expect(this.failures.length, this.scenario + " failed checks: " + this.failures.join(" ; ")).toBe(0)
  }
}

// ── Scene access ────────────────────────────────────────────────────────────
export function main(): KestaMain {
  const so = findSceneObjectByName("KestaMain")
  if (!so) throw new Error("KestaMain scene object not found")
  const m = so.getComponent(KestaMain.getTypeName()) as KestaMain
  if (!m) throw new Error("KestaMain component not found")
  return m
}

export function snap(): KestaSnapshot {
  return main().getSnapshot()
}

export function so(name: string): SceneObject {
  const o = findSceneObjectByName(name)
  if (!o) throw new Error("Scene object not found: " + name)
  return o
}

export function textOf(name: string): Text {
  const t = so(name).getComponent("Component.Text") as Text
  if (!t) throw new Error("No Text on " + name)
  return t
}

export function txt(name: string): string {
  return textOf(name).text
}

/** Enabled itself and every ancestor enabled. */
export function visible(name: string): boolean {
  let o: SceneObject | null = so(name)
  while (o) {
    if (!o.enabled) return false
    o = o.getParent()
  }
  return true
}

export function colorStr(c: vec4): string {
  return "(" + [c.x, c.y, c.z, c.w].map((v) => v.toFixed(2)).join(",") + ")"
}

export function sameColor(a: vec4, b: vec4, eps = 0.01): boolean {
  return Math.abs(a.x - b.x) < eps && Math.abs(a.y - b.y) < eps && Math.abs(a.z - b.z) < eps && Math.abs(a.w - b.w) < eps
}

export function worldPos(name: string): vec3 {
  return so(name).getTransform().getWorldPosition()
}

export function vstr(v: vec3): string {
  return "(" + v.x.toFixed(2) + "," + v.y.toFixed(2) + "," + v.z.toFixed(2) + ")"
}

/** Wait (real frames) until the predicate holds or the timeout passes. */
export async function waitFor(pred: () => boolean, timeoutMs: number): Promise<boolean> {
  const start = getTime()
  while (!pred()) {
    if ((getTime() - start) * 1000 > timeoutMs) return false
    await nextFrame()
  }
  return true
}

/**
 * Step the session (via the test hook) in 50 ms ticks until the predicate
 * holds. Returns the session seconds stepped, or -1 if it never held.
 */
export function stepUntil(pred: () => boolean, maxSec: number): number {
  const m = main()
  let t = 0
  while (!pred()) {
    if (t >= maxSec) return -1
    m.advanceSeconds(0.05)
    t += 0.05
  }
  return t
}

// ── Simulated input ─────────────────────────────────────────────────────────
export type InputPath = "hand" | "sik-default" | "none"

let defaultInteractor: DefaultLeafInteractor | null = null
function defaultSik(): DefaultLeafInteractor {
  if (!defaultInteractor) defaultInteractor = new DefaultLeafInteractor("KestaTestSikInteractor")
  return defaultInteractor
}
/** Call at the start of each scenario (LEAF destroys interactors on cleanup). */
export function resetInput(): void {
  defaultInteractor = null
}

export function interactable(name: string): Interactable {
  const i = findInteractableByName(name, undefined, true)
  if (!i) throw new Error("No enabled Interactable named " + name)
  return i
}

/**
 * Pinch an interactable with the simulated right hand; if that fails, with the
 * LEAF default SIK interactor (still simulated SIK input). Returns the path used.
 */
export async function pinch(name: string, c: Checks): Promise<InputPath> {
  const target = interactable(name)
  try {
    const hand = LeafHandInteractor.get("right")
    hand.eventTimeoutMs = 5000
    await hand.trigger(target)
    await sleep(250)
    c.note("pinch " + name + " via simulated hand")
    return "hand"
  } catch (e) {
    c.note("pinch " + name + " simulated hand failed: " + e + " -> retrying with LEAF default SIK interactor")
  }
  try {
    const d = defaultSik()
    d.eventTimeoutMs = 5000
    await d.trigger(target)
    await sleep(250)
    c.note("pinch " + name + " via LEAF default SIK interactor")
    return "sik-default"
  } catch (e) {
    c.note("pinch " + name + " default SIK interactor failed: " + e)
  }
  return "none"
}

/**
 * Grab-drag an interactable with the simulated hand (fallback: default SIK interactor).
 * LEAF grabs at a fixed offset from the target's center (+/-40% of its half-width,
 * right or left hand), so pick the side that lands on the surface you mean to grab.
 */
export async function drag(
  name: string,
  perUpdate: vec3,
  durationMs: number,
  c: Checks,
  side: "left" | "right" = "right"
): Promise<InputPath> {
  const target = interactable(name)
  try {
    const hand = LeafHandInteractor.get(side)
    hand.eventTimeoutMs = 5000
    await hand.drag(target, perUpdate, durationMs)
    await sleep(250)
    c.note("drag " + name + " via simulated hand")
    return "hand"
  } catch (e) {
    c.note("drag " + name + " simulated hand failed: " + e + " -> retrying with LEAF default SIK interactor")
  }
  try {
    const d = defaultSik()
    d.eventTimeoutMs = 5000
    await d.drag(target, perUpdate, durationMs)
    await sleep(250)
    c.note("drag " + name + " via LEAF default SIK interactor")
    return "sik-default"
  } catch (e) {
    c.note("drag " + name + " default SIK interactor failed: " + e)
  }
  return "none"
}

/** Common opening: lens ready, overview showing, then pinch Start and wait for the glance view. */
export async function startViaPinch(c: Checks): Promise<InputPath> {
  await waitFor(() => main().getSnapshot().panelView === "overview" && visible("KestaStartButton"), 5000)
  const path = await pinch("KestaStartButton", c)
  if (path === "none") {
    c.check(false, "Start workout pinch reached the button", "simulated input could not trigger KestaStartButton")
    c.note("FALLBACK logic only, input not simulated: main().startWorkout()")
    main().startWorkout()
  }
  return path
}
