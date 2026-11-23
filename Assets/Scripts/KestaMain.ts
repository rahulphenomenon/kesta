/**
 * KestaMain: orchestrates one station's workout on Specs (bike, cross trainer or treadmill).
 *
 * Owns: the station's KestaSession, the session clock (scaled by timeScale), the plan view
 * open/close timing, the station lock (one workout at a time, via KestaStations), the
 * treadmill console feed and capture, Send to Kesta, and pushing state into the UI modules.
 * Inputs: panel (KestaPanelUI), plan (KestaPlanUI), audio (KestaAudioController),
 * treadmillScreen (KestaTreadmillScreen, treadmill only).
 * Must not: build UI or text (UI modules do), or hold session rules (KestaSession does).
 *
 * Test hooks (LEAF / preview):
 *   - timeScale @input or setTimeScale(n): run the session clock n× faster.
 *   - advanceSeconds(s): step the session clock synchronously by s seconds.
 *   - getSnapshot(): every value a test needs (machine, phase, interval, remaining, HR,
 *     HR status, cues, plan open, paused, summary, blocked message, reading, send state).
 *   - startWorkout() / pause() / resume() / endWorkout() / togglePlan() / captureTreadmill()
 *     / saveToKesta() / openLink() / closeLink() / done(): same paths the buttons use.
 *   - Logs "[Kesta:<machine>] …" lines for phase changes, intervals, cues and sends.
 */

import {KestaAudioController} from "./KestaAudioController"
import {DEMO_SIGNAL_LABEL} from "./KestaDemoHeartRate"
import {CloudError} from "./KestaCloud"
import {ResultPayload, TreadmillReading} from "./KestaFirestore"
import {KestaLink, LinkStatus} from "./KestaLink"
import {KestaPanelUI, OverviewRow, SendState} from "./KestaPanelUI"
import {
  DEMO_CUE_GRACE,
  DEMO_WORKOUTS,
  DemoWorkout,
  formatClock,
  intervalTitle,
  MachineId,
  nextLineText,
  PLAN_VIEW_AUTO_CLOSE_SEC,
} from "./KestaPlan"
import {KestaPlanUI, PlanRow} from "./KestaPlanUI"
import {CueName, KestaSession, SessionPhase} from "./KestaSession"
import {KestaStations} from "./KestaStations"
import {formatDistance, formatPace, formatSpeed, treadmillReadout, TreadmillReadout} from "./KestaTreadmillConsole"
import {KestaTreadmillScreen} from "./KestaTreadmillScreen"
import {DEMO_PROFILE_AGE_YEARS, estimateHrMaxTanaka, HrStatus} from "./KestaZones"

/** Status words. Always shown with the color, so intensity is never color alone. */
const STATUS_TEXT: Record<HrStatus, string> = {in: "In zone", below: "Push", above: "Ease off"}

/** What the summary's status line says for each save outcome. */
const SAVE_ERROR_TEXT: Record<string, string> = {
  "not-configured": "Saving to Kesta isn't set up on this Lens.",
  offline: "Couldn't reach Kesta. Check the connection, then try again.",
  denied: "Kesta didn't accept this workout. Try again.",
  conflict: "Couldn't save this workout. Try again.",
  failed: "Couldn't save this workout. Try again.",
}

/** Overview label for where the workout came from. */
const SOURCE_LABEL = {demo: "Demo workout", kesta: "From Kesta"}

