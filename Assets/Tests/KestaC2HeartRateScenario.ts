/**
 * C2 Simulated heart rate and cues (design brief, Done criteria 2).
 *
 * The DEMO-tagged heart rate updates each second and the section is green in
 * zone. Work 1 drops below 147 -> amber "Push" + one push cue (after the 15 s
 * grace and 5 s out of range). Work 2 goes above 166 -> coral "Ease off" + one
 * easeOff cue. Both come back to green. Start is pinched (simulated); time is
 * stepped one second at a time with advanceSeconds.
 */

import {RoundedRectangle} from "UIKit.lspkg/Scripts/Visuals/RoundedRectangle/RoundedRectangle"
import {Scenario} from "Leaf.lspkg/Scenarios/scenario/Scenario"
import {nextFrame, sleep} from "Leaf.lspkg/Utils/common/Utils"

import {KestaPanelUI} from "../Scripts/KestaPanelUI"
import {Checks, colorStr, log, main, resetInput, sameColor, snap, so, startViaPinch, stepUntil, txt, visible, waitFor} from "./KestaTestKit"

interface Sample {
  sec: number
  bpm: number
  shown: string
  status: string
  statusText: string
  color: vec4
}

@component
export class KestaC2HeartRateScenario extends Scenario {
  async run(): Promise<void> {
    resetInput()
    const c = new Checks("C2")
    await sleep(1500)
    const m = main()
    m.setTimeScale(1)
    const panel = so("KestaPanel").getComponent(KestaPanelUI.getTypeName()) as KestaPanelUI
    const bg = so("KestaHeartRateBackground").getComponent(RoundedRectangle.getTypeName()) as RoundedRectangle
    const green = panel.inZoneColor
    const amber = panel.belowZoneColor
    const coral = panel.aboveZoneColor
    log("C2 colors in=" + colorStr(green) + " below=" + colorStr(amber) + " above=" + colorStr(coral))

    await startViaPinch(c)
    await waitFor(() => snap().phase === "running", 6000)
    m.setTimeScale(0)
    c.eq(snap().intervalName, "Warm-up", "running in warm-up")

    // DEMO tag
    c.eq(txt("KestaDemoTag"), "DEMO", "DEMO tag text")
    c.check(visible("KestaDemoTag"), "DEMO tag visible next to the heart rate")
    c.eq(snap().hrLabel, "DEMO", "snapshot HR label")

    const sample = (sec: number): Sample => {
      const s = snap()
      return {
        sec,
        bpm: s.hrBpm,
        shown: txt("KestaHeartRateValue"),
        status: s.hrStatus,
        statusText: txt("KestaHeartRateStatus"),
        color: bg.backgroundColor,
      }
    }

    // ── Updates each second (warm-up), shown value matches, green while in zone ──
    let changes = 0
    let mismatches = 0
    let notGreenInZone = 0
    let prev = sample(0)
    for (let sec = 1; sec <= 12; sec++) {
      m.advanceSeconds(1)
      const cur = sample(sec)
      if (cur.shown !== "" + cur.bpm) mismatches++
      if (cur.bpm !== prev.bpm) changes++
      if (cur.status === "in" && !sameColor(cur.color, green)) notGreenInZone++
      prev = cur
    }
    c.check(changes >= 9, "heart rate changes from second to second (12 s of warm-up)", changes + " of 12 seconds changed")
    c.eq(mismatches, 0, "shown bpm equals the session value every second")
    c.eq(notGreenInZone, 0, "section is green whenever in zone (warm-up)")
    c.eq(txt("KestaHeartRateStatus"), "In zone", "status text in zone")
    c.eq(txt("KestaHeartRateTarget"), "Target 92–129", "warm-up target text")

    // Real-time check: at timeScale 1 the shown value updates on its own.
    m.setTimeScale(1)
    const seen: string[] = []
    const t0 = getTime()
    while (getTime() - t0 < 3.2) {
      const v = txt("KestaHeartRateValue")
      if (seen.length === 0 || seen[seen.length - 1] !== v) seen.push(v)
      await nextFrame()
    }
    m.setTimeScale(0)
    c.check(seen.length >= 3, "shown heart rate updates in real time (3.2 s at 1x)", seen.join(","))

    // ── Work 1: below -> Push ──
    stepUntil(() => snap().intervalIndex === 1, 40)
    c.eq(txt("KestaHeartRateTarget"), "Target 147–166", "work target text")
    const work1 = this.walkInterval(1, sample)
    const push0 = work1.cuesBefore.push
    // The mid-interval dip: the first below-zone second after the HR has been in zone
    // (seconds 0..~8 are the climb from rest, also below zone; recorded separately).
    const firstIn1 = work1.samples.findIndex((x) => x.status === "in")
    const rampBelow1 = work1.samples.filter((x, k) => k < firstIn1 && x.status === "below").length
    c.note("Work 1 starts below zone for " + rampBelow1 + " s while HR climbs (panel shows amber Push then; no sound in the grace period)")
    const firstBelow = work1.samples.find((x, k) => k > firstIn1 && firstIn1 >= 0 && x.status === "below")
    c.check(!!firstBelow, "Work 1 drops below 147", firstBelow ? "first below at " + firstBelow.sec + "s bpm=" + firstBelow.bpm : "never below")
    if (firstBelow) {
      c.check(firstBelow.bpm < 147, "below sample bpm < 147", "bpm=" + firstBelow.bpm)
      c.eq(firstBelow.statusText, "Push", "status text when below")
      c.check(sameColor(firstBelow.color, amber), "section amber the moment HR is below", colorStr(firstBelow.color))
    }
    const allBelowAmber = work1.samples.filter((x) => x.status === "below").every((x) => sameColor(x.color, amber) && x.statusText === "Push")
    c.check(allBelowAmber, "every below-zone second shows amber + Push")
    c.eq(work1.cuesAfter.push - push0, 1, "push cue fired exactly once in Work 1")
    c.eq(work1.cuesAfter.easeOff - work1.cuesBefore.easeOff, 0, "no easeOff cue in Work 1")
    c.check(work1.pushSec >= 15, "push cue respects the 15 s work grace", "cue at " + work1.pushSec + "s")
    if (firstBelow) c.check(work1.pushSec - Math.max(firstBelow.sec, 15) >= 5, "push cue after 5 s out of range", "below from " + firstBelow.sec + "s, cue at " + work1.pushSec + "s")
    const backIn1 = firstBelow ? work1.samples.find((x) => x.sec > firstBelow.sec && x.status === "in") : undefined
    c.check(!!backIn1, "Work 1 returns to zone", backIn1 ? "back in at " + backIn1.sec + "s bpm=" + backIn1.bpm : "")
    if (backIn1) {
      c.check(sameColor(backIn1.color, green), "back to green after Push", colorStr(backIn1.color))
      c.eq(backIn1.statusText, "In zone", "status text back in zone")
    }

    // ── Rest 1: no HR chimes ──
    const restCues = snap().cueCounts
    stepUntil(() => snap().intervalIndex === 2, 5)
    const restTrace: string[] = []
    for (let sec = 0; sec < 15; sec++) {
      const x = sample(sec)
      restTrace.push(sec + ":" + x.bpm + x.status[0] + (x.status !== "in" ? "/" + x.statusText : ""))
      m.advanceSeconds(1)
    }
    c.note("Rest 1 first 15 s: " + restTrace.join(" "))
    stepUntil(() => snap().intervalIndex === 3, 70)
    c.eq(snap().cueCounts.push + snap().cueCounts.easeOff, restCues.push + restCues.easeOff, "no HR chime during Rest 1")

    // ── Work 2: above -> Ease off ──
    const work2 = this.walkInterval(3, sample)
    const firstIn2 = work2.samples.findIndex((x) => x.status === "in")
    const rampBelow2 = work2.samples.filter((x, k) => k < firstIn2 && x.status === "below").length
    c.note("Work 2 starts below zone for " + rampBelow2 + " s while HR climbs (amber Push shown, no sound)")
    const firstAbove = work2.samples.find((x, k) => k > firstIn2 && firstIn2 >= 0 && x.status === "above")
    c.check(!!firstAbove, "Work 2 goes above 166", firstAbove ? "first above at " + firstAbove.sec + "s bpm=" + firstAbove.bpm : "never above")
    if (firstAbove) {
      c.check(firstAbove.bpm > 166, "above sample bpm > 166", "bpm=" + firstAbove.bpm)
      c.eq(firstAbove.statusText, "Ease off", "status text when above")
      c.check(sameColor(firstAbove.color, coral), "section coral the moment HR is above", colorStr(firstAbove.color))
    }
    const allAboveCoral = work2.samples.filter((x) => x.status === "above").every((x) => sameColor(x.color, coral) && x.statusText === "Ease off")
    c.check(allAboveCoral, "every above-zone second shows coral + Ease off")
    c.eq(work2.cuesAfter.easeOff - work2.cuesBefore.easeOff, 1, "easeOff cue fired exactly once in Work 2")
    c.eq(work2.cuesAfter.push - work2.cuesBefore.push, 0, "no push cue in Work 2")
    c.check(work2.easeSec >= 15, "easeOff cue respects the 15 s work grace", "cue at " + work2.easeSec + "s")
    if (firstAbove) c.check(work2.easeSec - Math.max(firstAbove.sec, 15) >= 5, "easeOff cue after 5 s out of range", "above from " + firstAbove.sec + "s, cue at " + work2.easeSec + "s")
    const backIn2 = firstAbove ? work2.samples.find((x) => x.sec > firstAbove.sec && x.status === "in") : undefined
    c.check(!!backIn2, "Work 2 returns to zone", backIn2 ? "back in at " + backIn2.sec + "s bpm=" + backIn2.bpm : "")
    if (backIn2) c.check(sameColor(backIn2.color, green), "back to green after Ease off", colorStr(backIn2.color))

    // Spatial cue source (structure only; sound itself is not heard by tests).
    const pushHolder = so("KestaAudio_push")
    const ac = pushHolder.getComponent("Component.AudioComponent") as AudioComponent
    c.check(!!ac && !!ac.audioTrack, "push chime AudioComponent has a track")
    c.check(!!ac && ac.spatialAudio.enabled, "push chime is spatial")
    const chain: string[] = []
    let anc = pushHolder.getParent()
    while (anc) {
      chain.push(anc.name)
      anc = anc.getParent()
    }
    c.check(chain.indexOf("KestaPanel") >= 0, "cue audio is a descendant of the panel (moves with it)", "ancestors=" + chain.join(" < "))
    log("C2 Work1 trace: " + work1.samples.map((x) => x.sec + ":" + x.bpm + x.status[0]).join(" "))
    log("C2 Work2 trace: " + work2.samples.map((x) => x.sec + ":" + x.bpm + x.status[0]).join(" "))
    c.finish()
  }

  /** Step one interval second by second, sampling the visible state each second. */
  private walkInterval(index: number, sample: (sec: number) => Sample) {
    const m = main()
    const cuesBefore = {...snap().cueCounts}
    const samples: Sample[] = [sample(0)]
    let pushSec = -1
    let easeSec = -1
    for (let sec = 1; sec < 60; sec++) {
      const before = snap().cueCounts
      m.advanceSeconds(1)
      if (snap().intervalIndex !== index) break
      const after = snap().cueCounts
      if (after.push > before.push) pushSec = sec
      if (after.easeOff > before.easeOff) easeSec = sec
      samples.push(sample(sec))
    }
    return {samples, cuesBefore, cuesAfter: {...snap().cueCounts}, pushSec, easeSec}
  }
}
