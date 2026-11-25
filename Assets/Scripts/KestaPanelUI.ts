/**
 * KestaPanelUI: the movable glance panel above the handlebars (UIKit Frame).
 *
 * Owns: four views in one Frame, shown one at a time in the same spot:
 *   overview  – the session list, total time and a big Start workout button
 *   countdown – the 3, 2, 1 before the warm-up
 *   glance    – interval + state, big m:ss countdown, "Next:" line, DEMO heart
 *               rate section (green / amber Push / coral Ease off), Pause or
 *               Resume + End workout
 *   summary   – intervals completed, total time, a self-drawing check and a burst
 * Talks to KestaMain only through public setters (Main → UI) and Event emitters
 * (UI → Main). The panel can be grabbed and dragged (Frame translation). A pinch
 * on the panel body (not on a button) emits onPanelTap.
 * Must not: hold session state or decide anything. It renders what it is told.
 *
 * Runtime object names are stable ("Kesta…") so LEAF tests can find them.
 * Size note (~500 lines): the four views share one Frame, one visibility rule and
 * one public API, so they stay together. Layout helpers live in KestaUILayout and
 * the summary animation in KestaSummaryCelebration.
 */

import {Interactable} from "InteractionKit.lspkg/Components/Interaction/Interactable/Interactable"
import {InteractorEvent} from "InteractionKit.lspkg/Core/Interactor/InteractorEvent"
import Event, {PublicApi} from "InteractionKit.lspkg/Utils/Event"
import {Button} from "UIKit.lspkg/Scripts/Components/Button/Button"
import {Frame} from "UIKit.lspkg/Scripts/Components/Frame/Frame"
import {FlexAlign, FlexDirection, FlexJustify} from "UIKit.lspkg/Scripts/Components/Layout2D/Flex/FlexTypes"
import {RoundedRectangle, RoundedRectBlendMode} from "UIKit.lspkg/Scripts/Visuals/RoundedRectangle/RoundedRectangle"

import {KestaSummaryCelebration} from "./KestaSummaryCelebration"
import {
  applyTextRole,
  container,
  DIM,
  flexItem,
  flexOn,
  GLANCE_INNER_H,
  icon,
  item,
  LAYOUT_Z,
  LIST_ROW_H,
  listRow,
  obj,
  PANEL_INNER_W,
  rawText,
  rect,
  register,
  roleSize,
  text,
  WHITE,
} from "./KestaUILayout"
import {DEMO_WORKOUTS, MachineId} from "./KestaPlan"
import {HrStatus} from "./KestaZones"

const ICON_PLAY = requireAsset("../Icons/play_arrow.png") as Texture
const ICON_PAUSE = requireAsset("../Icons/pause_circle.png") as Texture
const ICON_HEART = requireAsset("../Icons/favorite.png") as Texture

// ── Layout (cm). Content area 21.6 × 11.6 inside the Frame's grab band; the overview is taller. ──
const W = PANEL_INNER_W
const GLANCE_H = GLANCE_INNER_H
// Glance: top block (interval, countdown, status | Pause), then the heart rate card.
const TOP_H = 7.0
const CONTROL_W = 7.0
const TOP_GAP = 0.8
const SECTION_GAP = 0.6
const HR_H = GLANCE_H - TOP_H - SECTION_GAP
const PAUSED_BUTTON_GAP = 0.4
// Resume takes the top of the column, over the middle of where Pause was, so a second pinch
// in the same spot resumes; End workout is the smaller target below it.
const RESUME_H = 4.4
const END_H = TOP_H - PAUSED_BUTTON_GAP - RESUME_H
/**
 * Pause and Resume + End workout swap in one spot. For this long after a swap, pinches on them
 * are ignored, so the pinch that paused can't also land on End workout (or Resume).
 */
export const CONTROL_SWAP_GUARD_SEC = 0.6
// Overview: header, list, hint, Start. The list has one row per interval of the station's workout.
const START_H = 4.4
const LINK_BUTTON_H = 3.2
/** The overview lists at most this many rows; longer workouts end with "and N more". */
const MAX_OVERVIEW_ROWS = 8
const overviewHeight = (rows: number) =>
  2.0 + 1.4 + 0.9 + rows * LIST_ROW_H + 0.9 + 1.3 + 0.5 + START_H + 0.5 + LINK_BUTTON_H
// Link view: title, code, instruction, status, buttons.
const LINK_VIEW_H = 2.0 + 0.6 + 3.6 + 0.4 + 1.4 + 1.3 + 0.8 + 3.8
// Summary: badge + stats, [treadmill reading], action buttons, send status.
const SUMMARY_TOP_H = 7.0
const SUMMARY_READING_H = 1.5
const SUMMARY_ACTION_H = 3.6
const SUMMARY_STATUS_H = 1.3
const SUMMARY_GAP = 0.5
const summaryHeight = (capture: boolean) =>
  SUMMARY_TOP_H + SUMMARY_GAP + (capture ? SUMMARY_READING_H + SUMMARY_GAP : 0) + SUMMARY_ACTION_H + SUMMARY_GAP + SUMMARY_STATUS_H