export interface KestaSnapshot {
  machine: MachineId
  workoutTitle: string
  phase: SessionPhase
  startCountdown: number
  intervalIndex: number
  intervalName: string
  intervalTitle: string
  intervalKind: string
  remainingSeconds: number
  remainingText: string
  hrBpm: number
  hrLabel: string
  hrStatus: HrStatus
  hrStatusText: string
  zoneLowBpm: number
  zoneHighBpm: number
  hrMaxBpm: number
  warningActive: boolean
  nextText: string
  lastCue: string
  cueCounts: Record<CueName, number>
  cueLog: string[]
  planOpen: boolean
  planAutoCloseInSeconds: number
  paused: boolean
  summaryShown: boolean
  intervalsCompleted: number
  intervalsPlanned: number
  totalActiveSeconds: number
  panelView: string
  timeScale: number
  /** Non-null while another station runs a workout. */
  blockedMessage: string | null
  /** Treadmill console readout right now (zeros on other machines). */
  console: TreadmillReadout
  /** The captured treadmill reading, or null. */
  reading: TreadmillReading | null
  sendState: SendState
  sendMessage: string
  /** "demo" (built-in) or "kesta" (sent by the app). */
  workoutSource: string
  linkStatus: LinkStatus
  linkCode: string
  /** True while this station shows the link view. */
  linkViewShown: boolean
}

@component
export class KestaMain extends BaseScriptComponent {
  @ui.label('<span style="color: #60A5FA;">KestaMain – one station\'s workout orchestrator</span>')
  @ui.separator
  @ui.label('<span style="color: #60A5FA;">Station</span>')
  @ui.group_start("Station")
  @input
  @hint("Which machine this station is. Picks its demo workout.")
  @widget(
    new ComboBoxWidget([
      new ComboBoxItem("Bike", "bike"),
      new ComboBoxItem("Cross trainer", "crossTrainer"),
      new ComboBoxItem("Treadmill", "treadmill"),
    ])
  )
  machine: string = "bike"
  @ui.group_end

  @ui.label('<span style="color: #60A5FA;">References</span>')
  @ui.group_start("References")
  @input
  @hint("This station's glance panel (KestaPanelUI)")
  panel: KestaPanelUI

  @input
  @hint("This station's plan view below the panel (KestaPlanUI)")
  plan: KestaPlanUI

  @input
  @hint("Spatial cue sounds from this station's panel (KestaAudioController)")
  audio: KestaAudioController

  @input
  @allowUndefined
  @hint("Treadmill only: the console screen (KestaTreadmillScreen)")
  treadmillScreen: KestaTreadmillScreen
  @ui.group_end

  @ui.separator
  @ui.label('<span style="color: #60A5FA;">Settings</span>')
  @ui.group_start("Settings")
  @input
  @hint("Session clock speed. 1 = real time. Raise it to run the demo faster in preview or tests.")
  @widget(new SliderWidget(1, 30, 1))
  timeScale: number = 1

  @input
  @hint("Print [Kesta:<machine>] lines for phase changes, intervals and cues (useful for tests)")
  logEvents: boolean = true
  @ui.group_end

  private workout: DemoWorkout
  private hrMax: number
  private session: KestaSession
  private planOpen = false
  private planTimer = 0
  private lastPhase: SessionPhase | "" = ""
  private lastIntervalIndex = -2
  private wired = false
  private blockedMessage: string | null = null
  private reading: TreadmillReading | null = null
  private sendState: SendState = "idle"
  private sendMessage = ""
  /** This station shows the link view (over the overview or summary). */
  private showingLink = false

  onAwake(): void {
    this.useWorkout(DEMO_WORKOUTS[this.machine as MachineId] ?? DEMO_WORKOUTS.bike)
    if (!this.panel || !this.plan || !this.audio) {
      print("[Kesta] KestaMain (" + this.machine + "): panel, plan or audio @input is not wired. Check the scene.")
      return
    }
    // The panel and plan view size themselves from their own `machine` input.

    KestaStations.onChange(() => this.renderBlocked())

    // Other components are only awake from OnStart on, so wire them here.
    this.createEvent("OnStartEvent").bind(() => {
      this.wired = true
      this.panel.onStartWorkout.add(() => this.startWorkout())
      this.panel.onPause.add(() => this.pause())
      this.panel.onResume.add(() => this.resume())
      this.panel.onEndWorkout.add(() => this.endWorkout())
      this.panel.onPanelTap.add(() => this.togglePlan())
      this.panel.onCapture.add(() => this.captureTreadmill())
      this.panel.onSend.add(() => {
        this.saveToKesta()
      })
      this.panel.onDone.add(() => this.done())
      this.panel.onLink.add(() => this.openLink())
      this.panel.onLinkNewCode.add(() => {
        KestaLink.requestCode()
      })
      this.panel.onLinkClose.add(() => this.closeLink())
      KestaLink.onChange(() => this.onLinkChange())
      KestaLink.start()
      this.panel.onReady.add(() => this.renderStatic())
      if (this.panel.isReady) this.renderStatic()
      this.plan.setRows(this.planRows(), formatClock(this.session.totalPlanSec))
      this.log(
        "ready workout=" + this.workout.title + " hrMax=" + this.hrMax +
          " zones=" + this.session.zones.map((z) => z.lowBpm + "-" + z.highBpm).join(",") +
          " link=" + KestaLink.current.status
      )
    })
    this.createEvent("UpdateEvent").bind(() => this.onUpdate())
    this.createEvent("OnDestroyEvent").bind(() => KestaStations.release(this.workout.machine))
  }

