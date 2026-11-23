/**
 * KestaTreadmillScreen: the treadmill stand-in's console screen (simulated, labeled DEMO).
 *
 * Owns: the console text (speed, time, pace, distance), drawn on its own SceneObject,
 * which the scene places on the treadmill console, facing the user.
 * Shows the live readout while the belt runs and a workout summary once it stops.
 * Must not: compute anything. KestaMain pushes the readout (KestaTreadmillConsole).
 */

import {formatClock} from "./KestaPlan"
import {formatDistance, formatPace, formatSpeed, TreadmillReadout} from "./KestaTreadmillConsole"
import {DIM, rawText, WHITE} from "./KestaUILayout"

/** Screen width and line layout, cm. */
const SCREEN_W = 26
const COL_W = 12

@component
export class KestaTreadmillScreen extends BaseScriptComponent {
  @ui.label('<span style="color: #60A5FA;">KestaTreadmillScreen – simulated treadmill console (DEMO)</span>')
  private header: Text
  private speed: Text
  private time: Text
  private pace: Text
  private distance: Text

  onAwake(): void {
    this.sceneObject.createComponent("Component.Canvas")
    this.header = this.line("KestaTreadmillHeader", "DEMO console · Ready", "Caption", 0, 4.4, SCREEN_W, "center", DIM)
    this.speed = this.line("KestaTreadmillSpeed", formatSpeed(0), "Headline1", -COL_W / 2 - 0.5, 1.6, COL_W, "left", WHITE)
    this.time = this.line("KestaTreadmillTime", "0:00", "Headline1", COL_W / 2 + 0.5, 1.6, COL_W, "right", WHITE)
    this.pace = this.line("KestaTreadmillPace", formatPace(0), "Body", -COL_W / 2 - 0.5, -1.6, COL_W, "left", WHITE)
    this.distance = this.line("KestaTreadmillDistance", formatDistance(0), "Body", COL_W / 2 + 0.5, -1.6, COL_W, "right", WHITE)
  }

  /** Live readout while running; a summary (average speed) once the workout has ended. */
  show(readout: TreadmillReadout, state: "ready" | "running" | "paused" | "finished"): void {
    if (!this.header) return
    const label = state === "finished" ? "Workout summary" : state === "paused" ? "Paused" : state === "running" ? "Running" : "Ready"
    this.header.text = "DEMO console · " + label
    this.speed.text = state === "finished" ? "Avg " + formatSpeed(readout.avgSpeedKmh) : formatSpeed(readout.speedKmh)
    this.time.text = formatClock(readout.timeSec)
    this.pace.text = "Pace " + formatPace(readout.paceSecPerKm)
    this.distance.text = formatDistance(readout.distanceM)
  }

  private line(name: string, value: string, role: "Caption" | "Body" | "Headline1", x: number, y: number, w: number, align: "left" | "center" | "right", color: vec4): Text {
    const t = rawText(this.sceneObject, name, value, role, w, 2.4, align, color)
    t.getSceneObject().getTransform().setLocalPosition(new vec3(x, y, 0.1))
    return t
  }
}
