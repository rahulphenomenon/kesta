/**
 * C1 Overview, start and countdown (design brief, Done criteria 1).
 *
 * Launch: overview visible with 6 intervals and 5:00, above the handlebars.
 * Pinch Start workout (simulated) -> 3, 2, 1 on screen with 3 beeps -> Warm-up
 * 0:30 ticking each real second -> "Work 1 of 2" at 1:00 -> all six intervals
 * in order -> summary. Time is skipped with advanceSeconds only.
 */

import {Scenario} from "Leaf.lspkg/Scenarios/scenario/Scenario"
import {nextFrame, sleep} from "Leaf.lspkg/Utils/common/Utils"

import {
  Checks,
  colorStr,
  log,
  main,
  resetInput,
  sameColor,
  snap,
  startViaPinch,
  stepUntil,
  textOf,
  txt,
  visible,
  waitFor,
  worldPos,
} from "./KestaTestKit"

const NAMES = ["Warm-up", "Work 1", "Rest 1", "Work 2", "Rest 2", "Cool-down"]
const TIMES = ["0:30", "1:00", "1:00", "1:00", "1:00", "0:30"]
const TITLES = ["Warm-up", "Work 1 of 2", "Rest", "Work 2 of 2", "Rest", "Cool-down"]

@component
export class KestaC1OverviewStartScenario extends Scenario {
  async run(): Promise<void> {
    resetInput()
    const c = new Checks("C1")
    await sleep(1500)
    const m = main()
    m.setTimeScale(1)

    // ── Overview at launch ──
    await waitFor(() => visible("KestaOverviewView"), 3000)
    c.eq(snap().phase, "overview", "phase at launch")
    c.check(visible("KestaOverviewView"), "overview view visible at launch")
    c.check(!visible("KestaCountdownView") && !visible("KestaGlanceView") && !visible("KestaSummaryView"), "other views hidden at launch")
    for (let i = 0; i < 6; i++) {
      c.eq(txt("KestaOverviewRowName" + i), NAMES[i], "overview row " + i + " name")
      c.eq(txt("KestaOverviewRowTime" + i), TIMES[i], "overview row " + i + " duration")
    }
    c.eq(txt("KestaOverviewTotal"), "6 intervals · 5:00 total", "overview total text")
    c.check(visible("KestaStartButton"), "Start workout button visible")
    const panelY = worldPos("KestaPanel").y
    const barY = worldPos("KestaHandlebar").y
    c.check(panelY > barY, "panel sits above the handlebar stand-in", "panelY=" + panelY.toFixed(1) + " handlebarY=" + barY.toFixed(1))

    // ── Pinch Start -> 3, 2, 1 ──
    const beeps0 = snap().cueCounts.countdownBeep
    const shown: string[] = []
    const watcher = (async () => {
      // Record each distinct countdown number shown while the countdown view is up.
      const t0 = getTime()
      while ((getTime() - t0) < 8) {
        if (visible("KestaCountdownView")) {
          const v = txt("KestaStartCountdownNumber")
          if (shown.length === 0 || shown[shown.length - 1] !== v) shown.push(v)
        }
        if (snap().phase === "running") return
        await nextFrame()
      }
    })()
    const path = await startViaPinch(c)
    c.note("Start input path: " + path)
    await watcher
    c.eq(shown.join(","), "3,2,1", "start countdown numbers shown on the panel")
    c.eq(snap().cueCounts.countdownBeep - beeps0, 3, "countdown beeps (cue events)")

    // ── Warm-up 0:30 ticking each real second ──
    c.eq(snap().intervalName, "Warm-up", "first interval after countdown")
    c.check(visible("KestaGlanceView") && !visible("KestaCountdownView"), "glance view replaces countdown")
    const ticks: Array<{text: string; t: number}> = []
    const t0 = getTime()
    while (getTime() - t0 < 3.6) {
      const v = txt("KestaCountdownText")
      if (ticks.length === 0 || ticks[ticks.length - 1].text !== v) ticks.push({text: v, t: getTime()})
      await nextFrame()
    }
    log("C1 warm-up ticks: " + ticks.map((k) => k.text + "@" + (k.t - t0).toFixed(2)).join(" "))
    c.eq(ticks.length > 0 ? ticks[0].text : "", "0:30", "warm-up countdown starts at 0:30")
    c.check(ticks.length >= 4, "countdown ticked at least 3 times in 3.6 s", ticks.map((k) => k.text).join(","))
    let stepOk = true
    let gapsOk = true
    for (let i = 1; i < ticks.length; i++) {
      const prev = parseInt(ticks[i - 1].text.split(":")[1], 10)
      const cur = parseInt(ticks[i].text.split(":")[1], 10)
      if (prev - cur !== 1) stepOk = false
      const gap = ticks[i].t - ticks[i - 1].t
      if (i > 1 && (gap < 0.8 || gap > 1.2)) gapsOk = false
    }
    c.check(stepOk, "countdown decreases by exactly one second per tick")
    c.check(gapsOk, "ticks are ~1 s apart in real time (timeScale 1)")

    // ── Skip time through every interval (test hook) and check each start ──
    m.setTimeScale(0)
    const order: string[] = [snap().intervalName]
    const labelColors: Record<string, vec4> = {}
    for (let i = 1; i < 6; i++) {
      const stepped = stepUntil(() => snap().intervalIndex === i || snap().phase === "summary", 70)
      const s = snap()
      c.check(stepped >= 0 && s.intervalIndex === i, "reached interval " + i)
      order.push(s.intervalName)
      c.eq(txt("KestaIntervalLabel"), TITLES[i], "interval label at start of " + NAMES[i])
      c.eq(txt("KestaCountdownText"), TIMES[i], "countdown text at start of " + NAMES[i])
      c.eq(s.remainingText, TIMES[i], "snapshot remaining at start of " + NAMES[i])
      labelColors[s.intervalKind] = textOf("KestaIntervalLabel").textFill.color
    }
    c.eq(order.join(","), NAMES.join(","), "intervals run in plan order")

    // Work vs rest label colors differ (visible state).
    const wc = labelColors["work"]
    const rc = labelColors["rest"]
    c.check(!!wc && !!rc && !sameColor(wc, rc), "work and rest interval labels use different colors", "work=" + (wc ? colorStr(wc) : "?") + " rest=" + (rc ? colorStr(rc) : "?"))

    // ── Run out the cool-down -> summary ──
    const toEnd = stepUntil(() => snap().phase === "summary", 40)
    const s = snap()
    c.check(toEnd >= 0, "session reached the summary after cool-down")
    c.eq(s.phase, "summary", "phase after cool-down")
    c.eq(s.intervalsCompleted, 6, "intervals completed")
    await nextFrame()
    c.check(visible("KestaSummaryView") && !visible("KestaGlanceView"), "summary card replaces the glance panel")
    c.eq(txt("KestaSummaryIntervals"), "6 of 6 intervals", "summary intervals text")
    c.eq(txt("KestaSummaryTotal"), "Total time 5:00", "summary total time text")
    log("C1 cueLog: " + s.cueLog.join(" "))
    c.finish()
  }
}