  // ── Commands (buttons and tests use the same paths) ──────────────────────
  /** Starts this station's workout, unless another station is running one. */
  startWorkout(): boolean {
    if (this.session.phase !== "overview") return false
    if (!KestaStations.claim(this.workout.machine)) {
      this.log("start refused: workout running on " + KestaStations.active)
      return false
    }
    return this.session.start()
  }
  pause(): boolean {
    return this.session.pause()
  }
  resume(): boolean {
    return this.session.resume()
  }
  /** Only works while paused. */
  endWorkout(): boolean {
    return this.session.end()
  }

  /** Open or close the plan view. Only during the session (glance panel). */
  togglePlan(): boolean {
    const phase = this.session.phase
    if (phase !== "running" && phase !== "paused") return false
    this.setPlanOpen(!this.planOpen)
    return true
  }

  /** Treadmill summary: read the console. In the preview the console is simulated, so the source is "demo". */
  captureTreadmill(): boolean {
    if (this.workout.machine !== "treadmill" || this.session.phase !== "summary") return false
    const r = this.consoleReadout()
    this.reading = {source: "demo", speedKmh: r.avgSpeedKmh, paceSecPerKm: r.paceSecPerKm, distanceM: r.distanceM, timeSec: r.timeSec}
    this.panel.setReading(
      formatSpeed(this.reading.speedKmh) + " avg · " + formatPace(this.reading.paceSecPerKm) + " · " +
        formatDistance(this.reading.distanceM) + " · " + formatClock(this.reading.timeSec) + " · " + DEMO_SIGNAL_LABEL
    )
    this.log("captured " + JSON.stringify(this.reading))
    return true
  }

  /**
   * Summary: save the finished workout to the linked Kesta account. Not linked: opens the
   * link view instead (Save then works once linked).
   */
  async saveToKesta(): Promise<boolean> {
    if (this.session.phase !== "summary" || this.sendState === "sending" || this.sendState === "sent") return false
    if (KestaLink.current.status !== "linked") {
      this.openLink()
      return false
    }
    this.setSend("sending", "Saving to Kesta.")
    try {
      await KestaLink.saveResult(this.resultPayload())
      this.setSend("sent", "Saved to Kesta.")
      this.log("saved")
      return true
    } catch (e) {
      const kind = e instanceof CloudError ? e.kind : "failed"
      this.setSend("error", SAVE_ERROR_TEXT[kind] ?? SAVE_ERROR_TEXT.failed)
      this.log("save failed reason=" + kind)
      return false
    }
  }

  /** Show the link view on this station (and a code, unless already linked). */
  openLink(): boolean {
    const phase = this.session.phase
    if (phase !== "overview" && phase !== "summary") return false
    const status = KestaLink.current.status
    if (status === "not-set-up") return false
    this.showingLink = true
    if (status === "unlinked" || status === "expired" || status === "error") KestaLink.requestCode()
    this.render()
    return true
  }

  /** Cancel or Done on the link view: back to the overview or summary. */
  closeLink(): boolean {
    if (!this.showingLink) return false
    if (KestaLink.current.status === "code") KestaLink.cancelCode()
    this.showingLink = false
    this.panel.showView(this.session.phase === "summary" ? "summary" : "overview")
    this.render()
    return true
  }