const CONTENT_Z = 0.6
const BUTTON_FACE_Z = 0.08
const TAP_MOVE_TOLERANCE_CM = 1.5
const HIDE_FALLBACK_SEC = 0.6
/** Overview hint when this station can start. */
const START_HINT = "Drag the panel to place it, then pinch Start."
/** Countdown color while paused: dimmed so a frozen clock reads as paused at a glance. */
const PAUSED_COUNTDOWN = new vec4(1, 1, 1, 0.55)

export type PanelView = "overview" | "countdown" | "glance" | "summary" | "link"
const ALL_VIEWS: PanelView[] = ["overview", "countdown", "glance", "summary", "link"]
export type SendState = "idle" | "sending" | "sent" | "error"
export type IntervalKindName = "warmup" | "work" | "rest" | "cooldown"

export interface OverviewRow {
  name: string
  durationText: string
  kind: IntervalKindName
}

@component
export class KestaPanelUI extends BaseScriptComponent {
  @ui.label('<span style="color: #60A5FA;">KestaPanelUI – glance panel above the handlebars</span>')
  @ui.separator
  @ui.label('<span style="color: #60A5FA;">Settings</span>')
  @ui.group_start("Settings")
  @input
  @hint("Which machine this panel belongs to. Sizes the overview and summary for its workout.")
  @widget(
    new ComboBoxWidget([
      new ComboBoxItem("Bike", "bike"),
      new ComboBoxItem("Cross trainer", "crossTrainer"),
      new ComboBoxItem("Treadmill", "treadmill"),
    ])
  )
  machine: string = "bike"

  @input("vec4", "{1.0,0.56,0.78,1}")
  @hint("Interval label color for work intervals")
  @widget(new ColorWidget())
  workColor: vec4

  @input("vec4", "{0.55,0.82,1.0,1}")
  @hint("Interval label color for rest intervals")
  @widget(new ColorWidget())
  restColor: vec4

  @input("vec4", "{0.62,0.96,0.88,1}")
  @hint("Interval label color for warm-up and cool-down")
  @widget(new ColorWidget())
  easyColor: vec4

  @input("vec4", "{0.16,0.62,0.34,1}")
  @hint("Heart rate section color when in the target zone")
  @widget(new ColorWidget())
  inZoneColor: vec4

  @input("vec4", "{0.78,0.52,0.06,1}")
  @hint("Heart rate section color when below the zone (Push)")
  @widget(new ColorWidget())
  belowZoneColor: vec4

  @input("vec4", "{0.86,0.36,0.30,1}")
  @hint("Heart rate section color when above the zone (Ease off)")
  @widget(new ColorWidget())
  aboveZoneColor: vec4
  @ui.group_end

  // ── Events (UI → Main) ──
  private _onStartWorkout = new Event<void>()
  private _onPause = new Event<void>()
  private _onResume = new Event<void>()
  private _onEndWorkout = new Event<void>()
  private _onPanelTap = new Event<void>()
  private _onCapture = new Event<void>()
  private _onSend = new Event<void>()
  private _onDone = new Event<void>()
  private _onLink = new Event<void>()
  private _onLinkNewCode = new Event<void>()
  private _onLinkClose = new Event<void>()
  /** Link Kesta (overview, or the summary while not linked). */
  get onLink(): PublicApi<void> {
    return this._onLink.publicApi()
  }
  /** Link view: Get a new code. */
  get onLinkNewCode(): PublicApi<void> {
    return this._onLinkNewCode.publicApi()
  }
  /** Link view: Cancel or Done. */
  get onLinkClose(): PublicApi<void> {
    return this._onLinkClose.publicApi()
  }
  private _onReady = new Event<void>()
  /** Summary: Capture screen (treadmill only). */
  get onCapture(): PublicApi<void> {
    return this._onCapture.publicApi()
  }
  /** Summary: Send to Kesta. */
  get onSend(): PublicApi<void> {
    return this._onSend.publicApi()
  }
  /** Summary: Done (back to this station's overview). */
  get onDone(): PublicApi<void> {
    return this._onDone.publicApi()
  }
  get onStartWorkout(): PublicApi<void> {
    return this._onStartWorkout.publicApi()
  }
  get onPause(): PublicApi<void> {
    return this._onPause.publicApi()
  }
  get onResume(): PublicApi<void> {
    return this._onResume.publicApi()
  }
  get onEndWorkout(): PublicApi<void> {
    return this._onEndWorkout.publicApi()
  }
  /** A pinch on the panel body (outside the buttons) that did not drag it. */
  get onPanelTap(): PublicApi<void> {
    return this._onPanelTap.publicApi()
  }
  /** Fires once the Frame and all views exist. */
  get onReady(): PublicApi<void> {
    return this._onReady.publicApi()
  }

