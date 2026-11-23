/**
 * KestaLink: this Lens's link to the user's Kesta account, shared by every station.
 *
 * Owns: link state (checking → unlinked → code shown → linked), the one-time code and its
 * 10-minute expiry, polling for the app to claim it, the workouts the app sent per machine
 * (refreshed while linked), and saving finished workouts (docs/ARCHITECTURE.md §6).
 * Module-level singleton; KestaMain instances subscribe with onChange.
 * Timers run on real elapsed time: every station calls tick() each frame, and only the time
 * since the last call counts, so three stations don't triple the speed. Tests use advance().
 * Must not: use a workout the app sent without KestaRemoteWorkout validating it.
 */

import {CloudError, KestaCloud} from "./KestaCloud"
import {decodeFields, newDocId, newLinkCode, ResultPayload, resultFields, str} from "./KestaFirestore"
import {DemoWorkout, MachineId} from "./KestaPlan"
import {parseRemoteWorkout} from "./KestaRemoteWorkout"

export type LinkStatus = "not-set-up" | "checking" | "unlinked" | "code" | "expired" | "linked" | "error"

export interface LinkState {
  status: LinkStatus
  /** The code to show while status is "code". */
  code: string
  /** Seconds left on the code. */
  codeSecondsLeft: number
  /** Plain message for "error" (and offline checks). */
  message: string
}

/** A link code works this long (matches the Firestore rules). */
export const LINK_CODE_TTL_SEC = 600
/** How often the Lens checks whether the app claimed the code. */
const CLAIM_POLL_SEC = 3
/** How often a linked Lens refreshes the workouts the app sent. */
const WORKOUT_POLL_SEC = 20
const MACHINES: MachineId[] = ["bike", "crossTrainer", "treadmill"]
const MAX_CODE_ATTEMPTS = 3

type Listener = () => void

const ERROR_TEXT: Record<string, string> = {
  "not-configured": "Linking isn't set up on this Lens.",
  offline: "Couldn't reach Kesta. Check the connection, then try again.",
  denied: "Kesta refused the request. Try again.",
  conflict: "That code is taken. Try again.",
  failed: "Something went wrong. Try again.",
}

class LinkCoordinator {
  private cloud = new KestaCloud()
  private state: LinkState = {status: "checking", code: "", codeSecondsLeft: 0, message: ""}
  private workouts: Partial<Record<MachineId, DemoWorkout>> = {}
  private listeners: Listener[] = []
  private started = false
  private claimTimer = 0
  private workoutTimer = 0
  private busy = false
  private lastTick = -1

  get current(): LinkState {
    return {...this.state}
  }

  get lensUid(): string {
    return this.cloud.uid
  }

  /** The workout the app sent for `machine`, if any (already validated). */
  workoutFor(machine: MachineId): DemoWorkout | null {
    return this.state.status === "linked" ? this.workouts[machine] ?? null : null
  }

  onChange(l: Listener): void {
    this.listeners.push(l)
  }

  /** Start once: check whether this Lens is already linked. */
  start(): void {
    if (this.started) return
    this.started = true
    if (!this.cloud.isConfigured) {
      this.set({status: "not-set-up", message: ERROR_TEXT["not-configured"]})
      return
    }
    this.checkLinked()
  }

  /** Called by every station each frame; counts only real time since the last call. */
  tick(): void {
    const now = getTime()
    const dt = this.lastTick < 0 ? 0 : Math.max(0, now - this.lastTick)
    this.lastTick = now
    if (dt > 0) this.advance(dt)
  }

  /** Step the link timers by `dt` seconds (code expiry, claim polling, workout refresh). */
  advance(dt: number): void {
    if (this.state.status === "code") {
      const left = Math.max(0, this.state.codeSecondsLeft - dt)
      this.state.codeSecondsLeft = left
      if (left <= 0) {
        this.set({status: "expired", code: ""})
        return
      }
      this.claimTimer -= dt
      if (this.claimTimer <= 0) {
        this.claimTimer = CLAIM_POLL_SEC
        this.pollClaim()
      }
    } else if (this.state.status === "linked") {
      this.workoutTimer -= dt
      if (this.workoutTimer <= 0) {
        this.workoutTimer = WORKOUT_POLL_SEC
        this.refreshWorkouts()
      }
    }
  }

