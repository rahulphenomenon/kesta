---
status: approved
---

# Design brief: Kesta

<!-- Filled in by plan-lens from the learner's interview. Values the learner reviewed and accepted in the interview are recorded as their decisions. -->

## The one spatial moment
I'm on an indoor bike or air bike in the middle of an interval session, hands on the bars. Without looking away from the ride, I glance down at a small panel anchored just above my handlebars. It tells me which interval I'm on, whether I'm working or resting, how much time is left, and my heart rate. The heart rate section is green when I'm in my target zone. If I'm out of range, it changes color and tells me to **Push** or **Ease off**, and a chime tells me without my having to look.

## Why it belongs on glasses
- Uses: **leaves your body free** (hands stay on the bars, eyes stay up) and **draws in the world** (the information is anchored to the bike, not to a screen).
- Why it's better than the phone or laptop version: you can't read a phone during a hard interval. Your hands are busy and your heart rate is high. A phone on the handlebars bounces and needs a tap to do anything. The Lens keeps the plan where you're already looking and gets your attention with sound only when something needs you. It doesn't take over your field of view.

## Product or overlay
- Type: **product.** The coaching panel is the experience. It doesn't need to recognize anything real.
- What the real version would sense: live heart rate from the user's Apple Watch.
- Stand-in for the preview: a **simulated heart rate**, scripted per interval and clearly labeled **DEMO** wherever it appears. It rises during work and falls during rest. The script makes it drift **too low** in work round 1 (so "Push" shows) and **too high** in work round 2 (so "Ease off" shows), then come back into range each time. Everything the Lens does with that number is real logic.
- Stand-in for the bike: a simple, low-detail virtual handlebar and console at real size in front of the user, so "above the handlebars" reads clearly in the preview. Keep it plain and obviously a stand-in.
- Stand-ins for the cross trainer and treadmill (added in Amendment 1 below): the same plain, low-detail style. The treadmill console has a screen showing speed, pace, distance and time, all simulated and labeled **DEMO**.

## Where things live
- Where the user is looking during the main task: ahead and slightly down, toward the handlebars, while pedaling.
- **Glance panel:** anchored in the world just above the handlebar stand-in, about 70 cm in front of the user's eyes and 25 cm below eye level, tilted toward the user. About 24 cm wide by 14 cm tall. It stays put while the head moves (world-anchored, not attached to the view). It shows:
  - Current interval and state, e.g. "Work 1 of 2" or "Rest", with work and rest in clearly different colors.
  - A large countdown (m:ss), the biggest text on the panel.
  - Heart rate in bpm with a small **DEMO** tag, plus the target zone range. The section is green when in range, amber with "Push" when below, and coral with "Ease off" when above.
  - A big **Pause** button.