  /** Summary: back to this station's overview, ready for another workout. */
  done(): boolean {
    if (this.session.phase !== "summary") return false
    this.newSession()
    this.lastPhase = ""
    this.lastIntervalIndex = -2
    this.reading = null
    this.showingLink = false
    this.setSend("idle", "")
    if (this.panel.isReady) this.panel.setReading(null)
    // Pick up a workout the app sent while this one ran.
    const next = KestaLink.workoutFor(this.workout.machine)
    if (next) this.useWorkout(next)
    this.renderStatic()
    return true
  }

  setTimeScale(scale: number): void {
    this.timeScale = Math.max(0, scale)
  }

  /** Step the session clock by `seconds` right now (in 50 ms ticks). Also counts down the plan auto-close. */
  advanceSeconds(seconds: number): void {
    this.session.advance(seconds)
    this.tickPlanTimer(seconds)
  }

  getSnapshot(): KestaSnapshot {
    const s = this.session
    const interval = s.currentInterval
    const zone = s.currentZone
    const running = s.phase === "running" || s.phase === "paused"
    return {
      machine: this.workout.machine,
      workoutTitle: this.workout.title,
      phase: s.phase,
      startCountdown: s.phase === "countdown" ? s.countdownValue : 0,
      intervalIndex: s.intervalIndex,
      intervalName: interval ? interval.name : "",
      intervalTitle: interval ? intervalTitle(s.plan, s.intervalIndex) : "",
      intervalKind: interval ? interval.kind : "",
      remainingSeconds: running ? s.remainingSec : 0,
      remainingText: running ? formatClock(s.remainingSec) : "",
      hrBpm: running ? s.hrBpm : 0,
      hrLabel: DEMO_SIGNAL_LABEL,
      hrStatus: s.hrStatus,
      hrStatusText: STATUS_TEXT[s.hrStatus],
      zoneLowBpm: zone ? zone.lowBpm : 0,
      zoneHighBpm: zone ? zone.highBpm : 0,
      hrMaxBpm: s.hrMaxBpm,
      warningActive: s.warningActive,
      nextText: s.warningActive ? nextLineText(s.plan, s.intervalIndex) : "",
      lastCue: s.lastCue,
      cueCounts: {...s.cueCounts},
      cueLog: s.cueLog.slice(),
      planOpen: this.planOpen,
      planAutoCloseInSeconds: this.planOpen ? this.planTimer : 0,
      paused: s.isPaused,
      summaryShown: s.phase === "summary",
      intervalsCompleted: s.intervalsCompleted,
      intervalsPlanned: s.plan.length,
      totalActiveSeconds: Math.floor(s.activeSec),
      panelView: this.panel ? this.panel.view : "",
      timeScale: this.timeScale,
      blockedMessage: this.blockedMessage,
      console: this.consoleReadout(),
      reading: this.reading ? {...this.reading} : null,
      sendState: this.sendState,
      sendMessage: this.sendMessage,
      workoutSource: this.workout.source ?? "demo",
      linkStatus: KestaLink.current.status,
      linkCode: KestaLink.current.code,
      linkViewShown: this.showingLink,
    }
  }

  // ── Internals ─────────────────────────────────────────────────────────────
  /** Switch this station to a workout (built-in demo, or one the app sent) with a fresh session. */
  private useWorkout(workout: DemoWorkout): void {
    this.workout = workout
    // The app's HRmax (measured or estimated there), else the demo profile's Tanaka estimate.
    this.hrMax = workout.hrMaxBpm ?? estimateHrMaxTanaka(DEMO_PROFILE_AGE_YEARS)
    this.newSession()
  }

