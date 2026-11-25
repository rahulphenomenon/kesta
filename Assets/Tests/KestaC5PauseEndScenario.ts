/**
 * C5 Pause and end (design brief, Done criteria 5).
 *
 * In Work 1: End workout is not reachable while running. Pinch Pause (simulated)
 * -> countdown and heart rate freeze (checked over 2.5 s real time at 4x),
 * Resume and End workout shown. Pinch Resume -> continues from the same second.
 * Pause again, pinch End workout -> summary card with the check-mark/burst
 * animation running, intervals completed and total time shown.
 */

import {RoundedRectangle} from "UIKit.lspkg/Scripts/Visuals/RoundedRectangle/RoundedRectangle"
import {findInteractableByName} from "Leaf.lspkg/Interactors/InteractableUtils"
import {Scenario} from "Leaf.lspkg/Scenarios/scenario/Scenario"
import {nextFrame, sleep} from "Leaf.lspkg/Utils/common/Utils"

import {CONTROL_SWAP_GUARD_SEC} from "../Scripts/KestaPanelUI"
import {Checks, log, main, pinch, resetInput, snap, so, startViaPinch, stepUntil, txt, visible, waitFor} from "./KestaTestKit"

function clock(totalSeconds: number): string {
  const m = Math.floor(totalSeconds / 60)
  const r = totalSeconds % 60
  return m + ":" + (r < 10 ? "0" + r : "" + r)
}