  /** Show a new one-time code for the app to claim. */
  async requestCode(): Promise<void> {
    if (this.busy || this.state.status === "linked" || this.state.status === "not-set-up") return
    this.busy = true
    try {
      for (let attempt = 0; attempt < MAX_CODE_ATTEMPTS; attempt++) {
        const code = newLinkCode()
        try {
          await this.cloud.ensureSignedIn()
          await this.cloud.createDoc("lensLinks/" + code, {lensUid: str(this.cloud.uid)}, ["createdAt"])
          this.claimTimer = CLAIM_POLL_SEC
          this.set({status: "code", code, codeSecondsLeft: LINK_CODE_TTL_SEC, message: ""})
          print("[KestaLink] code shown")
          return
        } catch (e) {
          if (e instanceof CloudError && e.kind === "conflict") continue
          throw e
        }
      }
      this.fail(new CloudError("conflict", "no free code"))
    } catch (e) {
      this.fail(e)
    } finally {
      this.busy = false
    }
  }

  /** Stop showing the code (and withdraw it). */
  cancelCode(): void {
    const code = this.state.code
    if (this.state.status !== "code" && this.state.status !== "expired") return
    this.set({status: "unlinked", code: ""})
    if (code) this.cloud.deleteDoc("lensLinks/" + code).catch(() => {})
  }

  /** Save a finished workout to the linked account. Throws a CloudError on failure. */
  async saveResult(payload: ResultPayload): Promise<void> {
    if (this.state.status !== "linked") throw new CloudError("denied", "not linked")
    await this.cloud.createDoc("lenses/" + this.cloud.uid + "/results/" + newDocId(), resultFields(payload), ["createdAt"])
  }

  /** Re-read the workouts the app sent now (tests call this instead of waiting 20 s). */
  async refreshWorkouts(): Promise<void> {
    if (this.state.status !== "linked") return
    const next: Partial<Record<MachineId, DemoWorkout>> = {}
    for (const m of MACHINES) {
      try {
        const fields = await this.cloud.getDoc("lenses/" + this.cloud.uid + "/workouts/" + m)
        if (!fields) continue
        const parsed = parseRemoteWorkout(m, decodeFields(fields))
        if (parsed.ok === true) next[m] = (parsed as {ok: true; workout: DemoWorkout}).workout
        else print("[KestaLink] workout for " + m + " refused: " + (parsed as {ok: false; reason: string}).reason)
      } catch (e) {
        // Keep what we had; try again next poll.
        return
      }
    }
    const changed = JSON.stringify(next) !== JSON.stringify(this.workouts)
    this.workouts = next
    if (changed) {
      print("[KestaLink] workouts: " + (Object.keys(next).join(",") || "none"))
      this.notify()
    }
  }

  // ── Internals ─────────────────────────────────────────────────────────────
  private async checkLinked(): Promise<void> {
    try {
      await this.cloud.ensureSignedIn()
      const link = await this.cloud.getDoc("lenses/" + this.cloud.uid)
      if (link) this.becomeLinked()
      else this.set({status: "unlinked"})
    } catch (e) {
      this.fail(e)
    }
  }

  private async pollClaim(): Promise<void> {
    const code = this.state.code
    if (!code) return
    try {
      const fields = await this.cloud.getDoc("lensLinks/" + code)
      const doc = decodeFields(fields)
      if (doc.linkedUid && this.state.status === "code" && this.state.code === code) {
        // The app creates lenses/{lensUid} in the same batch, so the link exists now.
        const link = await this.cloud.getDoc("lenses/" + this.cloud.uid)
        if (link) this.becomeLinked()
      }
    } catch (e) {
      // Transient: keep polling until the code expires.
    }
  }

  private becomeLinked(): void {
    this.workoutTimer = 0
    this.set({status: "linked", code: "", message: ""})
    print("[KestaLink] linked")
    this.refreshWorkouts()
  }

  private fail(e: any): void {
    const kind = e instanceof CloudError ? e.kind : "failed"
    print("[KestaLink] " + (kind === "not-configured" ? "not set up" : "error " + kind))
    this.set({status: kind === "not-configured" ? "not-set-up" : "error", code: "", message: ERROR_TEXT[kind] ?? ERROR_TEXT.failed})
  }

  private set(patch: Partial<LinkState>): void {
    this.state = {...this.state, ...patch}
    this.notify()
  }

  private notify(): void {
    for (const l of this.listeners) l()
  }
}

export const KestaLink = new LinkCoordinator()