  // ── Built references ──
  private frame: Frame
  private built = false
  private views: Partial<Record<PanelView, SceneObject>> = {}
  private viewLaidOut: Partial<Record<PanelView, boolean>> = {}
  private currentView: PanelView = "overview"
  private viewApplied = false

  /** Rows in the overview list (the station's interval count). */
  private rowCount = 6
  /** Whether the summary has Capture screen and the treadmill reading line. */
  private hasCapture = false
  private host: SceneObject
  private overviewTitle: Text
  private linkCode: Text
  private linkStatus: Text
  /** Re-applied after the overview is rebuilt for a different row count. */
  private blockedMessage: string | null = null
  private linkButtonLabel = "Link Kesta"
  private linkButtonInactive = false
  private overviewTotal: Text
  private overviewHint: Text
  private startButton: Button
  private overviewRows: Array<{bar: RoundedRectangle; name: Text; dur: Text}> = []
  private buttonLabels: Record<string, Text> = {}
  private buttons: Record<string, Button> = {}
  private summaryReading: Text
  private summaryStatus: Text
  private countdownNumber: Text
  private countdownFirst: Text
  private intervalLabel: Text
  private countdownText: Text
  private nextLine: Text
  private pauseSlot: SceneObject
  private pausedSlot: SceneObject
  private pausedSlotLaidOut = false
  private hrBackground: RoundedRectangle
  private hrValue: Text
  private hrStatus: Text
  private hrTarget: Text
  private summaryTitle: Text
  private summaryIntervals: Text
  private summaryTotal: Text
  private summaryBadge: SceneObject
  private celebration: KestaSummaryCelebration

  // ── Pending/presented state (applied once built) ──
  private paused = false
  /** When Pause and Resume + End last swapped (getTime()). */
  private controlsSwappedAt = -1e9
  /** "Next: …" while the 5-second warning is active, else "". */
  private nextText = ""
  private pulsing = false
  private pulseTime = 0
  private pressActive = false
  private pressStart = vec3.zero()
  /** Furthest the panel has moved (cm) since the current pinch began. */
  private pressMaxMoved = 0

  onAwake(): void {
    // Size for this station's workout. Read here, not pushed by KestaMain: other
    // components can't be called before they are awake.
    const workout = DEMO_WORKOUTS[this.machine as MachineId] ?? DEMO_WORKOUTS.bike
    this.rowCount = Math.min(MAX_OVERVIEW_ROWS, workout.intervals.length)
    this.hasCapture = workout.machine === "treadmill"
    this.sceneObject.createComponent("Component.Canvas")
    this.frame = this.sceneObject.createComponent(Frame.getTypeName()) as Frame
    this.frame.autoShowHide = false
    this.frame.autoScaleContent = false
    this.frame.allowScaling = false
    this.frame.useFocusFrame = false
    this.frame.onInitialized.add(() => this.build())
    this.createEvent("UpdateEvent").bind(() => this.onUpdate())
  }

  // ── Public API (Main → UI) ────────────────────────────────────────────────
  get isReady(): boolean {
    return this.built
  }
  get view(): PanelView {
    return this.currentView
  }

  showView(view: PanelView): void {
    const changed = view !== this.currentView || !this.viewApplied
    this.currentView = view
    if (!this.built || !changed) return
    this.viewApplied = true
    const h =
      view === "overview"
        ? overviewHeight(this.rowCount)
        : view === "summary"
          ? summaryHeight(this.hasCapture)
          : view === "link"
            ? LINK_VIEW_H
            : GLANCE_H
    this.frame.innerSize = new vec2(W, h)
    this.applyVisibility()
    if (view === "summary" && this.celebration) this.celebration.start()
  }

  /**
   * The workout on the overview. sourceLabel is "Demo workout" or "From Kesta". Rebuilds the
   * list when the row count changes (a workout from the app can have up to 40 intervals; the
   * list shows 8 at most, ending with "and N more").
   */
  setOverview(title: string, sourceLabel: string, rows: OverviewRow[], totalText: string): void {
    if (!this.built) return
    const shown = rows.length > MAX_OVERVIEW_ROWS ? MAX_OVERVIEW_ROWS : rows.length
    if (shown !== this.rowCount) this.rebuildOverview(shown)
    this.overviewTitle.text = title
    this.overviewTotal.text = sourceLabel + " · " + rows.length + " intervals · " + totalText + " total"
    const more = rows.length - shown + 1
    for (let i = 0; i < this.overviewRows.length; i++) {
      const cells = this.overviewRows[i]
      const isMore = rows.length > MAX_OVERVIEW_ROWS && i === shown - 1
      const r = rows[i]
      cells.name.text = isMore ? "and " + more + " more" : r ? r.name : ""
      cells.name.textFill.color = isMore ? DIM : WHITE
      cells.dur.text = isMore || !r ? "" : r.durationText
      cells.bar.getSceneObject().enabled = !isMore && !!r
      if (r && !isMore) cells.bar.backgroundColor = this.kindColor(r.kind)
    }
  }

