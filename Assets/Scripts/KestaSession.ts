/**
 * KestaSession: the interval-session state machine. Plain TypeScript, no scene access.
 *
 * Owns: phase (overview → countdown → running ⇄ paused → summary), the current
 * interval and its clock, the DEMO heart rate and its zone status, heart-rate cue
 * timing (grace periods, once per excursion), the 5-second warning, and the summary.
 * Clock: driven only by advance(dt). The caller decides the time scale, so tests
 * can step it fast or one second at a time.
 * Must not: touch UI or audio. It reports cues through onCue and changes through onChange.
 */

import {sampleDemoHeartRate} from "./KestaDemoHeartRate"
import {
  CueGracePeriods,
  HeartRateKeyframe,
  INTERVAL_BEEP_FROM_SEC,
  INTERVAL_WARNING_SEC,
  PlanInterval,
  START_COUNTDOWN_SEC,
  totalDurationSec,
} from "./KestaPlan"
import {classifyHeartRate, HeartRateZone, HrStatus, zoneForLevels} from "./KestaZones"

export type SessionPhase = "overview" | "countdown" | "running" | "paused" | "summary"

export type CueName =
  | "countdownBeep" // 3, 2, 1 before the warm-up
  | "warningBeep" // 3, 2, 1 at the end of an interval
  | "intervalStart" // a new interval begins
  | "push" // rising chime, heart rate below zone in work
  | "easeOff" // falling chime, heart rate above zone in work
  | "finish" // summary card appears

/** Fixed simulation step. Integer milliseconds keep the clock exact at any time scale. */
const TICK_MS = 50

export class KestaSession {
  readonly plan: ReadonlyArray<PlanInterval>
  readonly hrMaxBpm: number
  readonly grace: CueGracePeriods
  readonly zones: ReadonlyArray<HeartRateZone>
  /** DEMO heart-rate keyframes, one curve per interval. */
  readonly heartRateScript: ReadonlyArray<ReadonlyArray<HeartRateKeyframe>>

  private _phase: SessionPhase = "overview"
  private _countdownMs = 0
  private _intervalIndex = -1
  private _intervalElapsedMs = 0
  private _activeMs = 0
  private _intervalsCompleted = 0
  private _completedAll = false
  private _lastDisplaySec = -1
  private _lastHrSecond = -1
  private _hrBpm = 0
  private _hrStatus: HrStatus = "in"
  private _excursionStatus: HrStatus = "in"
  private _excursionStartSec = 0
  private _excursionChimed = false
  private _carryMs = 0
  private _lastCue: CueName | "" = ""
  private _cueCounts: Record<CueName, number> = {
    countdownBeep: 0,
    warningBeep: 0,
    intervalStart: 0,
    push: 0,
    easeOff: 0,
    finish: 0,
  }
  private _cueLog: string[] = []

  private cueListeners: Array<(cue: CueName) => void> = []
  private changeListeners: Array<() => void> = []

  constructor(
    plan: ReadonlyArray<PlanInterval>,
    hrMaxBpm: number,
    grace: CueGracePeriods,
    heartRateScript: ReadonlyArray<ReadonlyArray<HeartRateKeyframe>>
  ) {
    this.plan = plan
    this.heartRateScript = heartRateScript
    this.hrMaxBpm = hrMaxBpm
    this.grace = grace
    this.zones = plan.map((i) => zoneForLevels(hrMaxBpm, i.lowLevel, i.highLevel))
  }

  // ── Subscriptions ─────────────────────────────────────────────────────────
  onCue(listener: (cue: CueName) => void): void {
    this.cueListeners.push(listener)
  }
  onChange(listener: () => void): void {
    this.changeListeners.push(listener)
  }

  // ── Read-only state ───────────────────────────────────────────────────────
  get phase(): SessionPhase {
    return this._phase
  }
  get isPaused(): boolean {
    return this._phase === "paused"
  }
  get intervalIndex(): number {
    return this._intervalIndex
  }
  get currentInterval(): PlanInterval | null {
    return this.plan[this._intervalIndex] ?? null
  }
  get currentZone(): HeartRateZone | null {
    return this.zones[this._intervalIndex] ?? null
  }
  /** Whole seconds shown on the 3, 2, 1 countdown. */
  get countdownValue(): number {
    return Math.max(0, Math.ceil(this._countdownMs / 1000))
  }
  /** Exact seconds left in the current interval. */
  get remainingExactSec(): number {
    const i = this.currentInterval
    return i ? Math.max(0, i.durationSec - this._intervalElapsedMs / 1000) : 0
  }
  /** Whole seconds shown on the interval countdown (ceil, so 1:00 shows first). */
  get remainingSec(): number {
    const i = this.currentInterval
    if (!i) return 0
    return Math.max(0, Math.ceil((i.durationSec * 1000 - this._intervalElapsedMs) / 1000))
  }
  get intervalElapsedSec(): number {
    return this._intervalElapsedMs / 1000
  }
  /** True in the last INTERVAL_WARNING_SEC seconds of an interval. */
  get warningActive(): boolean {
    const running = this._phase === "running" || this._phase === "paused"
    return running && this.currentInterval !== null && this.remainingExactSec <= INTERVAL_WARNING_SEC
  }
  get hrBpm(): number {
    return this._hrBpm
  }
  get hrStatus(): HrStatus {
    return this._hrStatus
  }
  get intervalsCompleted(): number {
    return this._intervalsCompleted
  }
  get completedAll(): boolean {
    return this._completedAll
  }
  /** Time spent in intervals (excludes the start countdown and pauses). */
  get activeSec(): number {
    return this._activeMs / 1000
  }
  get totalPlanSec(): number {
    return totalDurationSec(this.plan)
  }
  get lastCue(): CueName | "" {
    return this._lastCue
  }
  get cueCounts(): Readonly<Record<CueName, number>> {
    return this._cueCounts
  }
  /** "<cue>@<interval index>:<second>" entries, oldest first (last 50). */
  get cueLog(): ReadonlyArray<string> {
    return this._cueLog
  }

