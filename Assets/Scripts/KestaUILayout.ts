/**
 * KestaUILayout: shared typography and UIKit layout helpers for the Kesta UI modules.
 *
 * Owns: the type scale (role → size + weight) and small builders that compose UIKit
 * FlexLayout / FlexItem with raw Text and Image children. Every flex child is
 * registered with its parent layout explicitly (UIKit 4.0: discovery is off).
 * Used only by KestaPanelUI and KestaPlanUI. Must not: hold state or build whole panels.
 */

import {FlexItem} from "UIKit.lspkg/Scripts/Components/Layout2D/Flex/FlexItem"
import {FlexLayout} from "UIKit.lspkg/Scripts/Components/Layout2D/Flex/FlexLayout"
import {FlexAlign, FlexDirection, FlexJustify} from "UIKit.lspkg/Scripts/Components/Layout2D/Flex/FlexTypes"
import {RoundedRectangle, RoundedRectBlendMode} from "UIKit.lspkg/Scripts/Visuals/RoundedRectangle/RoundedRectangle"

// ── Typography: Snap Specs type scale (em-square @110 cm) + two Kesta display roles ──
// The panel sits ~70 cm away; the scale is used unscaled so text reads larger
// than the Specs baseline, which suits a glance mid-effort.
export const FONT_SIZE_SCALE = 1.0
export type TextRole =
  | "StartCountdown"
  | "Countdown"
  | "Title1"
  | "HeadlineXL"
  | "Headline1"
  | "Headline2"
  | "Body"
  | "Button"
  | "Caption"
export const TYPE_SCALE: Record<TextRole, {size: number; weight: number}> = {
  // The 3, 2, 1 before the warm-up: one large digit, the only content of its view.
  StartCountdown: {size: 260, weight: 700},
  // The interval m:ss: the brief makes it the biggest text on the glance panel.
  Countdown: {size: 190, weight: 700},
  Title1: {size: 105, weight: 700},
  HeadlineXL: {size: 62, weight: 700},
  Headline1: {size: 54, weight: 700},
  Headline2: {size: 48, weight: 700},
  Body: {size: 39, weight: 500},
  Button: {size: 39, weight: 500},
  Caption: {size: 38, weight: 500},
}
export function roleSize(role: TextRole): number {
  return TYPE_SCALE[role].size * FONT_SIZE_SCALE
}
export function applyTextRole(t: Text, role: TextRole): void {
  t.size = roleSize(role)
  ;(t as Text & {weight?: number}).weight = TYPE_SCALE[role].weight
}

export const WHITE = new vec4(1, 1, 1, 1)
/** Secondary text. Kept at 82% white: the display is additive, so fainter text washes out. */
export const DIM = new vec4(1, 1, 1, 0.82)
/** Hairline dividers between list rows. */
export const HAIRLINE = new vec4(1, 1, 1, 0.16)

// ── Panel geometry (cm). The brief asks for a glance panel of about 24 × 14 cm. ──
/**
 * Frame border around the content: the grab band for moving the panel. UIKit's
 * theme default. Narrower bands (1.2–2.0 cm) made LEAF's simulated drags end early.
 */
export const FRAME_MARGIN = 2.5
/** Content width inside the Frame border. */
export const PANEL_INNER_W = 21.6
/** Visible width of the glance panel and the plan view below it (26.6 cm). */
export const PANEL_VISIBLE_W = PANEL_INNER_W + FRAME_MARGIN * 2
/** Content height of the glance, countdown and summary views. */
export const GLANCE_INNER_H = 11.6
/** Visible height of the glance panel (16.6 cm). */
export const GLANCE_VISIBLE_H = GLANCE_INNER_H + FRAME_MARGIN * 2
/** Gap between the bottom of the glance panel and the top of the plan view. */
export const PLAN_GAP = 0.8
/** Height of one interval row in the overview and the plan view. */
export const LIST_ROW_H = 1.75
/** Width and height of the colored bar that marks an interval's kind in a list row. */
export const ACCENT_BAR_W = 0.32
export const ACCENT_BAR_H = 1.05
/** Small forward lift for nested layout children (local Z survives the layout pass). */
export const LAYOUT_Z = 0.02