  /** Link Kesta button on the overview: label and availability (e.g. "Linked to Kesta", inactive). */
  setLinkButton(label: string, inactive: boolean): void {
    this.linkButtonLabel = label
    this.linkButtonInactive = inactive
    if (!this.built) return
    this.setButtonLabel("KestaLinkButton", label)
    this.setButtonInactive("KestaLinkButton", inactive)
  }

  /** The link view: code (empty hides it), status line, whether New code works, and Cancel/Done. */
  setLinkView(code: string, status: string, canNewCode: boolean, closeLabel: string): void {
    if (!this.built) return
    this.linkCode.text = code ? code.slice(0, 3) + " " + code.slice(3) : "------"
    this.linkCode.textFill.color = code ? WHITE : new vec4(1, 1, 1, 0.3)
    this.linkStatus.text = status
    this.setButtonInactive("KestaLinkNewCodeButton", !canNewCode)
    this.setButtonLabel("KestaLinkCloseButton", closeLabel)
  }

  setStartCountdown(value: number, firstText: string): void {
    if (!this.built) return
    this.countdownNumber.text = "" + value
    this.countdownFirst.text = firstText
  }

  setInterval(title: string, kind: IntervalKindName): void {
    if (!this.built) return
    this.intervalLabel.text = title
    this.intervalLabel.textFill.color = this.kindColor(kind)
  }

  setCountdown(text: string): void {
    if (!this.built) return
    this.countdownText.text = text
  }

  /** The last 5 seconds: pulse the countdown (unless paused) and show "Next: …". */
  setWarning(active: boolean, nextText: string, animate: boolean = true): void {
    if (!this.built) return
    this.nextText = active ? nextText : ""
    const pulse = active && animate
    if (pulse && !this.pulsing) this.pulseTime = 0
    this.pulsing = pulse
    if (!pulse) {
      applyTextRole(this.countdownText, "Countdown")
      this.countdownText.textFill.color = WHITE
    }
    this.applyStatusLine()
  }

  /** DEMO heart rate. Status text is always shown, so color is never the only signal. */
  setHeartRate(bpm: number, status: HrStatus, statusText: string, targetText: string): void {
    if (!this.built) return
    this.hrValue.text = bpm > 0 ? "" + bpm : "--"
    this.hrStatus.text = statusText
    this.hrTarget.text = targetText
    this.hrBackground.backgroundColor =
      status === "in" ? this.inZoneColor : status === "below" ? this.belowZoneColor : this.aboveZoneColor
  }

  /** Paused: Pause hides, Resume and End workout show, the countdown dims and "Paused" shows. */
  setPaused(paused: boolean): void {
    if (paused !== this.paused) this.controlsSwappedAt = getTime()
    this.paused = paused
    if (!this.built) return
    this.applyPausedSlots()
    this.applyStatusLine()
  }

  setSummary(title: string, intervalsText: string, totalText: string): void {
    if (!this.built) return
    this.summaryTitle.text = title
    this.summaryIntervals.text = intervalsText
    this.summaryTotal.text = totalText
  }

  /**
   * Another station is running a workout: show where, and make Start unavailable.
   * Null restores the normal hint and Start.
   */
  setStartBlocked(message: string | null): void {
    this.blockedMessage = message
    if (!this.built) return
    this.overviewHint.text = message ?? START_HINT
    this.overviewHint.textFill.color = message ? WHITE : DIM
    this.setButtonInactive("KestaStartButton", message !== null)
  }

  /** The captured treadmill reading on the summary (null hides it). */
  setReading(text: string | null): void {
    if (!this.built || !this.summaryReading) return
    this.summaryReading.text = text ?? ""
    this.setButtonLabel("KestaCaptureButton", text ? "Capture again" : "Capture screen")
  }

  /**
   * Save to Kesta progress: the button label and the status line under the buttons.
   * While not linked, the button reads "Link Kesta" (it opens the link view).
   */
  setSendState(state: SendState, message: string, linked: boolean): void {
    if (!this.built) return
    this.summaryStatus.text = message
    this.summaryStatus.textFill.color = state === "error" ? WHITE : DIM
    const label = !linked
      ? "Link Kesta"
      : state === "sending"
        ? "Saving"
        : state === "sent"
          ? "Saved"
          : state === "error"
            ? "Try again"
            : "Save to Kesta"
    this.setButtonLabel("KestaSendButton", label)
    this.setButtonInactive("KestaSendButton", linked && (state === "sending" || state === "sent"))
  }

  private setButtonLabel(name: string, label: string): void {
    const t = this.buttonLabels[name]
    if (t) t.text = label
  }

