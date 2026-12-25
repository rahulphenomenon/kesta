// swift-tools-version: 6.4

import PackageDescription

/// Kesta's domain logic, kept out of the app target so it builds and tests fast with `swift test`.
///
/// Dependency direction (see docs/ARCHITECTURE.md §2):
/// - `TrainingKit` depends on nothing but Foundation.
/// - `SessionKit` depends on `TrainingKit`.
/// - `CoachKit` depends on `TrainingKit` and Firebase AI Logic.
/// - `ProductKit` depends on nothing but Foundation: what's free, what's measured, reminders.
/// - `TelemetryKit` depends on `ProductKit` and PostHog, and is the only target that knows PostHog.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "KestaKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v27),
        .macOS(.v27),
    ],
    products: [
        .library(name: "TrainingKit", targets: ["TrainingKit"]),
        .library(name: "SessionKit", targets: ["SessionKit"]),
        .library(name: "CoachKit", targets: ["CoachKit"]),
        .library(name: "ProductKit", targets: ["ProductKit"]),
        .library(name: "TelemetryKit", targets: ["TelemetryKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk", "13.2.0"..<"14.0.0"),
        // No traits: session replay, surveys and crash reporting aren't even compiled in.
        .package(url: "https://github.com/PostHog/posthog-ios", from: "4.8.0", traits: []),
    ],
    targets: [
        .target(
            name: "TrainingKit",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SessionKit",
            dependencies: ["TrainingKit"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "CoachKit",
            dependencies: [
                "TrainingKit",
                .product(name: "FirebaseAILogic", package: "firebase-ios-sdk"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "ProductKit",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "TelemetryKit",
            dependencies: [
                "ProductKit",
                .product(name: "PostHog", package: "posthog-ios"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ProductKitTests",
            dependencies: ["ProductKit"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "TrainingKitTests",
            dependencies: ["TrainingKit"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SessionKitTests",
            dependencies: ["SessionKit", "TrainingKit"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "CoachKitTests",
            dependencies: [
                "CoachKit",
                "TrainingKit",
                // Only for the manual cloud eval, which signs requests with an App Check debug token.
                .product(name: "FirebaseAppCheck", package: "firebase-ios-sdk"),
            ],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
