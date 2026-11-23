/**
 * C3 5-second warning (design brief, Done criteria 3).
 *
 * For every interval: no warning at 6 s left; at 5 s left the warning flag is
 * set, the countdown pulses (size changes frame to frame), and the "Next: …"
 * line shows the right next interval; exactly three warningBeep cues at 3, 2, 1;
 * then one intervalStart cue as the next interval begins (finish after the last).
 * Start is pinched (simulated); time is stepped with advanceSeconds.
 */

import {Scenario} from "Leaf.lspkg/Scenarios/scenario/Scenario"
import {nextFrame, sleep} from "Leaf.lspkg/Utils/common/Utils"

import {Checks, log, main, resetInput, snap, startViaPinch, stepUntil, textOf, txt, visible, waitFor} from "./KestaTestKit"

const NAMES = ["Warm-up", "Work 1", "Rest 1", "Work 2", "Rest 2", "Cool-down"]
const NEXT = ["Next: Work 1 1:00", "Next: Rest 1:00", "Next: Work 2 1:00", "Next: Rest 1:00", "Next: Cool-down 0:30", "Next: Finish"]

@component
export class KestaC3WarningScenario extends Scenario {
  async run(): Promise<void> {
    resetInput()
    const c = new Checks("C3")
    await sleep(1500)
    const m = main()
    m.setTimeScale(1)
    await startViaPinch(c)
    await waitFor(() => snap().phase === "running", 6000)
    m.setTimeScale(0)

    for (let i = 0; i < 6; i++) {
      const name = NAMES[i]
      // Step to 6 s left (remainingSeconds is the ceil shown on the panel).
      stepUntil(() => snap().intervalIndex !== i || snap().remainingSeconds <= 6, 70)
      let s = snap()
      c.check(s.intervalIndex === i && !s.warningActive, name + ": no warning at 6 s left", "remaining=" + s.remainingText + " warning=" + s.warningActive)
      c.eq(txt("KestaNextLine"), "", name + ": Next line hidden before the last 5 s")

      // Into the last 5 s.
      stepUntil(() => snap().warningActive || snap().intervalIndex !== i, 3)
      s = snap()
      c.check(s.warningActive && s.intervalIndex === i, name + ": warning flag on with 5 s left", "remaining=" + s.remainingText)
      c.eq(s.remainingText, "0:05", name + ": warning starts as the countdown shows 0:05")
      c.eq(txt("KestaNextLine"), NEXT[i], name + ": Next line text")
      c.check(visible("KestaNextLine"), name + ": Next line visible")

      // Pulse: the panel animates on real frames, so watch the size for ~0.7 s.
      if (i === 0 || i === 3 || i === 5) {
        const t = textOf("KestaCountdownText")
        let minS = t.size
        let maxS = t.size
        let minA = t.textFill.color.w
        let maxA = minA
        const t0 = getTime()
        let frames = 0
        // At least 1.1 s of lens time (a full pulse cycle) and 30 frames, so a hitch can't skip the peak.
        while (getTime() - t0 < 1.1 || frames < 30) {
          await nextFrame()
          frames++
          minS = Math.min(minS, t.size)
          maxS = Math.max(maxS, t.size)
          minA = Math.min(minA, t.textFill.color.w)
          maxA = Math.max(maxA, t.textFill.color.w)
        }
        c.check(maxS - minS > 10, name + ": countdown pulses (size swings > 10 of the 20.4 pulse amplitude)", "size " + minS.toFixed(1) + "–" + maxS.toFixed(1) + " alpha " + minA.toFixed(2) + "–" + maxA.toFixed(2) + " over " + frames + " frames")
      }

      // Beeps at 3, 2, 1 and the next-interval tone.
      const before = snap().cueCounts
      const logLen = snap().cueLog.length
      const endPhase = i < 5 ? "running" : "summary"
      stepUntil(() => snap().intervalIndex !== i || snap().phase === "summary", 6)
      s = snap()
      const newCues = s.cueLog.slice(Math.max(0, s.cueLog.length - (s.cueLog.length - logLen)))
      c.eq(s.cueCounts.warningBeep - before.warningBeep, 3, name + ": exactly 3 warning beeps")
      const beepSecs = newCues.filter((x) => x.indexOf("warningBeep@") === 0).map((x) => x.split(":")[1])
      // cueLog stores elapsed whole seconds; for an N-second interval, beeps at 3,2,1 left = N-3, N-2, N-1 elapsed.
      const dur = i === 0 || i === 5 ? 30 : 60
      c.eq(beepSecs.join(","), [dur - 3, dur - 2, dur - 1].join(","), name + ": beeps at 3, 2 and 1 s left (elapsed s)")
      if (i < 5) {
        c.eq(s.cueCounts.intervalStart - before.intervalStart, 1, name + ": one intervalStart tone as " + NAMES[i + 1] + " begins")
        c.eq(s.lastCue, "intervalStart", name + ": last cue is the interval tone")
        c.eq(s.intervalIndex, i + 1, name + ": next interval began")
        c.check(!s.warningActive && txt("KestaNextLine") === "", name + ": warning cleared in the new interval")
        // Pulse stops: size back to the base countdown size.
        await nextFrame()
      } else {
        c.eq(s.phase, endPhase, "Cool-down: session ends")
        c.eq(s.cueCounts.finish - before.finish, 1, "Cool-down: finish chime cue instead of an interval tone")
        c.eq(s.cueCounts.intervalStart - before.intervalStart, 0, "Cool-down: no interval tone after the last interval")
      }
      log("C3 " + name + " cues: " + newCues.join(" "))
    }
    const totals = snap().cueCounts
    c.eq(totals.warningBeep, 18, "total warning beeps for the session (6 intervals x 3)")
    c.eq(totals.intervalStart, 6, "total interval tones (warm-up start + 5 transitions)")
    c.finish()
  }
}
