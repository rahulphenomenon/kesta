# Testing and releasing Kesta

How to test the iPhone app end to end, and how to ship it to the App Store.

## 1. Test it

### Set up once

1. Open `ios/Kesta/Kesta.xcodeproj` in Xcode 27.
2. Put the development `GoogleService-Info.plist` (for `app.kesta.ios`) in `ios/Kesta/Kesta/Resources/`. See [`ios/AGENTS.md`](../ios/AGENTS.md) §Firebase setup.
3. In your user scheme (Product → Scheme → Edit Scheme → Run → Arguments), set the environment variable `FIRAAppCheckDebugToken` to your App Check debug token. Debug builds need it on the Simulator and on an iPhone.

Debug builds keep coaching on the device even after you allow cloud coaching, so testing costs nothing. To try Gemini, set the route to Automatic in Settings → Developer → System check.

### The run-through

Each step names the part it proves. Do it on the Simulator first, then on your iPhone with heart-rate AirPods or a strap.

1. **Onboarding.** Delete the app first for a clean start. Answer every step and check that the last one, about Google Gemini, says what is sent and to whom. Try both answers across two runs.
2. **Plan.** The plan appears with its shape. On the Plan tab, try "I'm away Monday to Wednesday", then Undo.
3. **A session.** Set Settings → Developer → Session speed to 30×. Start today's session, or Train anyway on a rest day. With Settings → Demo set to run high (debug builds only), the rules shorten the remaining reps and the coach says why.
4. **Debrief.** Check the receipt, then rate the session. The next similar session changes, and Today shows it.
5. **Progress.** Check the VO2 max chart, records and sessions.
6. **Sync.** Delete the app and install it again: the plan and history come back.
7. **Glasses.** Run the Lens in the Lens Studio preview, or the stand-in: `node firebase/tools/lens-standin.mjs link`. Enter the code in Settings → Link glasses, then finish a workout: `node firebase/tools/lens-standin.mjs result bike`. It shows on Today within a few seconds, and the glasses get the next workout.
8. **Delete all data.** Settings → Delete all data. The app returns to onboarding with a fresh account, and the Firestore console shows nothing left under the old account.
9. **Offline.** Turn on airplane mode mid-session: the session and its adaptation carry on. Turn it off: the session syncs.

### Automated checks

```bash
swift test --package-path ios/KestaKit
```

```bash
cd firebase/tests && npm install && npm test
```

### Payments and reminders

1. In your user scheme, choose `Kesta.storekit` under Run → Options → StoreKit Configuration, and put a RevenueCat key in `KestaKeys.plist`.
2. **Free allowance.** Finish three sessions (30× speed). The fourth Start opens Kesta Pro. Close it: the plan, history and settings still work.
3. **Buy.** Start the trial: the session you asked for starts, and Settings shows the plan and its renewal date.
4. **Restore.** Delete the app, install it again, and tap Restore in Settings.
5. **Offline.** In airplane mode with a subscription, sessions still start.
6. **Reminders.** Turn them on, set the time two minutes ahead on a training day, and lock the iPhone.

### On an iPhone, before a release

What the Simulator can't show. Run these with a release or TestFlight build.

**Sessions**

1. **Locked, indoors, no music.** Start a session with a four-minute interval and lock the iPhone. Every cue arrives on time, with Apple Health on and off.
2. **Other sound.** Cues lower music and pause podcasts, and both come back.
3. **Interruptions.** Take a call, use Siri and let an alarm ring mid-interval. The session keeps time and cues return.
4. **AirPods.** Take them out while talking to Kai.
5. **Force quit** mid-session, then reopen: Today offers to carry on or save.
6. **Permissions off.** With Health access and Precise Location off, the start screen says so and opens Settings.
7. **Talking to Kai mid-session.** "I feel dizzy", "my knee hurts" and "skip this", also in a session with no cool-down, with sound off, and with VoiceOver.

**Kai**

8. Stop an answer, try again, reach the 1,000-character limit, and undo a change from both Coach and Plan.
9. After the free sessions, a message opens Kesta Pro, but "I have chest pain" is still answered.