  /** Link state or the app's workouts changed: adopt a new workout when idle, refresh the UI. */
  private onLinkChange(): void {
    const s = this.session.phase
    if (s === "overview") {
      const wanted = KestaLink.workoutFor(this.workout.machine) ?? DEMO_WORKOUTS[this.workout.machine]
      if (JSON.stringify(wanted) !== JSON.stringify(this.workout)) {
        this.useWorkout(wanted)
        this.log("workout=" + wanted.title + " source=" + (wanted.source ?? "demo") + " hrMax=" + this.hrMax)
        if (this.wired && this.panel.isReady) this.renderStatic()
      }
    }
    if (this.wired && this.panel.isReady) this.render()
  }

  private newSession(): void {
    this.session = new KestaSession(this.workout.intervals, this.hrMax, DEMO_CUE_GRACE, this.workout.heartRate)
    this.session.onCue((cue) => this.onCue(cue))
    this.session.onChange(() => this.render())
  }

  private onUpdate(): void {
    if (!this.wired) return
    KestaLink.tick()
    // The code's time left counts down on screen.
    if (this.showingLink && this.panel.isReady) this.renderLink()
    const dt = getDeltaTime() * this.timeScale
    this.session.advance(dt)
    this.tickPlanTimer(dt)
  }

  private tickPlanTimer(dt: number): void {
    if (!this.planOpen) return
    this.planTimer -= dt
    if (this.planTimer <= 0) this.setPlanOpen(false)
  }

  private setPlanOpen(open: boolean): void {
    this.planOpen = open
    this.planTimer = open ? PLAN_VIEW_AUTO_CLOSE_SEC : 0
    if (open) {
      this.plan.setProgress(this.session.intervalIndex)
      this.plan.show()
    } else {
      this.plan.hide()
    }
    this.log("plan " + (open ? "open" : "closed"))
  }

  private onCue(cue: CueName): void {
    if (this.wired) this.audio.play(cue)
    const s = this.session
    this.log("cue=" + cue + " interval=" + s.intervalIndex + " remaining=" + s.remainingSec + " hr=" + s.hrBpm)
  }

  private consoleReadout(): TreadmillReadout {
    const s = this.session
    if (this.workout.machine !== "treadmill") return treadmillReadout(s.plan, -1, 0, false)
    return treadmillReadout(s.plan, s.intervalIndex, s.intervalElapsedSec, s.phase === "running")
  }

  private resultPayload(): ResultPayload {
    const s = this.session
    const payload: ResultPayload = {
      session: {
        machine: this.workout.machine,
        workout: this.workout.title,
        workoutSource: this.workout.source ?? "demo",
        activeSeconds: Math.floor(s.activeSec),
        intervalsCompleted: s.intervalsCompleted,
        intervalsPlanned: s.plan.length,
        completed: s.completedAll,
        heartRateSource: "demo",
      },
    }
    if (this.reading) payload.treadmill = {...this.reading}
    return payload
  }

  private setSend(state: SendState, message: string): void {
    this.sendState = state
    this.sendMessage = message
    if (this.wired && this.panel.isReady) this.panel.setSendState(state, message, KestaLink.current.status === "linked")
  }

  /** One-time content: the overview list and title. */
  private renderStatic(): void {
    this.panel.setOverview(
      this.workout.title,
      SOURCE_LABEL[this.workout.source ?? "demo"],
      this.overviewRows(),
      formatClock(this.session.totalPlanSec)
    )
    this.plan.setRows(this.planRows(), formatClock(this.session.totalPlanSec))
    this.renderBlocked()
    this.render()
  }

  /** Another station running: say where, and make Start unavailable here. */
  private renderBlocked(): void {
    const active = KestaStations.active
    const blocked = active !== null && active !== this.workout.machine
    this.blockedMessage = blocked ? "Workout in progress on the " + DEMO_WORKOUTS[active as MachineId].machineName + "." : null
    if (this.panel && this.panel.isReady) this.panel.setStartBlocked(this.blockedMessage)
  }

