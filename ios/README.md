# Kesta for iPhone

The Kesta iPhone app: SwiftUI on iOS 27, with Firebase (Authentication, Firestore, App Check, Remote Config) and hybrid AI through Firebase AI Logic. See [`../docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md) for how it fits together.

## Requirements

- Xcode 27.0 or later, with the iOS 27 Simulator. The app's deployment target is iOS 27.0, which Firebase AI Logic's `GeminiLanguageModel` requires.
- A Mac with Apple Intelligence turned on, for on-device inference in the Simulator. Without it, the coach falls back to the cloud, then to built-in rules.
- The [Firebase CLI](https://firebase.google.com/docs/cli), signed in to an account that can create or edit a Firebase project.

## Layout

```
ios/
  Kesta/Kesta.xcodeproj   App project, target and scheme "Kesta"
  Kesta/Kesta/            App sources: App/, Features/, DesignSystem/, Services/, Resources/
  KestaKit/               Local Swift package: TrainingKit, SessionKit, CoachKit, ProductKit, TelemetryKit, plus tests
```

## Set up Firebase (once)

1. **Project.** Create a Firebase project, or pick one, and register an iOS app with bundle ID `app.kesta.ios`:
   ```bash
   firebase apps:create IOS Kesta --bundle-id app.kesta.ios --project <projectId>
   ```
2. **Config file.** Write it into the app's resources. It's git-ignored, so it never reaches the repo:
   ```bash
   firebase apps:sdkconfig IOS <appId> --project <projectId> -o ios/Kesta/Kesta/Resources/GoogleService-Info.plist
   ```
3. **AI Logic.** Enable Firebase AI Logic with the Gemini Developer API for the app (`firebase init ailogic`, or the console's AI Logic page).
4. **Backend config.** Deploy the Firestore rules, the Remote Config template and the Anonymous Auth provider from `firebase/`:
   ```bash
   cd firebase && firebase deploy --only firestore:rules,remoteconfig,auth --project <projectId>
   ```
   Firestore must already exist in the project (`firebase firestore:databases:create`).
5. **App Check.** Turn on App Check enforcement for Firebase AI Logic. Leave Cloud Firestore unenforced: the glasses can't get a token, and the security rules protect the data. Register App Attest for the app, with your Apple Team ID set in the app's Firebase settings, for release builds. For debug builds, create a debug token:
   ```bash
   firebase appcheck:debugtokens:create --app <appId> --project <projectId>
   ```
   Then set it as the `FIRAAppCheckDebugToken` environment variable in your own (not shared) Xcode scheme: Product → Scheme → Edit Scheme → Run → Arguments. Never commit it.

## Payments and analytics (optional)

Copy `ios/Tools/KestaKeys.example.plist` to `ios/Kesta/Kesta/Resources/KestaKeys.plist` and fill in your RevenueCat and PostHog keys. It's git-ignored. Without it Kesta runs with everything open and nothing measured. To try the paywall without App Store Connect, choose `Kesta.storekit` under Run → Options in your own scheme.

## Build and run

Open `ios/Kesta/Kesta.xcodeproj` in Xcode, choose the **Kesta** scheme and an iPhone Simulator, then Run.

From the command line:

```bash
xcodebuild -project ios/Kesta/Kesta.xcodeproj -scheme Kesta -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' build
```

```bash
swift test --package-path ios/KestaKit
```

If the config file is missing or belongs to another app, Kesta opens on a "Firebase isn't set up" screen that says what to fix.

## Checking the hybrid AI path

**System check** lives in Settings → Developer (debug builds only). It shows the status of the account, Firestore, App Check, Remote Config and the on-device model. **Run coach check** sends one short request through the hybrid router and shows which model answered, with a badge for on-device, cloud or rules, and why any route was skipped.

The **Route** control forces a path for demos. Choose **On device** to keep every request on the iPhone. **Cloud** sends the request to Gemini, which uses your project's AI Logic quota.