  private setButtonInactive(name: string, inactive: boolean): void {
    const b = this.buttons[name]
    if (b) b.inactive = inactive
    const t = this.buttonLabels[name]
    if (t) t.textFill.color = inactive ? new vec4(1, 1, 1, 0.45) : WHITE
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  private build(): void {
    // The Frame keeps UIKit's theme margin (FRAME_MARGIN documents it for layout math).
    // Setting it from code after init made LEAF's simulated drags end early.
    this.frame.innerSize = new vec2(W, overviewHeight(this.rowCount))
    this.frame.padding = new vec2(0, 0)
    const host = this.frame.contentTransform.getSceneObject()
    this.host = host

    this.views.overview = this.buildOverview(host)
    this.views.link = this.buildLink(host)
    this.views.countdown = this.buildCountdown(host)
    this.views.glance = this.buildGlance(host)
    this.views.summary = this.buildSummary(host)

    this.hookPanelTap()
    this.built = true

    // Views start enabled so their FlexLayouts lay out; inactive ones hide after.
    const fallback = this.createEvent("DelayedCallbackEvent") as DelayedCallbackEvent
    fallback.bind(() => {
      for (const v of ALL_VIEWS) this.viewLaidOut[v] = true
      this.pausedSlotLaidOut = true
      this.applyVisibility()
      this.applyPausedSlots()
    })
    fallback.reset(HIDE_FALLBACK_SEC)

    this.showView(this.currentView)
    this._onReady.invoke()
  }

  private buildOverview(host: SceneObject): SceneObject {
    const n = this.rowCount
    const root = this.viewRoot(host, "KestaOverviewView", "overview", overviewHeight(n), 0)
    this.overviewTitle = text(root, "KestaOverviewTitle", "Interval session", "Headline1", W, 2.0, "left", WHITE)
    this.overviewTotal = text(root, "KestaOverviewTotal", "6 intervals · 5:00 total", "Body", W, 1.4, "left", DIM)
    item(root, "KestaOverviewGapTop", W, 0.9)
    const list = container(root, "KestaOverviewList", FlexDirection.Column, W, n * LIST_ROW_H, {})
    for (let i = 0; i < n; i++) {
      const r = listRow(list, "KestaOverview", i, W, 0, i < n - 1)
      this.overviewRows.push({bar: r.bar, name: r.name, dur: r.dur})
    }
    item(root, "KestaOverviewGapBottom", W, 0.9)
    this.overviewHint = text(root, "KestaOverviewHint", START_HINT, "Caption", W, 1.3, "center", DIM)
    item(root, "KestaOverviewGapButton", W, 0.5)
    this.startButton = this.button(root, "KestaStartButton", "Start workout", ICON_PLAY, W, START_H, "Primary", false, () =>
      this._onStartWorkout.invoke()
    )
    item(root, "KestaOverviewGapLink", W, 0.5)
    this.button(root, "KestaLinkButton", "Link Kesta", null, W, LINK_BUTTON_H, "Secondary", false, () => this._onLink.invoke())
    return root
  }

  /** Rebuild the overview for a different row count (FlexLayout items can't be re-counted in place). */
  private rebuildOverview(rows: number): void {
    const wasCurrent = this.currentView === "overview"
    if (this.views.overview) this.views.overview.destroy()
    this.rowCount = Math.max(1, rows)
    this.overviewRows = []
    this.viewLaidOut.overview = false
    this.views.overview = this.buildOverview(this.host)
    // Restore the state the old overview showed.
    this.setStartBlocked(this.blockedMessage)
    this.setLinkButton(this.linkButtonLabel, this.linkButtonInactive)
    if (wasCurrent) {
      this.viewApplied = false
      this.showView("overview")
    } else {
      this.applyVisibility()
    }
  }

  private buildLink(host: SceneObject): SceneObject {
    const root = this.viewRoot(host, "KestaLinkView", "link", LINK_VIEW_H, 0)
    text(root, "KestaLinkTitle", "Link Kesta", "Headline1", W, 2.0, "left", WHITE)
    item(root, "KestaLinkGapTop", W, 0.6)
    this.linkCode = text(root, "KestaLinkCode", "------", "Title1", W, 3.6, "center", WHITE)
    item(root, "KestaLinkGapCode", W, 0.4)
    text(root, "KestaLinkInstruction", "In Kesta: Settings → Link glasses.", "Body", W, 1.4, "center", WHITE)
    this.linkStatus = text(root, "KestaLinkStatus", "", "Caption", W, 1.3, "center", DIM)
    item(root, "KestaLinkGapButtons", W, 0.8)
    const actions = container(root, "KestaLinkActions", FlexDirection.Row, W, 3.8, {gap: 0.6, align: FlexAlign.Center})
    const bw = (W - 0.6) / 2
    this.button(actions, "KestaLinkNewCodeButton", "New code", null, bw, 3.8, "Secondary", false, () =>
      this._onLinkNewCode.invoke()
    )
    this.button(actions, "KestaLinkCloseButton", "Cancel", null, bw, 3.8, "Primary", false, () => this._onLinkClose.invoke())
    return root
  }

  private buildCountdown(host: SceneObject): SceneObject {
    const root = this.viewRoot(host, "KestaCountdownView", "countdown", GLANCE_H, 0)
    text(root, "KestaCountdownCaption", "Starting in", "Body", W, 1.4, "center", DIM)
    this.countdownNumber = text(root, "KestaStartCountdownNumber", "3", "StartCountdown", W, 6.6, "center", WHITE)
    this.countdownFirst = text(root, "KestaCountdownFirst", "First: Warm-up 0:30", "Body", W, 1.4, "center", DIM)
    return root
  }

  private buildGlance(host: SceneObject): SceneObject {
    const root = this.viewRoot(host, "KestaGlanceView", "glance", GLANCE_H, SECTION_GAP)

    // Top block: interval and countdown on the left, the big Pause control on the right.
    // Both columns share the same top and bottom edges.
    const top = container(root, "KestaGlanceTop", FlexDirection.Row, W, TOP_H, {gap: TOP_GAP, align: FlexAlign.Start})
    const leftW = W - TOP_GAP - CONTROL_W
    const left = container(top, "KestaGlanceLeft", FlexDirection.Column, leftW, TOP_H, {justify: FlexJustify.Start})
    this.intervalLabel = text(left, "KestaIntervalLabel", "Warm-up", "Headline1", leftW, 1.5, "left", this.easyColor)
    this.countdownText = text(left, "KestaCountdownText", "0:30", "Countdown", leftW, 4.4, "left", WHITE)
    this.nextLine = text(left, "KestaNextLine", "", "Body", leftW, 1.1, "left", WHITE)

    // Pause, or Resume + End workout. Two self-contained slots in the same spot.
    const controls = item(top, "KestaControls", CONTROL_W, TOP_H)
    this.pauseSlot = this.slot(controls, "KestaPauseSlot", CONTROL_W, TOP_H, 0)
    this.button(this.pauseSlot, "KestaPauseButton", "Pause", ICON_PAUSE, CONTROL_W, TOP_H, "Primary", true, () => {
      if (this.controlsSettled()) this._onPause.invoke()
    })
    this.pausedSlot = this.slot(controls, "KestaPausedSlot", CONTROL_W, TOP_H, PAUSED_BUTTON_GAP)
    // Resume keeps the play icon (it has the room); "End workout" is text-only and styled apart.
    this.button(this.pausedSlot, "KestaResumeButton", "Resume", ICON_PLAY, CONTROL_W, RESUME_H, "Primary", true, () => {
      if (this.controlsSettled()) this._onResume.invoke()
    })
    this.button(this.pausedSlot, "KestaEndButton", "End workout", null, CONTROL_W, END_H, "Secondary", false, () => {
      if (this.controlsSettled()) this._onEndWorkout.invoke()
    })

    // Heart rate card: [heart] [value] [bpm / DEMO] ······ [status / target]
    const hr = item(root, "KestaHeartRateSection", W, HR_H)
    this.hrBackground = rect(hr, "KestaHeartRateBackground", W, HR_H, this.inZoneColor, 1.0)
    const row = obj(hr, "KestaHeartRateRow", new vec3(0, 0, 0.12))
    flexOn(row, FlexDirection.Row, W, HR_H, {padX: 1.1, align: FlexAlign.Center})
    icon(row, "KestaHeartIcon", ICON_HEART, 1.7)
    item(row, "KestaHeartGap", 0.7, 1)
    this.hrValue = text(row, "KestaHeartRateValue", "--", "HeadlineXL", 2.7, 2.6, "left", WHITE)
    item(row, "KestaHeartValueGap", 0.3, 1)
    const unit = container(row, "KestaHeartRateUnit", FlexDirection.Column, 3.0, 2.8, {
      gap: 0.2,
      justify: FlexJustify.Center,
      align: FlexAlign.Start,
    })
    text(unit, "KestaHeartRateBpm", "bpm", "Caption", 3.0, 1.2, "left", WHITE)
    const tag = item(unit, "KestaDemoTagChip", 2.9, 1.15)
    // Outlined chip: a light border and faint fill read on any card color and on the additive display.
    const chip = rect(tag, "KestaDemoTagBackground", 2.9, 1.15, new vec4(1, 1, 1, 1), 0.575)
    chip.blendMode = RoundedRectBlendMode.Normal
    chip.opacity = 0.22
    const tagText = rawText(tag, "KestaDemoTag", "DEMO", "Caption", 2.9, 1.15, "center", WHITE)
    tagText.getSceneObject().getTransform().setLocalPosition(new vec3(0, 0, 0.1))
    item(row, "KestaHeartRateSpacer", 0.1, 1, 1)
    const status = container(row, "KestaHeartRateStatusColumn", FlexDirection.Column, 7.6, 3.2, {
      gap: 0.1,
      justify: FlexJustify.Center,
      align: FlexAlign.End,
    })
    this.hrStatus = text(status, "KestaHeartRateStatus", "In zone", "Headline1", 7.6, 1.9, "right", WHITE)
    this.hrTarget = text(status, "KestaHeartRateTarget", "Target --", "Caption", 7.6, 1.2, "right", WHITE)
    return root
  }

  private buildSummary(host: SceneObject): SceneObject {
    const root = this.viewRoot(host, "KestaSummaryView", "summary", summaryHeight(this.hasCapture), SUMMARY_GAP)
    const badgeW = 6.6
    const gap = 1.2
    const colW = W - badgeW - gap - 1.0
    const row = container(root, "KestaSummaryRow", FlexDirection.Row, W, SUMMARY_TOP_H, {
      gap,
      align: FlexAlign.Center,
      justify: FlexJustify.Center,
    })
    this.summaryBadge = item(row, "KestaSummaryBadge", badgeW, badgeW)
    this.celebration = new KestaSummaryCelebration(this.summaryBadge, new vec4(0.2, 0.72, 0.42, 1))
    const col = container(row, "KestaSummaryText", FlexDirection.Column, colW, SUMMARY_TOP_H, {justify: FlexJustify.Center})
    this.summaryTitle = text(col, "KestaSummaryTitle", "Session complete", "Headline1", colW, 2.1, "left", WHITE)
    item(col, "KestaSummaryGapTop", colW, 0.3)
    this.summaryIntervals = text(col, "KestaSummaryIntervals", "6 of 6 intervals", "Body", colW, 1.5, "left", WHITE)
    this.summaryTotal = text(col, "KestaSummaryTotal", "Total time 5:00", "Body", colW, 1.5, "left", WHITE)
    item(col, "KestaSummaryGapNote", colW, 0.4)
    text(col, "KestaSummaryNote", "Heart rate was DEMO data.", "Caption", colW, 1.2, "left", DIM)

    // Treadmill only: the captured console reading (empty until captured).
    if (this.hasCapture) {
      this.summaryReading = text(root, "KestaSummaryReading", "", "Body", W, SUMMARY_READING_H, "left", WHITE)
    }

    // Actions: [Capture screen] Send to Kesta | Done
    const actions = container(root, "KestaSummaryActions", FlexDirection.Row, W, SUMMARY_ACTION_H, {
      gap: 0.6,
      align: FlexAlign.Center,
    })
    const buttonCount = this.hasCapture ? 3 : 2
    const bw = (W - 0.6 * (buttonCount - 1)) / buttonCount
    if (this.hasCapture) {
      this.button(actions, "KestaCaptureButton", "Capture screen", null, bw, SUMMARY_ACTION_H, "Secondary", false, () =>
        this._onCapture.invoke()
      )
    }
    this.button(actions, "KestaSendButton", "Save to Kesta", null, bw, SUMMARY_ACTION_H, "Primary", false, () =>
      this._onSend.invoke()
    )
    this.button(actions, "KestaDoneButton", "Done", null, bw, SUMMARY_ACTION_H, "Secondary", false, () =>
      this._onDone.invoke()
    )
    this.summaryStatus = text(root, "KestaSummaryStatus", "", "Caption", W, SUMMARY_STATUS_H, "left", DIM)
    return root
  }

  // ── Behaviour ─────────────────────────────────────────────────────────────
  private hookPanelTap(): void {
    const body = this.sceneObject.getComponent(Interactable.getTypeName()) as Interactable
    if (!body) {
      print("[Kesta] KestaPanelUI: Frame interactable not found; panel tap disabled")
      return
    }
    body.onTriggerStart.add((e: InteractorEvent) => {
      if (e.target !== body) return
      this.pressActive = true
      this.pressMaxMoved = 0
      this.pressStart = this.sceneObject.getTransform().getWorldPosition()
    })
    // UIKit's Frame reports translationStart on every pinch of its body, even with
    // no movement, so a tap is told apart from a drag by how far the panel moved.
    this.createEvent("UpdateEvent").bind(() => {
      if (!this.pressActive) return
      const moved = this.sceneObject.getTransform().getWorldPosition().distance(this.pressStart)
      if (moved > this.pressMaxMoved) this.pressMaxMoved = moved
    })
    body.onTriggerEnd.add((e: InteractorEvent) => {
      if (e.target !== body || !this.pressActive) return
      this.pressActive = false
      const moved = this.sceneObject.getTransform().getWorldPosition().distance(this.pressStart)
      if (Math.max(moved, this.pressMaxMoved) < TAP_MOVE_TOLERANCE_CM) this._onPanelTap.invoke()
    })
  }

  private applyVisibility(): void {
    for (const v of ALL_VIEWS) {
      const so = this.views[v]
      if (!so) continue
      if (v === this.currentView) so.enabled = true
      else if (this.viewLaidOut[v]) so.enabled = false
    }
  }

  /** The line under the countdown: "Paused" while paused, else the "Next: …" warning. */
  private applyStatusLine(): void {
    if (this.paused) {
      this.nextLine.text = this.nextText ? "Paused · " + this.nextText : "Paused"
      this.countdownText.textFill.color = PAUSED_COUNTDOWN
    } else {
      this.nextLine.text = this.nextText
      if (!this.pulsing) this.countdownText.textFill.color = WHITE
    }
  }

  /** False just after Pause and Resume + End swapped, so one pinch can't hit both. */
  private controlsSettled(): boolean {
    return getTime() - this.controlsSwappedAt >= CONTROL_SWAP_GUARD_SEC
  }

  private applyPausedSlots(): void {
    if (!this.pauseSlot || !this.pausedSlot) return
    this.pauseSlot.enabled = !this.paused
    if (this.paused) this.pausedSlot.enabled = true
    else if (this.pausedSlotLaidOut) this.pausedSlot.enabled = false
  }

  private onUpdate(): void {
    const dt = getDeltaTime()
    if (this.built && this.pulsing) {
      this.pulseTime += dt
      // One pulse per second, peaking just after each second ticks.
      const p = 0.5 - 0.5 * Math.cos(this.pulseTime * Math.PI * 2)
      this.countdownText.size = roleSize("Countdown") * (1 + 0.08 * p)
      this.countdownText.textFill.color = new vec4(1, 1, 1, 0.75 + 0.25 * p)
    }
    if (this.celebration) this.celebration.step(dt)
  }

  private kindColor(kind: IntervalKindName): vec4 {
    if (kind === "work") return this.workColor
    if (kind === "rest") return this.restColor
    return this.easyColor
  }

  // ── Layout helpers ────────────────────────────────────────────────────────
  /** Top-level column for one view. Hides itself after its first layout if inactive. */
  private viewRoot(host: SceneObject, name: string, view: PanelView, h: number, gap: number): SceneObject {
    const root = obj(host, name, new vec3(0, 0, CONTENT_Z))
    const flex = flexOn(root, FlexDirection.Column, W, h, {
      gap,
      align: FlexAlign.Center,
      justify: FlexJustify.Center,
    })
    flex.onLayoutComplete.add(() => {
      if (this.viewLaidOut[view]) return
      this.viewLaidOut[view] = true
      this.applyVisibility()
    })
    return root
  }

  /** A self-contained column in a fixed spot (not a flex item), used for Pause vs paused controls. */
  private slot(parent: SceneObject, name: string, w: number, h: number, gap: number): SceneObject {
    const so = obj(parent, name)
    const flex = flexOn(so, FlexDirection.Column, w, h, {gap, align: FlexAlign.Center, justify: FlexJustify.Center})
    if (name === "KestaPausedSlot") {
      flex.onLayoutComplete.add(() => {
        if (this.pausedSlotLaidOut) return
        this.pausedSlotLaidOut = true
        this.applyPausedSlots()
      })
    }
    return so
  }

  /** UIKit Button with an icon + label face, sized for a forgiving pinch target. */
  private button(
    parent: SceneObject,
    name: string,
    label: string,
    iconTex: Texture | null,
    w: number,
    h: number,
    style: string,
    vertical: boolean,
    onTap: () => void
  ): Button {
    const so = obj(parent, name, new vec3(0, 0, LAYOUT_Z))
    const btn = so.createComponent(Button.getTypeName()) as Button
    btn.setVariant({style})
    btn.size = new vec3(w, h, 1)
    btn.onInitialized.add(() => {
      btn.size = new vec3(w, h, 1)
    })
    const face = obj(so, name + "Face", new vec3(0, 0, BUTTON_FACE_Z))
    // Icon beside the label, or stacked above it for the tall Pause target.
    flexOn(face, vertical ? FlexDirection.Column : FlexDirection.Row, w - 0.5, h, {
      gap: vertical ? 0.5 : 0.45,
      align: FlexAlign.Center,
      justify: FlexJustify.Center,
    })
    const iconSize = vertical ? 2.4 : Math.min(1.3, h * 0.4)
    if (iconTex) icon(face, name + "Icon", iconTex, iconSize)
    // Label rect hugs the text so the icon + label pair is optically centered.
    const labelW = vertical ? w - 1.0 : label.length * 0.4 + 0.2
    this.buttonLabels[name] = text(face, name + "Label", label, vertical ? "Headline2" : "Button", labelW, 1.6, "center", WHITE)
    this.buttons[name] = btn
    register(parent, flexItem(so, w, h))
    btn.onTriggerUp.add(() => onTap())
    return btn
  }
}