  // ── Commands ──────────────────────────────────────────────────────────────
  /** Overview → 3, 2, 1 countdown. */
  start(): boolean {
    if (this._phase !== "overview") return false
    this._phase = "countdown"
    this._countdownMs = START_COUNTDOWN_SEC * 1000
    this._lastDisplaySec = this.countdownValue
    this.emitCue("countdownBeep")
    this.emitChange()
    return true
  }

  pause(): boolean {
    if (this._phase !== "running") return false
    this._phase = "paused"
    this.emitChange()
    return true
  }

  resume(): boolean {
    if (this._phase !== "paused") return false
    this._phase = "running"
    this.emitChange()
    return true
  }

  /** Ends the workout. Only allowed while paused, so a stray pinch can't end it. */
  end(): boolean {
    if (this._phase !== "paused") return false
    this.finish(false)
    return true
  }

  /** Advance the session clock by dt seconds (already scaled by the caller). */
  advance(dtSec: number): void {
    if (!(dtSec > 0)) return
    if (this._phase !== "countdown" && this._phase !== "running") return
    let budgetMs = Math.round(dtSec * 1000) + this._carryMs
    // Cap one call at 10 minutes of session time so a huge dt can't hang a frame.
    budgetMs = Math.min(budgetMs, 600000)
    let changed = false
    while (budgetMs >= TICK_MS && (this._phase === "countdown" || this._phase === "running")) {
      budgetMs -= TICK_MS
      if (this.tick()) changed = true
    }
    this._carryMs = this._phase === "countdown" || this._phase === "running" ? budgetMs : 0
    if (changed) this.emitChange()
  }

  // ── Internals ─────────────────────────────────────────────────────────────
  /** One TICK_MS step. Returns true when anything visible changed. */
  private tick(): boolean {
    if (this._phase === "countdown") {
      this._countdownMs -= TICK_MS
      if (this._countdownMs <= 0) {
        this.beginInterval(0)
        return true
      }
      const shown = this.countdownValue
      if (shown !== this._lastDisplaySec) {
        this._lastDisplaySec = shown
        this.emitCue("countdownBeep")
        return true
      }
      return false
    }

    const interval = this.currentInterval
    if (!interval) return false
    this._intervalElapsedMs += TICK_MS
    this._activeMs += TICK_MS

    if (this._intervalElapsedMs >= interval.durationSec * 1000) {
      this._intervalsCompleted++
      if (this._intervalIndex + 1 < this.plan.length) {
        this.beginInterval(this._intervalIndex + 1)
      } else {
        this.finish(true)
      }
      return true
    }

    let changed = false
    const shown = this.remainingSec
    if (shown !== this._lastDisplaySec) {
      this._lastDisplaySec = shown
      changed = true
      if (shown >= 1 && shown <= INTERVAL_BEEP_FROM_SEC) this.emitCue("warningBeep")
    }
    const second = Math.floor(this._intervalElapsedMs / 1000)
    if (second !== this._lastHrSecond) {
      this.updateHeartRate(second)
      changed = true
    }
    return changed
  }

  private beginInterval(index: number): void {
    this._phase = "running"
    this._intervalIndex = index
    this._intervalElapsedMs = 0
    this._lastDisplaySec = this.remainingSec
    this._excursionStatus = "in"
    this._excursionChimed = false
    this.updateHeartRate(0)
    this.emitCue("intervalStart")
  }

  /** Sample the DEMO heart rate for this second and run the cue rules. */
  private updateHeartRate(second: number): void {
    this._lastHrSecond = second
    const interval = this.currentInterval
    const zone = this.currentZone
    if (!interval || !zone) return
    this._hrBpm = sampleDemoHeartRate(this.heartRateScript, this._intervalIndex, second, zone)
    this._hrStatus = classifyHeartRate(this._hrBpm, zone)

    // Color and Push / Ease off text change at once (UI reads hrStatus).
    // Sound: work intervals only, after the grace period, once per excursion.
    if (this._hrStatus === "in") {
      this._excursionStatus = "in"
      this._excursionChimed = false
      return
    }
    if (this._hrStatus !== this._excursionStatus) {
      this._excursionStatus = this._hrStatus
      this._excursionStartSec = second
      this._excursionChimed = false
    }
    if (interval.kind !== "work" || this._excursionChimed) return
    const countFrom = Math.max(this._excursionStartSec, this.grace.workStartGraceSec)
    if (second >= this.grace.workStartGraceSec && second - countFrom >= this.grace.outOfRangeDelaySec) {
      this._excursionChimed = true
      this.emitCue(this._hrStatus === "below" ? "push" : "easeOff")
    }
  }

  private finish(completedAll: boolean): void {
    this._completedAll = completedAll
    this._phase = "summary"
    this._carryMs = 0
    this.emitCue("finish")
    this.emitChange()
  }

  private emitCue(cue: CueName): void {
    this._lastCue = cue
    this._cueCounts[cue]++
    const second = Math.floor(this._intervalElapsedMs / 1000)
    this._cueLog.push(cue + "@" + this._intervalIndex + ":" + second)
    if (this._cueLog.length > 50) this._cueLog.shift()
    for (const l of this.cueListeners) l(cue)
  }

  private emitChange(): void {
    for (const l of this.changeListeners) l()
  }
}
