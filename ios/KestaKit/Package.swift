// swift-tools-version: 6.4

import PackageDescription

/// Kesta's domain logic, kept out of the app target so it builds and tests fast with `swift test`.
///
/// Dependency direction (see docs/ARCHITECTURE.md §2):
/// - `TrainingKit` depends on nothing but Foundation.
/// - `SessionKit` depends on `TrainingKit`.
/// - `CoachKit` depends on `TrainingKit` and Firebase AI Logic.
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
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk", "13.2.0"..<"14.0.0"),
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
