/**
 * KestaAudioController: plays the session cues as spatial sound from the panel.
 *
 * Owns: one spatial AudioComponent per cue, on a child of this SceneObject. The
 * bootstrap parents this object under the panel, so every sound comes from where
 * the panel is, and follows it when the user drags it.
 * Inputs: one AudioTrackAsset per cue (swappable in the Inspector), volume.
 * Must not: decide when cues play. KestaMain forwards KestaSession cues here.
 */

import {CueName} from "./KestaSession"

@component
export class KestaAudioController extends BaseScriptComponent {
  @ui.label('<span style="color: #60A5FA;">KestaAudioController – spatial cue sounds from the panel</span>')
  @ui.separator
  @ui.label('<span style="color: #60A5FA;">References</span>')
  @ui.group_start("References")
  @input
  @hint("Rising two-note chime: heart rate below the zone during work (Push)")
  pushChime: AudioTrackAsset

  @input
  @hint("Falling two-note chime: heart rate above the zone during work (Ease off)")
  easeOffChime: AudioTrackAsset

  @input
  @hint("Soft beep for the 3, 2, 1 start countdown and the last 3 seconds of an interval")
  beep: AudioTrackAsset

  @input
  @hint("Distinct tone that plays when an interval starts")
  intervalTone: AudioTrackAsset

  @input
  @hint("Gentle chime when the summary card appears")
  finishChime: AudioTrackAsset
  @ui.group_end

  @ui.separator
  @ui.label('<span style="color: #60A5FA;">Settings</span>')
  @ui.group_start("Settings")
  @input
  @hint("Volume for all cues (0–1)")
  @widget(new SliderWidget(0, 1, 0.05))
  volume: number = 0.9

  @input
  @hint("Distance in cm where spatial attenuation starts")
  @widget(new SliderWidget(10, 300, 5))
  attenuationStartCm: number = 60
  @ui.group_end

  private players: Partial<Record<CueName, AudioComponent>> = {}
  private ready = false

  onAwake(): void {
    this.createEvent("OnStartEvent").bind(() => this.setup())
  }

  /** Play the sound for a session cue. Cues without a sound are ignored. */
  play(cue: CueName): void {
    if (!this.ready) this.setup()
    const player = this.players[cue]
    if (!player || !player.audioTrack) return
    if (player.isPlaying()) player.stop(false)
    player.volume = this.volume
    player.play(1)
  }

  private setup(): void {
    if (this.ready) return
    this.ready = true
    const map: Array<[CueName, AudioTrackAsset]> = [
      ["push", this.pushChime],
      ["easeOff", this.easeOffChime],
      ["countdownBeep", this.beep],
      ["warningBeep", this.beep],
      ["intervalStart", this.intervalTone],
      ["finish", this.finishChime],
    ]
    for (const [cue, track] of map) {
      if (!track) {
        print("[Kesta] KestaAudioController: no sound wired for cue '" + cue + "'")
        continue
      }
      const holder = global.scene.createSceneObject("KestaAudio_" + cue)
      holder.setParent(this.sceneObject)
      const ac = holder.createComponent("Component.AudioComponent") as AudioComponent
      ac.audioTrack = track
      ac.volume = this.volume
      // Cues answer the session and the user's pinches, so keep latency low.
      ac.playbackMode = Audio.PlaybackMode.LowLatency
      ac.spatialAudio.enabled = true
      ac.spatialAudio.positionEffect.enabled = true
      ac.spatialAudio.distanceEffect.enabled = true
      ac.spatialAudio.distanceEffect.minDistance = this.attenuationStartCm
      this.players[cue] = ac
    }
  }
}