export type Align = "left" | "center" | "right"
export interface FlexOptions {
  gap?: number
  padX?: number
  padY?: number
  align?: FlexAlign
  justify?: FlexJustify
}

const IMAGE_MATERIAL = requireAsset("../Materials/ImageMaterial.mat") as Material

export function obj(parent: SceneObject, name: string, position?: vec3): SceneObject {
  const so = global.scene.createSceneObject(name)
  so.setParent(parent)
  so.layer = parent.layer
  if (position) so.getTransform().setLocalPosition(position)
  return so
}

/** Put a configured FlexLayout on `so`. */
export function flexOn(so: SceneObject, direction: FlexDirection, w: number, h: number, opts: FlexOptions): FlexLayout {
  const flex = so.createComponent(FlexLayout.getTypeName()) as FlexLayout
  // Items are registered explicitly with addItems (UIKit 4.0 requires discovery off for that).
  flex.autoDiscoverItemsOnStart = false
  const configure = () => {
    flex.width = w
    flex.height = h
    flex.direction = direction
    if (direction === FlexDirection.Row) flex.columnGap = opts.gap ?? 0
    else flex.rowGap = opts.gap ?? 0
    flex.paddingTop = opts.padY ?? 0
    flex.paddingBottom = opts.padY ?? 0
    flex.paddingLeft = opts.padX ?? 0
    flex.paddingRight = opts.padX ?? 0
    flex.alignItems = opts.align ?? FlexAlign.Start
    flex.justifyContent = opts.justify ?? FlexJustify.Start
  }
  configure()
  flex.onInitialized.add(configure)
  return flex
}

export function flexItem(so: SceneObject, w: number, h: number, grow = 0): FlexItem {
  const fi = so.createComponent(FlexItem.getTypeName()) as FlexItem
  fi.overrideWidth = w
  fi.overrideHeight = h
  fi.flexGrow = grow
  fi.flexShrink = 0
  return fi
}

/** Register a FlexItem with the parent's FlexLayout (mandatory, or children stack). */
export function register(parent: SceneObject, fi: FlexItem): void {
  const parentFlex = parent.getComponent(FlexLayout.getTypeName()) as FlexLayout
  if (parentFlex) parentFlex.addItems([fi])
}

/** A plain sized flex child; its own children are placed manually around its center. */
export function item(parent: SceneObject, name: string, w: number, h: number, grow = 0): SceneObject {
  const so = obj(parent, name, new vec3(0, 0, LAYOUT_Z))
  register(parent, flexItem(so, w, h, grow))
  return so
}

/** A nested flex container that is itself a flex child of `parent`. */
export function container(
  parent: SceneObject,
  name: string,
  direction: FlexDirection,
  w: number,
  h: number,
  opts: FlexOptions
): SceneObject {
  const so = obj(parent, name, new vec3(0, 0, LAYOUT_Z))
  flexOn(so, direction, w, h, opts)
  register(parent, flexItem(so, w, h))
  return so
}

/** A Text that is not a flex child (placed by its own transform). */
export function rawText(
  parent: SceneObject,
  name: string,
  value: string,
  role: TextRole,
  w: number,
  h: number,
  align: Align,
  color: vec4
): Text {
  const so = obj(parent, name)
  const t = so.createComponent("Component.Text") as Text
  t.text = value
  t.depthTest = true
  applyTextRole(t, role)
  t.horizontalAlignment =
    align === "left" ? HorizontalAlignment.Left : align === "right" ? HorizontalAlignment.Right : HorizontalAlignment.Center
  t.verticalAlignment = VerticalAlignment.Center
  t.horizontalOverflow = HorizontalOverflow.Overflow
  t.verticalOverflow = VerticalOverflow.Overflow
  t.layoutRect = Rect.create(-w / 2, w / 2, -h / 2, h / 2)
  t.textFill.color = color
  return t
}

