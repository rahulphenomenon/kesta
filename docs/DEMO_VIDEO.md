# Demo video: script and deck

For the #BuildHybridAI submission: under 3 minutes, public on YouTube, in English, showing the app running on iOS. Format: a slide deck with phone clips inside it, a voiceover, and the presenter in a small corner cutout.

Pace: about 400 words at a relaxed 140–150 words a minute is 2:45, leaving room for the clips to breathe.

## Script

Each part names what's on screen, then what to say. Say it the way you'd tell a friend; the words are a guide, not a teleprompter.

**1. Title** (0:00–0:12)
*Slide: "Kesta", the icon, and one line: "A personal trainer in your pocket, built to raise your VO2 max."*

> Hi, I'm Rahul, and this is Kesta: an interval-training coach for your iPhone. It plans your cardio, talks you through every session, and adapts to you, using Firebase AI Logic's hybrid inference.

**2. Why** (0:12–0:40)
*Slide: "VO2 max: one of the strongest predictors of fitness and long-term health." Then your screenshot of the plan Gemini wrote you in a chat.*

> Earlier this year I got into running, and the deeper I went down the rabbit hole, the clearer it got: the biggest predictor of fitness, and of long-term health, is VO2 max. And intervals are the most time-efficient way to raise it.
> So I asked Gemini for a training plan. It was a good plan. But a plan in a chat doesn't tell you when to push or when to back off, or what to do when life gets in the way. I found it hard to stick to, and hard to progress.

**3. Kesta** (0:40–1:05)
*Slide: a collage of Today, the plan reveal, a live session and the Coach tab. Then a clip: onboarding, ending on the plan reveal.*

> So I built Kesta: a personal trainer in my pocket that creates the plan and keeps me on track.
> You connect Apple Health and say what equipment you have. Gemini designs your training block inside training rules I wrote in code, so every session suits your level. You see your first week by name, and how it builds over the weeks.

**4. The coach in your ear** (1:05–1:25)
*Clip: starting a session, the live screen counting down.*

> Then you actually train with it. What I wanted, and couldn't find in other fitness apps, was a coach in my ear, so I never have to look at my phone. Kesta writes the script for each workout from your plan, and Firebase AI Logic voices it with a Gemini voice model before you start, so it plays even without signal.

**5. Talking to the coach mid-workout** (1:25–2:05)
*Clip: tap Coach, say "I didn't sleep great last night and I'm feeling it", the coach answers aloud and the remaining reps change. Then a slide: Gemini ⇄ on-device, with "no signal" crossing out the cloud.*

> But workouts rarely go exactly to plan. Maybe you slept badly, or an old injury starts acting up. So you just tell the coach.
> *(say it on camera)* "I didn't sleep great last night and I'm feeling it."
> It answers out loud and changes the rest of the workout: same reps, each one a notch easier. That answer came from Gemini in about four seconds.
> This is where hybrid AI shines. With signal, Gemini reads what I said. Out on a trail or in a basement gym, Firebase AI Logic falls back to Apple's on-device model, with the same prompt and the same structured output, and the coach still answers. Either way Kesta's rules decide what's allowed: pain ends the hard work, and nothing ever makes a session harder.

**6. The Coach tab** (2:05–2:35)
*Clip: the Coach tab, sending "I'm on vacation next week and can only train on Wednesday", the change card, Apply.*

> Outside workouts there's the Coach tab: one ongoing conversation, powered by Gemini 4 Hydrogen, with tools to read my profile, my plan, my history and my fitness.
> "I'm on vacation next week and can only get a workout in on Wednesday."
> It moves my most important session to Wednesday, skips the rest instead of cramming them in later, and makes my first hard session back a little lighter. I check it, and apply it, with undo.

**7. Under the hood, and close** (2:35–2:55)
*Slide: the architecture (Firebase AI Logic with Gemini and Apple's on-device model behind one API; App Check; Remote Config; Auth; Firestore). Then the icon and the TestFlight link.*

> Under the hood: Firebase AI Logic puts Gemini and Apple's on-device model behind one API, App Check protects every call, and Remote Config can move any task between the cloud and the device without an app update.
> Kesta: the plan, the coach in your ear, and a coach you can talk to, online or off. It's on TestFlight now. Thanks for watching.

## Screenshots

In `demo-screenshots/` at the repo root (not committed). Simulated heart rate was off, so none carry a demo label. Taken in the Simulator, which has no speech recognition, so the mid-workout message was typed; on an iPhone the panel opens listening.

| File | Use it for |
|---|---|
| `00-welcome.png` | Title, or the start of the Kesta section |
| `02-equipment.png`, `03-apple-health.png` | "You connect Apple Health and say what equipment you have" |
| `04-plan-reveal-rules-badge.png`, `05-how-it-builds.png` | The plan reveal: first week by name, how it builds. (Gemini timed out building this one in the Simulator, so its badge says built-in rules; crop the badge or record your own.) |
| `01-today.png`, `11-session-detail.png` | The collage of main screens |
| `12-live-session-warmup.png`, `13-live-session-hard-rep.png` | The coach in your ear: the live session |
| `14-coach-mid-workout-reply-gemini.png` | The hybrid moment: "I didn't sleep great…", Gemini's answer, the remaining reps a level easier |
| `06-coach-empty.png`, `07-coach-reading-plan.png`, `09-coach-vacation-reply-gemini.png`, `08-coach-vacation-card-gemini.png` | The Coach tab: empty, reading your plan, Gemini 4 Hydrogen's answer, the change card |
| `10-plan-tab-banner.png` | The plan after the change, and the banner to the coach |

## Deck

| # | Slide | Visual |
|---|---|---|
| 1 | Kesta | Icon on black, the one-line promise in coral |
| 2 | Why VO2 max | One big statement, plain type |
| 3 | The plan in a chat | Your own screenshot of the Gemini plan |
| 4 | Kesta | Collage: Today, plan reveal, live session, Coach tab |
| 5 | Onboarding to plan | Phone clip |
| 6 | The coach in your ear | Phone clip of a live session (sound on) |
| 7 | "Just tell the coach" | Phone clip: Coach panel, reply, reps change |
| 8 | Hybrid, mid-workout | Diagram: you → speech on device → Gemini (signal) or on-device model (no signal) → Kesta's rules → the rest of the session |
| 9 | The Coach tab | Phone clip: vacation request, change card, Apply |
| 10 | Under the hood | Firebase AI Logic, App Check, Remote Config, Auth, Firestore, Apple Foundation Models |
| 11 | Try it | Icon and the TestFlight link |

## Recording the phone clips

- Use the TestFlight build on your iPhone, with Do Not Disturb on.
- For the mid-workout clip, turn **Simulated heart rate off** (Settings → Demo), so no demo labels show and the session coaches by effort. With a heart-rate strap or AirPods, real heart rate shows instead.
- To show the offline fallback, record the same mid-workout request with airplane mode on: the reply shows the on-device badge.
- Record the screen with sound (Control Center → Screen Recording, long-press → Microphone on) so the coach's voice is in the clip.