- **Plan view (the "more" view):** opens from the glance panel and extends directly below it, about the same width. It lists every interval in the session (Warm-up, Work 1, Rest 1, Work 2, Rest 2, Cool-down) with durations. The current one is highlighted and finished ones are dimmed.
- **Pre-workout overview:** shown at launch, in the same spot as the glance panel. It lists the whole session (the plan view's list) with total time, and a big **Start workout** button. This is when the user checks where the panel sits and moves it if needed, before any effort starts.
- **Summary card:** replaces the panel in the same spot when the workout ends.
- The user can grab the panel and drag it somewhere else, for example higher or off to one side, and it stays where it's dropped. It always starts above the handlebars.

## Hands and input
- Start: a big **Start workout** button on the pre-workout overview. Pinching it starts a 3, 2, 1 countdown on the panel, then the warm-up begins.
- Open or close the plan view: **pinch the glance panel** (anywhere outside the Pause button). Pinch again to close. It also closes on its own after 8 seconds.
- Pause: **pinch Pause.** The countdown and the heart rate freeze, and the panel shows **Resume** and **End workout**.
- End: **End workout** is only available while paused, so a stray pinch mid-interval can't end the session. Pinching it ends the workout and shows the summary card.
- Move the panel: **grab and drag** it.
- Targets are big and forgiving, because the user lets go of the bars with a sweaty hand to hit them. They highlight when aimed at.
- Voice: none.

## When things show
- **Pre-workout overview:** shows at launch until the user pinches Start workout, then a large 3, 2, 1 countdown plays (one beep per number), then the glance panel takes over.
- **Glance panel:** always visible during the session. It's small and below the eye line, so it stays out of the way until the user glances down.
- **Heart rate cue:** the color and the Push or Ease off text change the moment the heart rate leaves the zone. The sound only plays during work intervals, and only after a grace period while the heart rate catches up. Grace periods are user settings in the Kesta app; these are the defaults, kept as named constants in the Lens, not scattered literals:
  - Demo session (1-minute intervals): no sound in the first 15 s of a work interval, then a chime after 5 s out of range.
  - Real sessions (longer intervals): no sound in the first 45 s of a work interval, then a chime after 15 s out of range.
  - "Push" is a rising two-note chime and "Ease off" a falling two-note chime. Each plays once per excursion, not on repeat.
- **5 seconds left in an interval:** the countdown pulses and a small "Next: Rest 1:00" line appears. Soft beeps play at 3, 2 and 1, and a distinct tone plays when the next interval starts.
- **Plan view:** shows only when the user asks for it, and hides again after 8 seconds.
- **Summary card:** shows when the workout ends, with a short celebratory animation (for example a check mark that draws itself and a small burst of light particles). It shows intervals completed and total time.
- If something needs attention out of view: all sounds are spatial and play from the panel's position, so the user hears where to look.

## Demo session and heart rate zones
- Session: **Warm-up 0:30 → Work 1:00 → Rest 1:00 → Work 1:00 → Rest 1:00 → Cool-down 0:30**, 5:00 total.
- Demo profile: age 35, so HRmax is **184 bpm**, estimated with Tanaka (208 − 0.7 × age), as in `docs/TRAINING.md`. Zones are percentages of HRmax from the training doc's intensity table:
  - Work = Hard (L4, 80–90%): **147–166 bpm**
  - Rest = Easy (L2, 60–70%): **110–129 bpm**
  - Warm-up and cool-down = Recovery to Easy (L1–L2, 50–70%): **92–129 bpm**
- Zones come from this formula in code, never from AI or hand-picked numbers.

## Amendment 1 (2026-11-18): three stations
Added for a better demo: the user can walk between three machines in the preview, each with its own workout.

**Stations.** Three stand-ins share the room, each with its own panel anchored above its console:
- **Indoor bike** (unchanged): straight ahead, as above. Seated: panel about 70 cm out and 25 cm below eye level.
- **Cross trainer:** about 1.6 m to the user's left, facing the same way. Standing: panel about 60 cm out and 30 cm below eye level, above its console.
- **Treadmill:** about 1.6 m to the user's right, facing the same way. Standing: panel about 60 cm out and 30 cm below eye level, above its console. The console screen sits just below the panel.
- Each panel opens on its own pre-workout overview. Only one workout runs at a time: while one is running, the other panels say where it is running (e.g. "Workout in progress on the treadmill") and their Start button is unavailable.
- In the preview the user walks between stations with WASD. All three panels use the same interaction, sounds and visual design as the bike.

**Workouts (5:00 each, demo-length).**
- **Bike: intervals**, as above.
- **Cross trainer: Zone 2** (archetype `easy_aerobic`, L2 Easy, 60–70% HRmax). Warm-up 1:00 → Zone 2 3:30 → Cool-down 0:30. Zones: warm-up and cool-down 92–129 bpm, Zone 2 **110–129 bpm**. The DEMO heart rate drifts above 129 partway through the Zone 2 block (cardiac drift), so "Ease off" and its chime show, then it settles back in range.
- **Treadmill: fartlek** (archetype `fartlek`, added to `docs/TRAINING.md`). Warm-up 1:00 → Surge 0:30 → Easy 0:45 → Surge 1:00 → Easy 0:45 → Surge 0:30 → Cool-down 0:30. Zones: surges Steady to Hard (L3–L4, 70–90%) **129–166 bpm**, easy L2 **110–129 bpm**, warm-up and cool-down 92–129 bpm. The DEMO heart rate lags into the first surge (so "Push" shows) and runs high in the last one (so "Ease off" shows).
- Heart rate cues follow the same rules as the bike: color and words at once; sound only in work blocks (Zone 2 block, surges), after the same demo grace periods.

**Summary, treadmill capture and sync.**
- Every station ends on the summary card (as above), with intervals completed and total time.
- The treadmill summary adds a **Capture treadmill screen** button. Pinching it reads speed, pace, distance and time from the treadmill console and shows them on the card. In the preview this reads the virtual console's simulated values, labeled **DEMO**. On real glasses it would use the camera; that path is *feel unproven* and not built in this version.
- Saving the workout to the Kesta iPhone app: see Amendment 2 (replaces the one-time code first planned here).

## Amendment 2 (2026-11-18): linked to the Kesta iPhone app
Workouts come from the Kesta app, and finished workouts go back to it, through a one-time link.

**Linking.**
- Until the glasses are linked, every station runs its built-in demo workout, labeled **Demo workout** on the overview.
- Each overview has a **Link Kesta** button under Start. Pinching it replaces the interval list with a 6-character code and one line: "In Kesta, open Settings → Link glasses and enter K7P2QD." The code works for 10 minutes; then the panel offers a new one.
- When the user enters the code in the iPhone app, all three stations show "Linked to Kesta" within a few seconds, and the link button disappears. The link lasts between sessions.

**Workouts from the app.**
- The app sends the next workout for each machine (after its training rules check it). A station with a workout from the app shows it on the overview, labeled **From Kesta**, instead of the demo workout. A machine with nothing from the app keeps its demo workout.
- The Lens computes the heart-rate zones itself from the HRmax the app sends and each interval's intensity level (`docs/TRAINING.md` §1), and refuses a workout that doesn't fit its bounds (1–40 intervals, 10 s to 60 min each).
- The heart rate is still the labeled **DEMO** signal; for app workouts it follows each interval's target with a lag and the same scripted drift (low in the first work block, high in the last).

**Saving to the app.**
- Every summary has **Save to Kesta**. When linked, pinching it saves the workout (and the treadmill reading, if captured) and shows "Saved to Kesta." When not linked, the button reads **Link Kesta** and opens the link code.
- If saving fails (offline, backend refused), the card says so plainly and offers to retry. The workout stays on the card.
- Every value is stored with its source, so simulated values stay marked as demo in the app.

## Done criteria
Each one can be checked in Lens Studio's preview.
1. **Overview, start and countdown:** at launch the pre-workout overview shows the full session and total time (5:00) above the handlebars. Pinching Start workout plays a 3, 2, 1 countdown, then Warm-up begins at 0:30 and the countdown ticks down each second. When it reaches zero, the panel switches to "Work 1 of 2" at 1:00, and the session runs through all six intervals in order.
2. **Simulated heart rate and cues:** the heart rate, tagged DEMO, updates each second and is green when in zone. In work round 1 it drops below 147 and the section turns amber with "Push" plus the rising chime. In work round 2 it goes above 166 and turns coral with "Ease off" plus the falling chime. Both return to green when back in range.
3. **5-second warning:** with 5 seconds left in any interval, the countdown pulses, "Next: …" appears, beeps play at 3, 2 and 1, and a tone plays as the next interval starts.
4. **Plan view and moving the panel:** pinching the panel opens the plan list below it with the current interval highlighted, and pinching again (or waiting 8 seconds) closes it. Dragging the panel moves it, and it stays where it's dropped.
5. **Pause and end:** pinching Pause freezes the countdown and heart rate and shows Resume and End workout. Resume continues from the same second. Pause, then End workout, shows the summary card with its animation.
6. **Three stations:** the bike, cross trainer and treadmill each show their own overview with the right workout and 5:00 total. Starting one makes the other two show where the workout is running, with Start unavailable. When it ends, all three can start again.
7. **Zone 2 and fartlek cues:** on the cross trainer the Zone 2 block shows "Ease off" plus the falling chime when the DEMO heart rate drifts above 129, then green again. On the treadmill the first surge shows "Push" plus the rising chime and the last surge shows "Ease off" plus the falling chime.
8. **Treadmill capture:** on the treadmill summary, pinching Capture treadmill screen shows speed, pace, distance and time that match the console, labeled DEMO.
9. **Link and receive a workout:** pinching Link Kesta shows a 6-character code. When the code is claimed (by the iPhone app, or in tests by a script acting as the app), all stations show "Linked to Kesta", and a workout sent for the treadmill appears on its overview labeled From Kesta, with zones computed from the sent HRmax.
10. **Save to Kesta:** when linked, pinching Save to Kesta writes the workout to the linked account and shows "Saved to Kesta."; reading it back as the app returns the same values, with demo values marked as demo. Without network or config, the card shows a plain error and Retry.

## Out of scope
- Outdoor running and routes (a later version). Treadmill pace and distance are read from the machine, not measured by Kesta.
- Live heart rate from an Apple Watch. The preview uses the labeled DEMO signal.
- Live sync during a workout. Only the finished workout is sent, and only when the user pinches Save to Kesta. The iPhone app's Link glasses screen, workout sending and import are built separately (tracked in `docs/PLAN.md`).
- Reading a real treadmill screen with the glasses camera (the preview reads the virtual console).
- Choosing or editing workouts, AI coaching, voice commands. Each machine has one fixed demo workout.
- A rowing machine, ski erg or other machine layouts. The bike, cross trainer and treadmill stand-ins are the only setups. Machines that need both hands (rower, ski erg) will get a different interaction chosen in the Kesta app per machine; not this version.
- Settings (grace periods, zones, profile). These live in the Kesta app; the Lens uses the demo defaults above.
- Remembering anything between sessions.

## Risks and open questions
- **Pinching mid-effort** is fine on machines that leave a hand free (stationary bike, cross trainer, treadmill). Two-hand machines are out of scope for now and will get a per-machine interaction from the app.
- **Panel below the eye line:** handled by the pre-workout overview, where the user checks and positions the panel before starting, and by spatial sound for urgent cues.
- **Readability mid-ride on a real bike:** no functionality depends on head motion (heart rate comes from a wearable), but how the panel reads mid-sprint is *feel unproven*.
- **Simulated heart rate:** it shows the logic, not real physiology. It's always labeled DEMO. Grace-period defaults may need tuning against real watch data.
- **Internet on Specs turns off the camera feed.** Sending to Kesta uses the internet, so a future real camera capture of the treadmill screen needs Extended Permissions or must finish before sending.
- **Linking glasses to the phone:** the one-time link code avoids signing in on the glasses. Codes expire after 10 minutes and can be read only by exact code, never listed. In the preview, the Lens's saved identity may not survive a restart, so the preview may need relinking.

## Build notes for CLAD
- Build for SPECS so it runs and can be demonstrated in Lens Studio's preview. No SPECS device is available.
- Use Spectacles Interaction Kit (SIK) and UI Kit for all interactions, so they work with the mouse in Interactive Preview and with LEAF.
- Build any stand-in exactly as described above, and keep it obvious in the scene.
- Use real-world scale in centimeters. Keep content inside the user's view during the main task.
- The display is additive: black renders as transparent. Don't rely on black or very dark content to be seen; keep text light and readable from where the user stands.
- Get the basic flow working first, then add detail.
- Write LEAF scenarios for each done criterion, run them in preview, and report which pass. Say which criteria have no test.
- Don't record, identify, or follow people.

## After the build: judge it
This part is for you, after CLAD finishes.

1. **Does it work?** Ask your agent which LEAF tests passed and which done criteria have no test.
2. **Walk around it.** Open the preview in Interactive Preview. Use WASD to move, Q and E to go down and up, and right-drag (or hold Shift) to look around. Clicking acts as a pinch. Stand where a user would and look at the task.
3. **Ask the three questions.**
   - Does it use what I'm looking at?
   - Does it put something in my space, where it belongs?
   - Does it free my hands or let me keep my eyes up?
   - Would it be just as good on a phone? If so, what would make it need the glasses?
4. **Check comfort.**
   - Everything I need is in view while I do the task. Nothing sits at the edges, behind me, or stuck to my face.
   - Every control is within reach of someone standing there.
   - Text reads easily from where I stand. No dark UI disappearing.
   - Things show when needed and get out of the way.
5. **Label what you know.** Write "logic proven" next to anything the tests and preview show working, and "feel unproven" next to anything only real glasses could tell you (comfort over time, real hand tracking, real recognition).
6. **Fix with design notes, not code.** Tell your agent what to change in design terms, for example: "Move the step card 15 cm lower and next to the pan. Make the Next button twice as big. Re-run the tests." If a fix takes under a minute, like nudging a panel, do it yourself in the scene.
7. **Submit.** Record a video under 3 minutes of your Lens in the preview, public on YouTube. Make your repo public with your Lens Studio project and this `devpost/` folder. Details are on the hackathon site: https://learn-specs.devpost.com/resources