**Accounts**

10. Link an Apple Account, delete the app, install it, and choose "I already use Kesta".
11. Link an Apple Account that already has a plan: Today asks which plan to follow, and the glasses need linking again.
12. Delete all data, linked and not, and once with the network dropped partway. After a relaunch nothing is left.
13. Edit the plan offline on two iPhones, then reconnect both.
14. Change the time zone with Kesta open and closed: sessions stay on their days.

**Screens**

15. Onboarding: close Kesta halfway and reopen it; a birth year under 18, and one that turns 18 this year.
16. Leave Today open past midnight. Finish a block and start the next one.
17. The largest text size on the smallest iPhone, and VoiceOver, through onboarding, a session, the paywall and Settings.

**Updating in place**

18. Install the App Store's current version, set it up, turn its reminders on and save a workout to Apple Health. Then install Kesta's TestFlight build over it, without deleting anything:
    - Kai says it's a new version, then sets up a new plan;
    - none of the earlier reminders is left (nothing shows on the next training day but Kesta's own);
    - the earlier workout counts in Progress → Records;
    - a choice not to share usage is still off in Settings.
19. **A subscriber.** TestFlight purchases are in Apple's sandbox, so a real subscription doesn't show there. Subscribe in a TestFlight build of the earlier version, then update to Kesta's: Settings shows Kesta Pro without buying or restoring, and the fourth session starts.

## 2. Release to the App Store

Kesta ships as an update to the App Store record that already exists, so its ratings and subscribers stay. The bundle ID, the subscription products and RevenueCat's app are that record's; Firebase and PostHog are new. The record's identity stays in `release.local`, never in git. Development builds keep `app.kesta.ios`, so they install next to the App Store app.

### One-time setup

**Firebase, production.** Create a new Firebase project for the App Store build, apart from the development one and from the one the App Store's current version uses. That version keeps running on iPhones that don't update, so leave its project and rules as they are. Put it on the Blaze plan: the paid Gemini API terms are what the privacy policy promises (Google doesn't use the data to improve its products), and Blaze lets you set budget alerts. Then:

1. Register an iOS app with the App Store app's bundle ID, and download its `GoogleService-Info.plist`. Keep it outside the repo.
2. Turn on Anonymous and Apple sign-in in Authentication. For Apple, add the Services ID, team ID and a Sign in with Apple key, so deleting an account also removes Kesta from the athlete's Apple Account. Turn on Crashlytics.
3. Create Firestore, then, before any build that uses it ships, deploy the rules and Remote Config template: `firebase deploy --only firestore:rules,remoteconfig --project <production project>`, run from `firebase/`.
4. App Check:
   - register App Attest for the iOS app;
   - once a TestFlight build works, enforce App Check for AI Logic. Leave Firestore unenforced: the glasses can't get an App Check token, and the security rules protect the data.
5. AI Logic: turn on the Gemini Developer API, and set a per-user request limit.
6. Billing: set a budget alert.

**RevenueCat.**

1. Use the project and App Store app that already sell this bundle ID's subscriptions. A new one wouldn't know the subscribers.
2. Project settings → General → restore behavior: **Transfer to new App User ID**. Kesta's accounts are new, and this is what moves a subscription to them at the first launch. With "Keep with original App User ID", subscribers stay on their old account and Kesta can't confirm they've paid.
3. Check that the entitlement `premium`, exactly, has both existing products attached.
4. Check that the current offering has an annual and a monthly package with those products. The paywall reads prices and the trial from it. The App Store's current version may show the same offering, so changes reach it too.
5. Point the PostHog integration at the new PostHog project, so revenue sits next to usage.
6. Copy the public App Store key (`appl_…`).

**PostHog.** Create a new project, not the one the App Store's current version reports to, so no earlier identity on the iPhone carries over. Copy its key (`phc_…`). The host in `KestaKeys.plist` must match its region. In the project's settings, turn on **Discard client IP data**, then build the dashboard in [`ANALYTICS.md`](ANALYTICS.md).

**App Store Connect.**

1. Business → check that the Paid Apps agreement, tax and bank details are still active.
2. Apps → the existing app → + next to iOS App → a new version, higher than the one on sale. On App Information, change the name to Kesta. If the name is taken, this is where it shows, so try it early.
3. Subscriptions → keep the group and both products, so nobody pays twice or gets a second trial. Change their display names, and the group's, to Kesta Pro. Product IDs can't change, and nobody sees them. (`kesta_pro_annual` and `kesta_pro_monthly` exist only in `Kesta.storekit`, for testing.)
4. Certificates, Identifiers & Profiles → the existing app ID → check Sign in with Apple, HealthKit and App Attest. Xcode adds the widgets' ID the first time it archives.
5. Pricing and Availability → last compatible version: decide whether iPhones that can't run iOS 27 may still download the version before.
6. Add the subtitle, description, keywords, screenshots and preview. `ios/Marketing` makes the art; capture the final screens first (its README says how). The icon comes from the build.
7. Fill in the age rating questionnaire, and choose Health & Fitness as the category.
8. Set the privacy policy URL to [`docs/PRIVACY.md`](PRIVACY.md) on GitHub. It resolves once the repo is public. Settings links to the same page through the `privacy_policy_url` Remote Config value, so it can move to a website later.
9. Answer App Privacy again to match [`PrivacyInfo.xcprivacy`](../ios/Kesta/Kesta/Resources/PrivacyInfo.xcprivacy):
   - collected: Health, Fitness, Other User Content, Purchase History, User ID, Product Interaction and Crash Data;
   - all linked to the user, none used for tracking. Product Interaction is for analytics; Purchase History and User ID are for app functionality and analytics; the rest are for app functionality.
10. In "What's New", say what changes for people who already have the app: a new name and design, a new plan to set up, subscriptions that carry over, and workouts that stay in Apple Health. Leave "Reset rating" off.
11. In the review notes, say:
   - there's no sign-in to use Kesta; linking an Apple Account is optional and in Settings;
   - the first three finished sessions are free, and Settings → Kesta Pro opens the paywall at any time;
   - a session runs start to finish without a heart-rate sensor, coached by effort. Live heart rate needs heart-rate AirPods or a Bluetooth strap;
   - onboarding asks before anything is sent to Google Gemini, and either answer works; Settings → Coaching changes it;
   - Settings → Delete all data deletes the account.

**This Mac.** Copy `ios/Tools/release.local.example` to `ios/Tools/release.local` (git-ignored) and fill in:

- the bundle ID of the App Store record;
- your team ID;
- the version, higher than the one on sale;
- the path to the production `GoogleService-Info.plist`;
- the path to the production `KestaKeys.plist`, made from `ios/Tools/KestaKeys.example.plist`.

### Each release

```bash
ios/Tools/release.sh
```

The script:

1. checks the config and the keys;
2. runs the package tests;
3. archives a Release build with the production Firebase config and keys, and puts the development ones back afterwards;
4. sends the crash symbols to Crashlytics;
5. uploads the build to App Store Connect.

Test the build in TestFlight, then submit it for review. For the first one, choose a phased release over seven days: a problem reaches few people, and you can pause it. To export an `.ipa` without uploading, use `--no-upload`.

### After the first release

- Stop any push campaigns and server jobs that write to the earlier version's users. Kesta has no pushes.
- Keep the earlier version's services running while people still use it.
- Accounts made in the earlier version aren't in Kesta, so Kesta can't delete them. Answer deletion requests by hand, say so on the support page, and set a date to delete the old data.

### Controlling AI cost without an app update

These Remote Config values take effect on the next launch:

- `ai_routing`: set each task to `onDeviceOnly` to stop all Gemini text calls.
- `ai_speech_model`: an empty value stops the cloud voice.

### Controlling Kesta Pro without an app update

- `paywall_enabled`: `false` opens everything to everyone.
- `paywall_free_sessions`: how many finished sessions are free (1 to 30).
- `paywall_after_onboarding`: whether the paywall is shown once after onboarding.
