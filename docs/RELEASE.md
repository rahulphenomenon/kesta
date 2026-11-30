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

1. **Onboarding.** Delete the app first for a clean start. Answer every step and check that the last one, "Coaching from the cloud?", says what is sent and to whom. Try both answers across two runs.
2. **Plan.** The plan appears with its shape. On the Plan tab, try "I'm away Monday to Wednesday", then Undo.
3. **A session.** Set Settings → Developer → Session speed to 30×. Start today's session, or Train anyway on a rest day. With the demo heart rate set to run high, the rules shorten the remaining reps and the coach says why.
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

## 2. Release to the App Store

### One-time setup

**Firebase, production.** Use a separate Firebase project for the App Store build, so testing never touches real athletes' data. Put it on the Blaze plan: the paid Gemini API terms are what the privacy policy promises (Google doesn't use the data to improve its products), and Blaze lets you set budget alerts. Then:

1. Register an iOS app with the App Store app's bundle ID, and download its `GoogleService-Info.plist`. Keep it outside the repo.
2. Turn on Anonymous sign-in in Authentication.
3. Create Firestore, then deploy the rules and Remote Config template: `firebase deploy --only firestore:rules,remoteconfig --project <production project>`, run from `firebase/`.
4. App Check:
   - register App Attest for the iOS app;
   - once a TestFlight build works, enforce App Check for Firestore and AI Logic.
5. AI Logic: turn on the Gemini Developer API, and set a per-user request limit.
6. Billing: set a budget alert.

**App Store Connect.**

1. Apps → + → New App: platform iOS, name Kesta, bundle ID `app.kesta.ios` (it's in the list once a release build has been archived), and any SKU, such as `kesta-ios`. Under User Access, choose Full Access.
2. Add the subtitle, description, keywords and screenshots. The icon comes from the build.
3. Fill in the age rating questionnaire, and choose Health & Fitness as the category.
4. Set the privacy policy URL to [`docs/PRIVACY.md`](PRIVACY.md) on GitHub. It resolves once the repo is public. Settings links to the same page through the `privacy_policy_url` Remote Config value, so it can move to a website later.
5. Answer App Privacy to match [`PrivacyInfo.xcprivacy`](../ios/Kesta/Kesta/Resources/PrivacyInfo.xcprivacy):
   - collected: Health, Fitness and User ID;
   - all linked to the user, none used for tracking, all for app functionality.
6. In the review notes, say:
   - there's no sign-in;
   - Settings → Demo → Simulated heart rate shows coaching without a sensor, and is always labelled demo;
   - Settings → Delete all data deletes the account.

**This Mac.** Copy `ios/Tools/release.local.example` to `ios/Tools/release.local` (git-ignored) and fill in:

- the bundle ID, `app.kesta.ios`, the same as in the project;
- your team ID;
- the version;
- the path to the production `GoogleService-Info.plist`.

### Each release

```bash
ios/Tools/release.sh
```

The script:

1. checks the config;
2. runs the package tests;
3. archives a Release build with the production Firebase config, and puts the development config back afterwards;
4. uploads the build to App Store Connect.

Test the build in TestFlight, then submit it for review. To export an `.ipa` without uploading, use `--no-upload`.

### Controlling AI cost without an app update

These Remote Config values take effect on the next launch:

- `ai_routing`: set each task to `onDeviceOnly` to stop all Gemini text calls.
- `ai_speech_model`: an empty value stops the cloud voice.
