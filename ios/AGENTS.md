# Kesta iOS: Engineering Rules

Applies to everything under `ios/`. Read the root [`AGENTS.md`](../AGENTS.md) hard rules and [`docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md) first.

## Stack

- **Language and platform:** Swift 6 language mode with strict concurrency. iOS 27.0 deployment target, which Firebase's `GeminiLanguageModel` requires. Built with Xcode 27.
- **Frameworks:** SwiftUI and Observation (`@Observable`); no UIKit unless a framework requires it. FoundationModels is imported only in `CoachKit` (by `FirebaseCoach`, next to Firebase AI Logic). The app target never imports it.
- **Dependencies:** SPM only. Firebase Apple SDK **13.2.0 or later, up to the next major version**. Products: `FirebaseAILogic`, `FirebaseAppCheck`, `FirebaseAuth`, `FirebaseCrashlytics`, `FirebaseFirestore`, `FirebaseRemoteConfig`. RevenueCat 5.115.1 or later (payments, imported only by `Services/PurchaseService.swift`) and PostHog 4.8.0 or later (analytics, imported only by `TelemetryKit`, with its optional features turned off).
- **AI:** Apple's `LanguageModelSession`, with either `SystemLanguageModel.default` (on-device) or Firebase's `GeminiLanguageModel` (cloud), chosen by `HybridRouter` (see `docs/ARCHITECTURE.md` §4.3–4.4).
- **Don't follow the legacy pages.** Firebase's older "hybrid/ios" page shows the removed 12.x `HybridModel` API, so don't use it.
- **Structured output:** Apple `@Generable` DTOs in `CoachKit`. Add nothing else without a strong reason, and list it under Tech stack in the README.
- **Modules:** domain logic goes in the local package `ios/KestaKit` (`TrainingKit`, `SessionKit`, `CoachKit`, `ProductKit`, `TelemetryKit`); UI and services go in the `Kesta` app target. `TrainingKit` imports Foundation only.

## Commands

```bash
# Package tests (fast, no simulator)
swift test --package-path ios/KestaKit

# App build
xcodebuild -project ios/Kesta/Kesta.xcodeproj -scheme Kesta \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' build
```

Unit tests live in KestaKit (`TrainingKitTests`, `SessionKitTests`, `CoachKitTests`, `ProductKitTests`). The app target has none; verify it by running it.

**Layout:** the project is `ios/Kesta/Kesta.xcodeproj` and the app sources are the synchronized folder `ios/Kesta/Kesta/` (`App/`, `Features/`, `DesignSystem/`, `Services/`, `Resources/`). New files in that folder join the target automatically.

**Project file:** Xcode 27 stores the project as text (`project.xcproj`). Prefer changing it in Xcode. If you edit it by hand, validate and normalize it with `xcrun xcprojformatter --update ios/Kesta/Kesta.xcodeproj`, then confirm `xcodebuild -list` reads it.

**Targets:** `Kesta` (the app) and `KestaWidgets` (the Live Activity extension, sources in `ios/Kesta/KestaWidgets/`, its own small asset catalog with copies of the colour tokens it uses). Code both need goes in `ios/Kesta/Shared/`, a synchronized folder in both targets. The app embeds the extension through a copy phase; in the text format, a file joins a named phase as `"target-membership": [ "Kesta/copy/Embed Foundation Extensions" ]`.

**String Catalog:** Xcode syncs `Localizable.xcstrings` when it builds in the IDE. After a command-line build, run `xcrun xcstringstool sync` with the target's `.stringsdata` files (under DerivedData `Kesta.build/.../Objects-normal/arm64/`) so new strings land in the catalog.

The primary Simulator is **iPhone 18 Pro, iOS 27.2**. This Mac has Apple Intelligence, so the Simulator runs the on-device model. Also check the smallest supported phone (iPhone 17e) for layout.

## Code conventions

- **Architecture:** each feature folder holds its views plus one `@Observable` feature model. Views stay thin; logic lives in models and KestaKit. No singletons: inject dependencies through a single `AppEnvironment` passed into SwiftUI with `.environment`.
- **Concurrency:** UI models are `@MainActor`. Domain types are `Sendable` value types. Use `async/await` and `AsyncStream`, never completion handlers or Combine. No `Task.detached` without a comment explaining why.
- **Errors:** typed errors per module. Never `try!` or force-unwrap outside tests. Every failure the user can feel gets a designed state (copy and recovery action), not an alert dump.
- **AI calls:** go only through the `Coach` protocol. Every call site handles `CoachResult.source` (show the badge) and the fallback path. Nothing from a model reaches the UI without passing `TrainingRules`.
- **Saved data stays readable:** the plan file, the journal and the account's documents outlive any version of the app.
  - A new field in a saved type is optional. `StoredShapeTests` holds a frozen first version; never edit it to make a test pass.
  - A new field in a type kept in the account also goes in `firebase/firestore.rules`, deployed before the app that writes it.
  - Lists are read element by element (`LossyList`), and a file that can't be read is set aside before anything replaces it.
  - Anything new kept on the iPhone or in the account is added to `AppEnvironment.deleteEverything` (`App/AppEnvironment+Account.swift`) or `AccountDeletion`.
- **Plan days:** a day is the instant it starts in the plan's time zone. Compare days with a `Calendar`, never by seconds, and move them with `reanchored(from:to:)`.
- **Waiting on the account:** after every `await` in a sync service, check that it's still the same account (`epoch`) before touching state.
- **Honest data:** values with provenance use `Measured<T>`. A view that shows a heart rate, zone or VO2 max must render its provenance (measured, estimated or demo).
- **Logging:** use `Logger(subsystem: "app.kesta", category: …)`. Never log health values or prompts at `.public` privacy.
- **Strings:** all user-facing copy goes in the String Catalog (`Localizable.xcstrings`), in the voice from `docs/PRODUCT.md` §8. No exclamation marks.
- **Previews:** every screen has `#Preview`s for its main states (empty, loaded, error, large Dynamic Type, dark mode), using `FakeCoach` and fixture data.

## UI quality bar

- **Native iOS 27:** NavigationStack, the system tab bar, sheets with detents. Liquid Glass for navigation chrome only, never on content.
- **Design system:** the visual language is documented in [`DESIGN.md`](../DESIGN.md) (a dark training instrument: near-black ground, warm white ink, a grey ramp for effort, one vermilion signal colour for what is happening now, and the session's shape everywhere). Use `DesignSystem` tokens (`KestaColor`, `.displayFont(size:)`, `Font.figure`, `Font.numeral`, `Font.unit`, `Spacing`, `Radius`, `HitTarget`, `ShapeSize`) for colour, type, spacing and the effort scale. Colour values live only in the asset catalog, dark only. No raw hex colours or magic numbers in feature code.
- **App icon:** an Icon Composer document, `Kesta/Resources/AppIcon.icon`: five rounded interval bars in the shape of a heart, one coral gradient, on Liquid Glass. `ios/Tools/render_icon_layers.py` draws its SVG layer; rerun it after changing the mark, and change glass, depth and appearances in Icon Composer. Preview any appearance with `ictool` (inside Icon Composer.app). `CoachAvatar` in the asset catalog is Coach Kai's face (a bear with a whistle), drawn on an iMessage-style sky-blue circle by `CoachAvatar` in ChatComponents.
- **Intensity:** always shown as a grey level and height *plus* an effort word or RPE number, never colour alone.
- **Accessibility:**
  - Dynamic Type up to AX5 without truncating key data.
  - VoiceOver labels and grouping on every control and data view.
  - Reduce Motion respected.
  - Hit targets of 44 pt or more (`HitTarget.standard`), and 64 pt or more for in-session controls (`HitTarget.session`); the three live control tiles are 76 pt (`HitTarget.sessionTile`).
- **Session screen:** readable at arm's length. Monospaced digits for timers. No layout jumps when digits change.
- **Skills:** before calling a screen done, run it past the `swiftui-pro` checklist and an `ios-design` / `impeccable` critique, and fix what they find.

## Firebase setup

- `GoogleService-Info.plist` is **git-ignored**. Place it at `ios/Kesta/Kesta/Resources/GoogleService-Info.plist` locally (`firebase apps:sdkconfig IOS <appId> -o <that path>`). If it's missing, unreadable or for another bundle ID, the app shows a designed "Firebase isn't set up" screen instead of crashing.
- **App Check:** in DEBUG, the debug provider; in release, App Attest. The factory is set before `FirebaseApp.configure()` (`App/FirebaseBootstrap.swift`). App Check is **enforced** for AI Logic only, so without a valid token cloud coaching doesn't work. Firestore is unenforced, because the glasses can't get a token; its security rules protect the data (`docs/ARCHITECTURE.md` §6).
  - Create and register a debug token with `firebase appcheck:debugtokens:create --app <appId>`. The CLI keeps it in `~/.config/configstore/firebase-appcheck.json`.
  - Pass it to the app as the `FIRAAppCheckDebugToken` environment variable: in Xcode, in your *user* scheme's Run environment (user schemes live in git-ignored `xcuserdata`); from the command line, `SIMCTL_CHILD_FIRAAppCheckDebugToken=<token> xcrun simctl launch …`.
  - Never put the token in a shared scheme, a source file or a plist.
- **Apple Health:** the target has the HealthKit capability (`Kesta.entitlements`) and `UIBackgroundModes` `audio` and `location` (App Store Connect rejects `workout-processing` on iPhone; it is a watchOS mode). All HealthKit calls go through `Services/HealthService.swift`. Read permissions are private, so the app never claims to know what was granted; it shows heart rate only when a reading arrives. Simulated heart rate is never written to Health.
- **Remote Config** defaults are bundled (`Resources/RemoteConfigDefaults.plist`), so the first launch works offline. Keep them in sync with `firebase/remoteconfig.template.json`.
- **Backend config** (Firestore rules, Remote Config template, Auth providers) lives in `firebase/` and deploys with `firebase deploy --only firestore:rules,remoteconfig,auth --project <projectId>` from that folder. `.firebaserc` is git-ignored, so no project ID is committed.
- **Cost:** never trigger a cloud (Gemini) call without the user's OK. Debug builds default the Route (System check, later Settings → Developer) to **On device**, so nothing reaches Gemini unless someone picks Automatic or Cloud.

## Payments, analytics and crash reports

- **Keys** live in `ios/Kesta/Kesta/Resources/KestaKeys.plist`, which is **git-ignored**. Copy `ios/Tools/KestaKeys.example.plist` there. Without it the app runs with everything open and nothing measured.
- **Testing purchases** without App Store Connect: choose `Kesta.storekit` under Run → Options in your user scheme.
- **What needs Kesta Pro** is decided in one place, `AccessPolicy` in ProductKit. It never blocks a session that's running, and it lets the athlete train when the subscription can't be checked.
- **Events** are the closed list in `AnalyticsEvent`. Never add a health value, a fitness result, a location or anything the athlete wrote. When what's collected changes, update `docs/PRIVACY.md`, `PrivacyPolicyView.swift` and `PrivacyInfo.xcprivacy` together.
- **Sharing** follows the athlete's choice in Settings. Before they've made one it's on, except in the EEA, the UK, Switzerland and unknown regions, where it's off.

## Verification before "done"

1. `swift test --package-path ios/KestaKit` passes.
2. The app builds with no new warnings.
3. Run it in the Simulator and exercise the feature, including airplane mode for on-device paths. Capture and inspect screenshots.
4. Check the large Dynamic Type and dark mode previews.
