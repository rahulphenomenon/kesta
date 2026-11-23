/**
 * KestaSummaryCelebration: the short summary-card animation.
 *
 * Owns: a ring that fades in, a two-stroke check that draws itself (short stroke,
 * then long stroke), then a burst of light dots that fly out and fade. All parts
 * are UIKit RoundedRectangles on children of the given badge SceneObject.
 * Driven by KestaPanelUI: start() when the summary shows, step(dt) each frame.
 * Must not: know about the session.
 */

import {RoundedRectangle, RoundedRectBlendMode} from "UIKit.lspkg/Scripts/Visuals/RoundedRectangle/RoundedRectangle"

import {obj} from "./KestaUILayout"

const DURATION_SEC = 2.0
const STROKE_THICKNESS = 0.62
const PARTICLE_COUNT = 14
const CHECK_POINTS = [new vec2(-1.7, 0.1), new vec2(-0.5, -1.1), new vec2(1.8, 1.4)]
const STROKE_WINDOWS = [
  [0.2, 0.45],
  [0.45, 0.85],
]

function clamp01(x: number): number {
  return Math.max(0, Math.min(1, x))
}
function easeOut(x: number): number {
  return 1 - Math.pow(1 - x, 3)
}

export class KestaSummaryCelebration {
  private ring: RoundedRectangle
  private strokes: Array<{rect: RoundedRectangle; from: vec2; to: vec2}> = []
  private particles: Array<{rect: RoundedRectangle; dir: vec2}> = []
  private time = -1

  constructor(badge: SceneObject, ringColor: vec4) {
    this.ring = this.rect(badge, "KestaSummaryRing", 0.05, 6.4, 6.4, ringColor)
    for (let i = 0; i < 2; i++) {
      const rect = this.rect(badge, "KestaSummaryCheckStroke" + i, 0.2, 0.01, STROKE_THICKNESS, new vec4(0.92, 1, 0.94, 1))
      rect.cornerRadius = STROKE_THICKNESS / 2
      this.strokes.push({rect, from: CHECK_POINTS[i], to: CHECK_POINTS[i + 1]})
    }
    for (let i = 0; i < PARTICLE_COUNT; i++) {
      const a = (i / PARTICLE_COUNT) * Math.PI * 2 + 0.2
      const size = i % 2 === 0 ? 0.55 : 0.38
      const color = i % 3 === 0 ? new vec4(1, 0.95, 0.7, 1) : new vec4(0.75, 1, 0.85, 1)
      const rect = this.rect(badge, "KestaSummaryParticle" + i, 0.15, size, size, color)
      this.particles.push({rect, dir: new vec2(Math.cos(a), Math.sin(a))})
    }
  }

  get isPlaying(): boolean {
    return this.time >= 0
  }

  start(): void {
    this.time = 0
    this.apply()
  }

  step(dt: number): void {
    if (this.time < 0) return
    this.time += dt
    this.apply()
    if (this.time > DURATION_SEC) this.time = -1
  }

  private apply(): void {
    const t = this.time
    // Ring fades and scales in.
    const r = easeOut(clamp01(t / 0.35))
    this.ring.opacity = 0.4 * r
    this.ring.getSceneObject().getTransform().setLocalScale(vec3.one().uniformScale(0.6 + 0.4 * r))

    // Check draws itself: each stroke grows from its start point.
    for (let i = 0; i < this.strokes.length; i++) {
      const s = this.strokes[i]
      const [w0, w1] = STROKE_WINDOWS[i]
      const f = easeOut(clamp01((t - w0) / (w1 - w0)))
      const d = s.to.sub(s.from)
      const full = d.length
      const len = Math.max(0.01, full * f)
      const dir = d.uniformScale(1 / full)
      const c = s.from.add(dir.uniformScale(len / 2))
      const tr = s.rect.getSceneObject().getTransform()
      tr.setLocalPosition(new vec3(c.x, c.y, 0.2))
      tr.setLocalRotation(quat.angleAxis(Math.atan2(dir.y, dir.x), vec3.forward()))
      s.rect.size = new vec2(Math.max(len, STROKE_THICKNESS), STROKE_THICKNESS)
      s.rect.opacity = f > 0 ? 1 : 0
    }

    // Burst of light dots after the check lands.
    const b = clamp01((t - 0.8) / 0.9)
    for (const p of this.particles) {
      const dist = 2.2 + 4.2 * easeOut(b)
      p.rect.getSceneObject().getTransform().setLocalPosition(new vec3(p.dir.x * dist, p.dir.y * dist, 0.15))
      p.rect.opacity = b > 0 && b < 1 ? 1 - b : 0
    }
  }

  private rect(parent: SceneObject, name: string, z: number, w: number, h: number, color: vec4): RoundedRectangle {
    const so = obj(parent, name, new vec3(0, 0, z))
    const rect = so.createComponent(RoundedRectangle.getTypeName()) as RoundedRectangle
    rect.size = new vec2(w, h)
    rect.cornerRadius = Math.min(w, h) / 2
    rect.backgroundColor = color
    rect.blendMode = RoundedRectBlendMode.Normal
    rect.opacity = 0
    return rect
  }
}
