# Kesta iOS: Engineering Rules

Applies to everything under `ios/`. Read the root [`AGENTS.md`](../AGENTS.md) hard rules and [`docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md) first.

## Stack

- **Language and platform:** Swift 6 language mode with strict concurrency. iOS 27.0 deployment target, which Firebase's `GeminiLanguageModel` requires. Built with Xcode 27.
- **Frameworks:** SwiftUI and Observation (`@Observable`); no UIKit unless a framework requires it. FoundationModels runs through Firebase AI Logic only, never directly.
- **Dependencies:** SPM only. Firebase Apple SDK **13.2.0 or later, up to the next major version**. Products: `FirebaseAILogic`, `FirebaseAppCheck`, `FirebaseAuth`, `FirebaseFirestore`, `FirebaseRemoteConfig`.
- **AI:** Apple's `LanguageModelSession`, with either `SystemLanguageModel.default` (on-device) or Firebase's `GeminiLanguageModel` (cloud), chosen by `HybridRouter` (see `docs/ARCHITECTURE.md` §4.3–4.4).
- **Don't follow the legacy pages.** Firebase's older "hybrid/ios" page shows the removed 12.x `HybridModel` API, so don't use it.
- **Structured output:** Apple `@Generable` DTOs in `CoachKit`. Add nothing else without a strong reason, and record it in `docs/HACKATHONS.md` disclosures.
- **Modules:** domain logic goes in the local package `ios/KestaKit` (`TrainingKit`, `SessionKit`, `CoachKit`); UI and services go in the `Kesta` app target. `TrainingKit` imports Foundation only.

## Commands

```bash
# Package tests (fast, no simulator)
swift test --package-path ios/KestaKit

# App build
xcodebuild -project ios/Kesta.xcodeproj -scheme Kesta \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' build

# App tests
xcodebuild -project ios/Kesta.xcodeproj -scheme Kesta \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' test
```

The primary Simulator is **iPhone 18 Pro, iOS 27.2**. This Mac has Apple Intelligence, so the Simulator runs the on-device model. Also check the smallest supported phone (iPhone 17e) for layout.

## Code conventions

- **Architecture:** each feature folder holds its views plus one `@Observable` feature model. Views stay thin; logic lives in models and KestaKit. No singletons: inject dependencies through a single `AppEnvironment` passed into SwiftUI with `.environment`.
- **Concurrency:** UI models are `@MainActor`. Domain types are `Sendable` value types. Use `async/await` and `AsyncStream`, never completion handlers or Combine. No `Task.detached` without a comment explaining why.
- **Errors:** typed errors per module. Never `try!` or force-unwrap outside tests. Every failure the user can feel gets a designed state (copy and recovery action), not an alert dump.
- **AI calls:** go only through the `Coach` protocol. Every call site handles `CoachResult.source` (show the badge) and the fallback path. Nothing from a model reaches the UI without passing `TrainingRules`.
- **Honest data:** values with provenance use `Measured<T>`. A view that shows a heart rate, zone or VO2 max must render its provenance (measured, estimated or demo).
- **Logging:** use `Logger(subsystem: "app.kesta", category: …)`. Never log health values or prompts at `.public` privacy.
- **Strings:** all user-facing copy goes in the String Catalog (`Localizable.xcstrings`), in the voice from `docs/PRODUCT.md` §8. No exclamation marks.
- **Previews:** every screen has `#Preview`s for its main states (empty, loaded, error, large Dynamic Type, dark mode), using `FakeCoach` and fixture data.

## UI quality bar

- **Native iOS 27:** NavigationStack, the system tab bar, sheets with detents. Liquid Glass for navigation chrome only, never on content.
- **Design system:** use `DesignSystem` tokens for color, type, spacing and the intensity scale. No raw hex colors or magic numbers in feature code.
- **Intensity:** always shown as a color *plus* an effort word or RPE number, never color alone.
- **Accessibility:**
  - Dynamic Type up to AX5 without truncating key data.
  - VoiceOver labels and grouping on every control and data view.
  - Reduce Motion respected.
  - Hit targets of 44 pt or more, and 60 pt or more for in-session controls.
- **Session screen:** readable at arm's length. Monospaced digits for timers. No layout jumps when digits change.
- **Skills:** before calling a screen done, run it past the `swiftui-pro` checklist and an `ios-design` / `impeccable` critique, and fix what they find.

## Firebase setup

- `GoogleService-Info.plist` is **git-ignored**. Place it at `ios/Kesta/GoogleService-Info.plist` locally. The app must fail with a clear message, not a crash, if it's missing.
- **App Check:** in DEBUG, `AppCheckDebugProviderFactory` (set it before `FirebaseApp.configure()`); in release, App Attest. The debug token is registered in the Firebase console and never committed.
- **Remote Config** defaults are bundled (`RemoteConfigDefaults.plist`), so the first launch works offline.

## Verification before "done"

1. `swift test --package-path ios/KestaKit` passes.
2. The app builds with no new warnings.
3. Run it in the Simulator and exercise the feature, including airplane mode for on-device paths. Capture and inspect screenshots.
4. Check the large Dynamic Type and dark mode previews.
5. Update `docs/PLAN.md` status.
