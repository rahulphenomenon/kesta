/**
 * C4 Plan view and moving the panel (design brief, Done criteria 4).
 *
 * In Rest 1 (so two intervals are finished): pinch the panel body (simulated)
 * -> plan view opens below the panel, current row highlighted ("Now"), finished
 * rows dimmed ("Done"); pinch again -> closes; open again and wait 8 s of
 * session time (timeScale 4 -> ~2 s real) -> closes on its own. Grab-drag the
 * panel (simulated) -> it moves, and is still there 3 s after release.
 * If a simulated panel pinch does not toggle the plan, that is recorded as a
 * FAIL and the remaining plan checks run through togglePlan() and are marked
 * "logic only, input not simulated".
 */

import {Scenario} from "Leaf.lspkg/Scenarios/scenario/Scenario"
import {sleep} from "Leaf.lspkg/Utils/common/Utils"

import {KestaPlanUI} from "../Scripts/KestaPlanUI"
import {Checks, drag, log, main, pinch, resetInput, snap, so, startViaPinch, stepUntil, textOf, txt, visible, vstr, waitFor, worldPos} from "./KestaTestKit"

@component
export class KestaC4PlanAndMoveScenario extends Scenario {
  async run(): Promise<void> {
    resetInput()
    const c = new Checks("C4")
    await sleep(1500)
    const m = main()
    m.setTimeScale(1)
    await startViaPinch(c)
    await waitFor(() => snap().phase === "running", 6000)
    m.setTimeScale(0)
    stepUntil(() => snap().intervalIndex === 2, 100)
    m.advanceSeconds(3)
    c.eq(snap().intervalName, "Rest 1", "in Rest 1 for the plan check")
    c.check(!visible("KestaPlanView") && !snap().planOpen, "plan view closed before the pinch")

    // ── Pinch panel -> open ──
    const panelPos0 = worldPos("KestaPanel")
    await this.togglePlanByPinch(c, true, "first pinch on the panel")
    const s1 = snap()
    c.check(s1.planOpen && visible("KestaPlanView"), "plan view open and visible", "planOpen=" + s1.planOpen)
    const panelPos1 = worldPos("KestaPanel")
    c.check(panelPos1.distance(panelPos0) < 0.5, "a pinch without drag does not move the panel", vstr(panelPos0) + " -> " + vstr(panelPos1))
    const planPos = worldPos("KestaPlanView")
    c.check(planPos.y < panelPos1.y - 5 && Math.abs(planPos.x - panelPos1.x) < 1, "plan view sits directly below the panel", "panel=" + vstr(panelPos1) + " plan=" + vstr(planPos))
    // Rows: 0,1 Done (dimmed), 2 Now (highlighted), 3-5 blank.
    const plan = so("KestaPlanView").getComponent(KestaPlanUI.getTypeName()) as KestaPlanUI
    for (let i = 0; i < 6; i++) {
      const status = txt("KestaPlanRowStatus" + i)
      const hl = so("KestaPlanRowHighlight" + i).enabled
      const alpha = textOf("KestaPlanRowName" + i).textFill.color.w
      if (i < 2) {
        c.eq(status, "Done", "plan row " + i + " status")
        c.check(Math.abs(alpha - plan.doneOpacity) < 0.01 && alpha < 1, "plan row " + i + " dimmed", "alpha=" + alpha.toFixed(2))
        c.check(!hl, "plan row " + i + " not highlighted")
      } else if (i === 2) {
        c.eq(status, "Now", "plan row 2 status")
        c.check(hl && visible("KestaPlanRowHighlight2"), "current row (Rest 1) highlighted")
        c.check(alpha > 0.99, "current row full opacity", "alpha=" + alpha.toFixed(2))
      } else {
        c.eq(status, "", "plan row " + i + " status (upcoming)")
        c.check(!hl && alpha > 0.99, "plan row " + i + " not highlighted, not dimmed")
      }
    }
    c.eq(txt("KestaPlanRowName2"), "Rest 1", "highlighted row is Rest 1")

    // ── Pinch again -> close ──
    await this.togglePlanByPinch(c, false, "second pinch on the panel")
    c.check(!snap().planOpen && !visible("KestaPlanView"), "plan view closed after the second pinch")

    // ── Open, then auto-close after 8 s (session time at 4x) ──
    await this.togglePlanByPinch(c, true, "third pinch on the panel (auto-close check)")
    if (snap().planOpen) {
      const left0 = snap().planAutoCloseInSeconds
      c.check(Math.abs(left0 - 8) < 0.3, "auto-close timer starts at 8 s", "left=" + left0.toFixed(2))
      m.setTimeScale(4)
      const t0 = getTime()
      const closed = await waitFor(() => !snap().planOpen, 5000)
      const realSec = getTime() - t0
      m.setTimeScale(0)
      c.check(closed && !visible("KestaPlanView"), "plan view closes on its own", "after " + realSec.toFixed(2) + " s real at 4x = " + (realSec * 4).toFixed(1) + " s session")
      c.check(realSec * 4 > 7 && realSec * 4 < 9.5, "auto-close happens at ~8 s (scaled)", (realSec * 4).toFixed(2) + " s")
    }

    // ── Grab-drag the panel ──
    const before = worldPos("KestaPanel")
    const planWasOpen = snap().planOpen
    // Grab the panel body with the left hand: its grab point lands on the countdown area.
    // (The right hand's grab point sits on the Pause button, which presses Pause instead of dragging.)
    // Drag down-left, away from the Pause button, so the hand stays over the panel body.
    const path = await drag("KestaPanel", new vec3(-0.4, -0.25, 0), 700, c, "left")
    c.check(path !== "none", "panel grab-drag performed with simulated input", "path=" + path)
    const atRelease = worldPos("KestaPanel")
    const moved = atRelease.distance(before)
    c.check(moved > 3, "panel moved by the drag", vstr(before) + " -> " + vstr(atRelease) + " (" + moved.toFixed(1) + " cm)")
    c.eq(snap().planOpen, planWasOpen, "drag does not toggle the plan view")
    await sleep(3000)
    const later = worldPos("KestaPanel")
    c.check(later.distance(atRelease) < 0.3, "panel stays where it was dropped (3 s later)", vstr(atRelease) + " -> " + vstr(later))
    log("C4 panel positions: start=" + vstr(before) + " release=" + vstr(atRelease) + " +3s=" + vstr(later))
    c.finish()
  }

  /** Pinch the panel body; if the plan does not toggle, record a FAIL and fall back to togglePlan(). */
  private async togglePlanByPinch(c: Checks, expectOpen: boolean, what: string): Promise<void> {
    const path = await pinch("KestaPanel", c)
    await sleep(200)
    const ok = snap().planOpen === expectOpen
    c.check(ok, what + " toggles the plan view " + (expectOpen ? "open" : "closed"), "input path=" + path + " planOpen=" + snap().planOpen)
    if (!ok) {
      c.note("FALLBACK logic only, input not simulated: main().togglePlan() for '" + what + "'")
      main().togglePlan()
      await sleep(100)
    }
  }
}