@component
export class KestaC5PauseEndScenario extends Scenario {
  async run(): Promise<void> {
    resetInput()
    const c = new Checks("C5")
    await sleep(1500)
    const m = main()
    m.setTimeScale(1)
    await startViaPinch(c)
    await waitFor(() => snap().phase === "running", 6000)
    m.setTimeScale(0)
    stepUntil(() => snap().intervalIndex === 1, 40)
    m.advanceSeconds(10)
    c.eq(snap().intervalName, "Work 1", "in Work 1 for the pause check")

    // End workout guarded while running.
    c.check(visible("KestaPauseButton"), "Pause button visible while running")
    c.check(!visible("KestaEndButton") && !findInteractableByName("KestaEndButton", undefined, true), "End workout not available while running")

    // ── Pinch Pause -> freeze ── (clock held during the pinch, then 4x to prove the freeze)
    const pausePath = await pinch("KestaPauseButton", c)
    let paused = snap().paused
    c.check(paused, "Pause pinch pauses the session", "path=" + pausePath)
    if (!paused) {
      c.note("FALLBACK logic only, input not simulated: main().pause()")
      m.pause()
    }
    await nextFrame()
    const frozenText = txt("KestaCountdownText")
    const frozenHr = txt("KestaHeartRateValue")
    const frozenSnap = snap()
    m.setTimeScale(4)
    c.check(visible("KestaResumeButton") && visible("KestaEndButton"), "Resume and End workout shown while paused")
    c.check(!visible("KestaPauseButton"), "Pause button hidden while paused")
    let changed = false
    const t0 = getTime()
    while (getTime() - t0 < 2.5) {
      await nextFrame()
      if (txt("KestaCountdownText") !== frozenText || txt("KestaHeartRateValue") !== frozenHr) changed = true
    }
    const after = snap()
    c.check(!changed && after.remainingSeconds === frozenSnap.remainingSeconds && after.hrBpm === frozenSnap.hrBpm, "countdown and heart rate frozen for 2.5 s real (10 s session at 4x)", "countdown " + frozenText + " -> " + txt("KestaCountdownText") + ", hr " + frozenHr + " -> " + txt("KestaHeartRateValue"))
    c.check(!changed, "no visible countdown/HR change while paused")
    // The pause must not pulse the countdown either (only relevant in the last 5 s, noted).

    // ── Pinch Resume -> same second ── (clock held during the pinch so the comparison is exact)
    m.setTimeScale(0)
    const resumePath = await pinch("KestaResumeButton", c)
    let running = snap().phase === "running"
    c.check(running, "Resume pinch resumes the session", "path=" + resumePath)
    if (!running) {
      c.note("FALLBACK logic only, input not simulated: main().resume()")
      m.resume()
    }
    const resumedText = txt("KestaCountdownText")
    const resumedSecs = snap().remainingSeconds
    c.check(resumedSecs === frozenSnap.remainingSeconds && resumedText === frozenText, "resume continues from the same second", "paused at " + frozenText + ", resumed at " + resumedText)
    c.check(visible("KestaPauseButton") && !visible("KestaResumeButton") && !visible("KestaEndButton"), "after resume: Pause shown, Resume/End hidden")
    m.setTimeScale(1)
    await sleep(1300)
    m.setTimeScale(0)
    c.check(snap().remainingSeconds < resumedSecs, "countdown runs again after resume", resumedText + " -> " + txt("KestaCountdownText"))

    // ── Pause again, pinch End workout -> summary ──
    const pause2 = await pinch("KestaPauseButton", c)
    paused = snap().paused
    c.check(paused, "second Pause pinch pauses", "path=" + pause2)
    if (!paused) {
      c.note("FALLBACK logic only, input not simulated: main().pause()")
      m.pause()
    }
    // A person reads the paused controls before pinching End; pinches right after the swap are ignored.
    await sleep((CONTROL_SWAP_GUARD_SEC + 0.2) * 1000)
    const beforeEnd = snap()
    // Animation sampler: armed before the pinch so it records from the first summary frame.
    const stroke1 = so("KestaSummaryCheckStroke1").getComponent(RoundedRectangle.getTypeName()) as RoundedRectangle
    const ring = so("KestaSummaryRing").getComponent(RoundedRectangle.getTypeName()) as RoundedRectangle
    const particle = so("KestaSummaryParticle0").getComponent(RoundedRectangle.getTypeName()) as RoundedRectangle
    const anim = {minW: 1e9, maxW: 0, maxRing: 0, maxParticle: 0, particleMoved: 0, frames: 0, startedAt: -1}
    const sampler = (async () => {
      const armed = getTime()
      while (snap().phase !== "summary") {
        if (getTime() - armed > 15) return
        await nextFrame()
      }
      anim.startedAt = getTime()
      let from: vec3 | null = null
      while (getTime() - anim.startedAt < 2.4) {
        anim.frames++
        anim.minW = Math.min(anim.minW, stroke1.size.x)
        anim.maxW = Math.max(anim.maxW, stroke1.size.x)
        anim.maxRing = Math.max(anim.maxRing, ring.opacity)
        anim.maxParticle = Math.max(anim.maxParticle, particle.opacity)
        const p = particle.getSceneObject().getTransform().getLocalPosition()
        if (!from) from = p
        anim.particleMoved = Math.max(anim.particleMoved, p.distance(from))
        await nextFrame()
      }
    })()
    const endPath = await pinch("KestaEndButton", c)
    let ended = snap().phase === "summary"
    c.check(ended, "End workout pinch ends the session", "path=" + endPath)
    if (!ended) {
      c.note("FALLBACK logic only, input not simulated: main().endWorkout()")
      m.endWorkout()
    }
    const s = snap()
    c.check(s.summaryShown && visible("KestaSummaryView") && !visible("KestaGlanceView"), "summary card replaces the panel")
    c.eq(txt("KestaSummaryTitle"), "Session ended", "summary title for an early end")
    c.eq(txt("KestaSummaryIntervals"), s.intervalsCompleted + " of 6 intervals", "summary intervals completed text")
    c.eq(s.intervalsCompleted, beforeEnd.intervalsCompleted, "intervals completed unchanged by ending")
    c.eq(s.intervalsCompleted, 1, "1 interval (warm-up) completed when ending in Work 1")
    c.eq(txt("KestaSummaryTotal"), "Total time " + clock(s.totalActiveSeconds), "summary total time text")
    c.check(s.totalActiveSeconds >= 40 && s.totalActiveSeconds <= 45, "total time counts active time only (pauses excluded)", "total=" + s.totalActiveSeconds + " s")

    // ── Animation: ring, self-drawing check, burst ──
    await sampler
    const {minW, maxW, maxRing, maxParticle, particleMoved} = anim
    c.note("animation sampled over " + anim.frames + " frames from the first summary frame")
    c.check(maxW - minW > 1.5, "check-mark stroke draws itself (length grows)", "stroke width " + minW.toFixed(2) + " -> " + maxW.toFixed(2))
    c.check(maxRing > 0.2, "ring fades in", "max opacity " + maxRing.toFixed(2))
    c.check(maxParticle > 0.2 && particleMoved > 1, "particle burst plays (dots fly out and fade)", "max opacity " + maxParticle.toFixed(2) + ", moved " + particleMoved.toFixed(1) + " cm")
    c.eq(particle.opacity, 0, "burst particles fade out at the end")
    log("C5 cues: " + s.cueLog.slice(-6).join(" "))
    c.finish()
  }
}
