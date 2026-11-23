/**
 * KestaPlanUI: the plan view that extends directly below the glance panel.
 *
 * Owns: a static UIKit BackPlate listing every interval with its duration. The
 * current interval is highlighted ("Now"), finished ones are dimmed ("Done").
 * The bootstrap parents this object under KestaPanel, so it moves with the panel.
 * Talks to KestaMain through setters only. It holds no session state; open/close
 * timing (including the 8-second auto close) is decided by KestaMain.
 *
 * Runtime object names are stable ("KestaPlan…") so LEAF tests can find them.
 */

import {BackPlate} from "UIKit.lspkg/Scripts/BackPlate"
import {FlexAlign, FlexDirection, FlexJustify} from "UIKit.lspkg/Scripts/Components/Layout2D/Flex/FlexTypes"
import {RoundedRectangle, RoundedRectBlendMode} from "UIKit.lspkg/Scripts/Visuals/RoundedRectangle/RoundedRectangle"

import {
  container,
  DIM,
  flexOn,
  GLANCE_VISIBLE_H,
  item,
  LIST_ROW_H,
  listRow,
  obj,
  PANEL_VISIBLE_W,
  PLAN_GAP,
  text,
  WHITE,
} from "./KestaUILayout"
import {DEMO_WORKOUTS, MachineId} from "./KestaPlan"

const PLAN_W = PANEL_VISIBLE_W
const PAD = 1.2
const HEADER_H = 1.8
const HEADER_GAP = 0.5
const STATUS_W = 3.2
const planHeight = (rows: number) => PAD * 2 + HEADER_H + HEADER_GAP + LIST_ROW_H * rows
/** At most this many rows show; longer workouts show a window around the current interval. */
const MAX_PLAN_ROWS = 8
const CONTENT_Z = 0.6
const HIDE_FALLBACK_SEC = 0.6
/** Depth offset from the panel content (matches the scene bootstrap). */
const PLAN_Z = 0.3

export type PlanRowKind = "warmup" | "work" | "rest" | "cooldown"

export interface PlanRow {
  name: string
  durationText: string
  kind: PlanRowKind
}

@component
export class KestaPlanUI extends BaseScriptComponent {
  @ui.label('<span style="color: #60A5FA;">KestaPlanUI – interval list below the panel</span>')
  @ui.separator
  @ui.label('<span style="color: #60A5FA;">Settings</span>')
  @ui.group_start("Settings")
  @input("vec4", "{0.45,0.72,1.0,1}")
  @hint("Highlight behind the current interval")
  @widget(new ColorWidget())
  highlightColor: vec4

  @input("vec4", "{1.0,0.56,0.78,1}")
  @hint("Accent bar color for work intervals (matches the glance panel)")
  @widget(new ColorWidget())
  workColor: vec4

  @input("vec4", "{0.55,0.82,1.0,1}")
  @hint("Accent bar color for rest intervals")
  @widget(new ColorWidget())
  restColor: vec4

  @input("vec4", "{0.62,0.96,0.88,1}")
  @hint("Accent bar color for warm-up and cool-down")
  @widget(new ColorWidget())
  easyColor: vec4

  @input
  @hint("Which machine this plan view belongs to. Sets its row count.")
  @widget(
    new ComboBoxWidget([
      new ComboBoxItem("Bike", "bike"),
      new ComboBoxItem("Cross trainer", "crossTrainer"),
      new ComboBoxItem("Treadmill", "treadmill"),
    ])
  )
  machine: string = "bike"

  @input
  @hint("Opacity of finished intervals (dimmed, still readable on the additive display)")
  @widget(new SliderWidget(0.2, 1, 0.05))
  doneOpacity: number = 0.45
  @ui.group_end

  private rows: Array<{highlight: SceneObject; bar: RoundedRectangle; name: Text; dur: Text; status: Text}> = []
  private kinds: PlanRowKind[] = []
  private header: Text
  private total: Text
  private open = false
  private laidOut = false
  private current = -1

  get isOpen(): boolean {
    return this.open
  }

  /** Rows in the list (the station's interval count). */
  private rowCount = 6
  private built = false
  private plate: BackPlate
  private content: SceneObject
  /** Every interval of the workout; the visible rows are a window onto these. */
  private allRows: PlanRow[] = []
  private pendingRows: {rows: PlanRow[]; totalText: string} | null = null

  onAwake(): void {
    // Size for this station's workout (read here: KestaMain can't call in before this is awake).
    this.rowCount = Math.min(MAX_PLAN_ROWS, (DEMO_WORKOUTS[this.machine as MachineId] ?? DEMO_WORKOUTS.bike).intervals.length)
    this.createEvent("OnStartEvent").bind(() => this.build())
  }

  private build(): void {
    this.built = true
    this.sceneObject.createComponent("Component.Canvas")
    this.plate = this.sceneObject.createComponent(BackPlate.getTypeName()) as BackPlate
    this.buildContent()
  }

