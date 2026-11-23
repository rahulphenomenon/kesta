import Observation

/// Whether the app is in the foreground, from the scene phase. Apple's on-device model is
/// limited in the background, so the router skips it there (docs/ARCHITECTURE.md §4.1).
@MainActor
@Observable
final class AppActivity {
    var isForeground = true
}
