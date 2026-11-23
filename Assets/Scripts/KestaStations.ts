/**
 * KestaStations: makes sure only one machine runs a workout at a time.
 *
 * Owns: which machine (if any) has a workout running, and change notifications so the
 * other stations can show where it is running and make Start unavailable.
 * Module-level state shared by every station's KestaMain in the Lens.
 * Must not: know about UI or sessions; KestaMain claims and releases.
 */

import {MachineId} from "./KestaPlan"

type Listener = (active: MachineId | null) => void

let active: MachineId | null = null
const listeners: Listener[] = []

export const KestaStations = {
  /** The machine with a running workout, or null. */
  get active(): MachineId | null {
    return active
  },

  /** Claim the single workout slot. False if another machine already holds it. */
  claim(machine: MachineId): boolean {
    if (active !== null && active !== machine) return false
    if (active === machine) return true
    active = machine
    notify()
    return true
  },

  /** Release the slot if this machine holds it. */
  release(machine: MachineId): void {
    if (active !== machine) return
    active = null
    notify()
  },

  onChange(listener: Listener): void {
    listeners.push(listener)
  },

  /** Clear state (Lens reset between preview runs and tests). */
  reset(): void {
    active = null
    listeners.length = 0
  },
}

function notify(): void {
  for (const l of listeners) l(active)
}