/** Text as a sized flex child of `parent`. */
export function text(
  parent: SceneObject,
  name: string,
  value: string,
  role: TextRole,
  w: number,
  h: number,
  align: Align,
  color: vec4
): Text {
  const t = rawText(parent, name, value, role, w, h, align, color)
  register(parent, flexItem(t.getSceneObject(), w, h))
  return t
}

/** A flat rounded rectangle placed by its own transform (not a flex child). */
export function rect(parent: SceneObject, name: string, w: number, h: number, color: vec4, radius: number, z = 0): RoundedRectangle {
  const so = obj(parent, name, new vec3(0, 0, z))
  const r = so.createComponent(RoundedRectangle.getTypeName()) as RoundedRectangle
  r.size = new vec2(w, h)
  r.cornerRadius = radius
  // RoundedRectangle ignores the color's alpha; translucency needs Normal blending + opacity.
  r.backgroundColor = new vec4(color.x, color.y, color.z, 1)
  if (color.w < 1) {
    r.blendMode = RoundedRectBlendMode.Normal
    r.opacity = color.w
  }
  return r
}

/**
 * One interval row for the overview and plan lists: kind accent bar, name, and a
 * right-aligned duration, with a hairline under it. `trailingW` reserves a right-hand
 * column (e.g. the plan's "Now" / "Done"); pass 0 for none.
 */
export function listRow(
  parent: SceneObject,
  prefix: string,
  i: number,
  w: number,
  trailingW: number,
  divider: boolean,
  highlightColor: vec4 | null = null
): {row: SceneObject; bar: RoundedRectangle; name: Text; dur: Text; trailing: Text | null; highlight: RoundedRectangle | null} {
  const row = item(parent, prefix + "Row" + i, w, LIST_ROW_H)
  if (divider) rect(row, prefix + "RowDivider" + i, w - 1.0, 0.06, HAIRLINE, 0.03, 0).getSceneObject().getTransform().setLocalPosition(new vec3(0, -LIST_ROW_H / 2, 0))
  // Optional row highlight, created before the line so the hierarchy draws it behind the text.
  let highlight: RoundedRectangle | null = null
  if (highlightColor) highlight = rect(row, prefix + "RowHighlight" + i, w, LIST_ROW_H - 0.15, highlightColor, 0.55, 0.05)
  const line = obj(row, prefix + "RowLine" + i, new vec3(0, 0, 0.1))
  flexOn(line, FlexDirection.Row, w, LIST_ROW_H, {gap: 0, padX: 0.5, align: FlexAlign.Center})
  const barHost = item(line, prefix + "RowBarHost" + i, ACCENT_BAR_W, ACCENT_BAR_H)
  const bar = rect(barHost, prefix + "RowBar" + i, ACCENT_BAR_W, ACCENT_BAR_H, WHITE, ACCENT_BAR_W / 2)
  item(line, prefix + "RowBarGap" + i, 0.7, 1)
  const name = text(line, prefix + "RowName" + i, "", "Body", 9, LIST_ROW_H, "left", WHITE)
  item(line, prefix + "RowSpacer" + i, 0.1, 1, 1)
  const dur = text(line, prefix + "RowTime" + i, "", "Body", 3.0, LIST_ROW_H, "right", WHITE)
  let trailing: Text | null = null
  if (trailingW > 0) trailing = text(line, prefix + "RowStatus" + i, "", "Body", trailingW, LIST_ROW_H, "right", WHITE)
  return {row, bar, name, dur, trailing, highlight}
}

/** Icon image as a square flex child (own cloned ImageMaterial). */
export function icon(parent: SceneObject, name: string, texture: Texture, size: number): SceneObject {
  const so = obj(parent, name)
  const img = so.createComponent("Component.Image") as Image
  const mat = IMAGE_MATERIAL.clone()
  mat.mainPass.baseTex = texture
  mat.mainPass.depthTest = true
  mat.mainPass.depthWrite = false
  img.clearMaterials()
  img.addMaterial(mat)
  so.getTransform().setLocalScale(new vec3(size, size, 1))
  register(parent, flexItem(so, size, size))
  return so
}