  private render(): void {
    if (!this.wired || !this.panel.isReady) return
    this.renderLinkButton()
    if (this.showingLink) {
      this.renderLink()
      this.panel.showView("link")
      return
    }
    const s = this.session
    if (s.phase !== this.lastPhase) {
      this.log("phase=" + s.phase)
      this.lastPhase = s.phase
      if (s.phase === "summary") KestaStations.release(this.workout.machine)
    }
    switch (s.phase) {
      case "overview":
        this.panel.showView("overview")
        break
      case "countdown":
        this.panel.setStartCountdown(s.countdownValue, "First: " + s.plan[0].name + " " + formatClock(s.plan[0].durationSec))
        this.panel.showView("countdown")
        break
      case "running":
      case "paused":
        this.renderGlance()
        break
      case "summary":
        if (this.planOpen) this.setPlanOpen(false)
        this.panel.setSummary(
          s.completedAll ? "Session complete" : "Session ended",
          s.intervalsCompleted + " of " + s.plan.length + " intervals",
          "Total time " + formatClock(Math.floor(s.activeSec))
        )
        this.panel.setSendState(this.sendState, this.sendMessage, KestaLink.current.status === "linked")
        this.panel.showView("summary")
        break
    }
    this.renderConsole()
  }

  /** The overview's Link Kesta button, from the shared link state. */
  private renderLinkButton(): void {
    const st = KestaLink.current.status
    if (st === "linked") this.panel.setLinkButton("Linked to Kesta", true)
    else if (st === "not-set-up") this.panel.setLinkButton("Linking isn't set up", true)
    else if (st === "checking") this.panel.setLinkButton("Link Kesta", true)
    else this.panel.setLinkButton("Link Kesta", false)
  }

  /** The link view's code and status line. */
  private renderLink(): void {
    const st = KestaLink.current
    switch (st.status) {
      case "code":
        this.panel.setLinkView(st.code, "Waiting for Kesta · " + formatClock(Math.ceil(st.codeSecondsLeft)) + " left", false, "Cancel")
        break
      case "linked":
        this.panel.setLinkView("", "Linked to Kesta. Your workouts from Kesta show here.", false, "Done")
        break
      case "expired":
        this.panel.setLinkView("", "This code expired. Get a new one.", true, "Cancel")
        break
      case "error":
      case "not-set-up":
        this.panel.setLinkView("", st.message, st.status === "error", "Cancel")
        break
      default:
        this.panel.setLinkView("", "Getting a code.", false, "Cancel")
    }
  }

  private renderConsole(): void {
    if (!this.treadmillScreen) return
    const s = this.session
    const state = s.phase === "summary" ? "finished" : s.phase === "paused" ? "paused" : s.phase === "running" ? "running" : "ready"
    this.treadmillScreen.show(this.consoleReadout(), state)
  }

  private renderGlance(): void {
    const s = this.session
    const interval = s.currentInterval
    const zone = s.currentZone
    if (!interval || !zone) return
    if (s.intervalIndex !== this.lastIntervalIndex) {
      this.lastIntervalIndex = s.intervalIndex
      this.log("interval=" + s.intervalIndex + " " + interval.name + " zone=" + zone.lowBpm + "-" + zone.highBpm)
      if (this.planOpen) this.plan.setProgress(s.intervalIndex)
    }
    this.panel.setInterval(intervalTitle(s.plan, s.intervalIndex), interval.kind)
    this.panel.setCountdown(formatClock(s.remainingSec))
    this.panel.setWarning(s.warningActive, nextLineText(s.plan, s.intervalIndex), !s.isPaused)
    this.panel.setHeartRate(s.hrBpm, s.hrStatus, STATUS_TEXT[s.hrStatus], "Target " + zone.lowBpm + "–" + zone.highBpm)
    this.panel.setPaused(s.isPaused)
    this.panel.showView("glance")
  }

  private overviewRows(): OverviewRow[] {
    return this.workout.intervals.map((i) => ({name: i.name, durationText: formatClock(i.durationSec), kind: i.kind}))
  }

  private planRows(): PlanRow[] {
    return this.workout.intervals.map((i) => ({name: i.name, durationText: formatClock(i.durationSec), kind: i.kind}))
  }

  private log(message: string): void {
    if (this.logEvents) print("[Kesta:" + this.workout.machine + "] " + message)
  }
}