  /** The rows (rebuilt when the workout's row count changes). */
  private buildContent(): void {
    const ROW_COUNT = this.rowCount
    const PLAN_H = planHeight(ROW_COUNT)
    this.plate.size = new vec2(PLAN_W, PLAN_H)

    // Sit directly below the glance panel, whatever height the plan has.
    this.getTransform().setLocalPosition(new vec3(0, -(GLANCE_VISIBLE_H / 2 + PLAN_GAP + PLAN_H / 2), PLAN_Z))

    // Content starts enabled so its layout runs; the view hides after the first pass.
    const content = obj(this.sceneObject, "KestaPlanContent", new vec3(0, 0, CONTENT_Z))
    this.content = content
    const flex = flexOn(content, FlexDirection.Column, PLAN_W, PLAN_H, {
      padX: PAD,
      padY: PAD,
      align: FlexAlign.Center,
    })
    flex.onLayoutComplete.add(() => {
      if (this.laidOut) return
      this.laidOut = true
      this.applyVisibility()
    })

    const w = PLAN_W - PAD * 2
    const header = container(content, "KestaPlanHeaderRow", FlexDirection.Row, w, HEADER_H, {
      align: FlexAlign.Center,
      justify: FlexJustify.SpaceBetween,
    })
    this.header = text(header, "KestaPlanHeader", "Plan", "Headline2", w / 2, HEADER_H, "left", WHITE)
    this.total = text(header, "KestaPlanTotal", "5:00 total", "Body", w / 2, HEADER_H, "right", DIM)
    item(content, "KestaPlanHeaderGap", w, HEADER_GAP)
    for (let i = 0; i < ROW_COUNT; i++) {
      const r = listRow(content, "KestaPlan", i, w, STATUS_W, i < ROW_COUNT - 1, this.highlightColor)
      const highlight = r.highlight as RoundedRectangle
      highlight.blendMode = RoundedRectBlendMode.Normal
      highlight.opacity = 0.32
      const hso = highlight.getSceneObject()
      hso.enabled = false
      this.rows.push({highlight: hso, bar: r.bar, name: r.name, dur: r.dur, status: r.trailing as Text})
    }

    const fallback = this.createEvent("DelayedCallbackEvent") as DelayedCallbackEvent
    fallback.bind(() => {
      this.laidOut = true
      this.applyVisibility()
    })
    fallback.reset(HIDE_FALLBACK_SEC)

    if (this.pendingRows) {
      const p = this.pendingRows
      this.pendingRows = null
      this.setRows(p.rows, p.totalText)
    }
  }

  setRows(rows: PlanRow[], totalText: string): void {
    if (!this.built || !this.header) {
      // KestaMain may start before this view builds; apply once built.
      this.pendingRows = {rows, totalText}
      return
    }
    const shown = Math.min(MAX_PLAN_ROWS, Math.max(1, rows.length))
    if (shown !== this.rows.length) {
      // A different workout: rebuild the rows for its length.
      if (this.content) this.content.destroy()
      this.rows = []
      this.laidOut = false
      this.rowCount = shown
      this.buildContent()
    }
    this.header.text = "Plan"
    this.total.text = totalText + " total"
    this.allRows = rows.slice()
    this.kinds = rows.map((r) => r.kind)
    this.setProgress(this.current)
  }

  /** Highlight the current interval; dim the ones before it. Long workouts show a window around it. */
  setProgress(currentIndex: number): void {
    this.current = currentIndex
    const n = this.allRows.length
    const slots = this.rows.length
    const start = Math.max(0, Math.min(n - slots, currentIndex - 2))
    for (let slot = 0; slot < slots; slot++) {
      const row = this.rows[slot]
      const i = start + slot
      const r = this.allRows[i]
      row.name.text = r ? r.name : ""
      row.dur.text = r ? r.durationText : ""
      const done = currentIndex >= 0 && i < currentIndex
      const now = i === currentIndex
      const alpha = done ? this.doneOpacity : 1
      const color = new vec4(1, 1, 1, alpha)
      row.name.textFill.color = color
      row.dur.textFill.color = color
      row.status.textFill.color = now ? WHITE : new vec4(1, 1, 1, alpha * 0.85)
      row.status.text = now ? "Now" : done ? "Done" : ""
      const base = this.kindColor(this.kinds[i])
      row.bar.backgroundColor = new vec4(base.x, base.y, base.z, alpha)
      row.highlight.enabled = now
    }
  }

  private kindColor(kind: PlanRowKind | undefined): vec4 {
    if (kind === "work") return this.workColor
    if (kind === "rest") return this.restColor
    return this.easyColor
  }

  show(): void {
    this.open = true
    this.applyVisibility()
  }

  hide(): void {
    this.open = false
    this.applyVisibility()
  }

  private applyVisibility(): void {
    if (this.open) this.sceneObject.enabled = true
    else if (this.laidOut) this.sceneObject.enabled = false
  }
}
