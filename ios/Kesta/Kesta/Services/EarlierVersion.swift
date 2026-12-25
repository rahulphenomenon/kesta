import Foundation
import os
import UIKit

/// What a much earlier version of the app left on this iPhone when it was updated in place: its
/// settings, its files and its push registration. Kesta reads none of it, and "Delete all data"
/// has to mean everything, so it goes at the first launch. Two things carry over: a choice not to
/// share usage, and the fact that someone was here before, so Kai can say what happened.
///
/// Its scheduled notifications go too, in `ReminderService.removeUnknown()`.
struct EarlierVersion {
    private static let tidiedKey = "earlierVersion.tidied"
    private static let greetsKey = "earlierVersion.greets"

    private static let isUpdateKey = "earlierVersion.isUpdate"

    /// Settings only the earlier version wrote. None of these names is used by Kesta.
    private static let finishedSetupKey = "hasCompletedOnboarding"
    private static let sharesUsageKey = "analyticsEnabled"
    private static let otherKeys = [
        "currentOnboardingStep", "activeWorkoutState", "appUnitSystem", "appTheme", "hapticsEnabled", "audioCuesEnabled",
        "preferredWorkoutTime", "workoutRemindersEnabled", "reminderOffsetMinutes",
    ]
    /// Its database of route pictures, which show where someone trained.
    private static let databaseFiles = ["default.store", "default.store-shm", "default.store-wal", ".default_SUPPORT"]

    private let defaults: UserDefaults
    private let folder: URL
    private let logger = Logger(subsystem: "app.kesta", category: "EarlierVersion")

    init(defaults: UserDefaults = .standard, folder: URL = .applicationSupportDirectory) {
        self.defaults = defaults
        self.folder = folder
    }

    /// Whether Kai should say that this is a new version. Until there's a plan.
    var greets: Bool { defaults.bool(forKey: Self.greetsKey) }

    func greeted() { defaults.removeObject(forKey: Self.greetsKey) }

    /// Whether this iPhone had the earlier version, for as long as Kesta's data is here.
    var isUpdate: Bool { defaults.bool(forKey: Self.isUpdateKey) }

    /// Forgets there was one, when all data is deleted.
    func forget() {
        greeted()
        defaults.removeObject(forKey: Self.isUpdateKey)
    }

    /// The earlier version was registered for pushes, and Kesta has none. Needs the running app, so
    /// it can't be part of `tidyUp`, which comes before there is one.
    func stopPushes() {
        if greets { UIApplication.shared.unregisterForRemoteNotifications() }
    }

    /// Clears up once. Call before anything opens Firestore, PostHog or the preferences.
    ///
    /// `projectID` and `analyticsKey` are the ones in use now: only other projects' caches go.
    func tidyUp(projectID: String?, analyticsKey: String?, bundleID: String?) {
        guard !defaults.bool(forKey: Self.tidiedKey) else { return }

        if defaults.bool(forKey: Self.finishedSetupKey) {
            defaults.set(true, forKey: Self.greetsKey)
            defaults.set(true, forKey: Self.isUpdateKey)
        }
        // Someone who said no stays out. A yes doesn't carry over: what's shared has changed.
        if defaults.object(forKey: Self.sharesUsageKey) as? Bool == false {
            Preferences.keepUsagePrivate(in: defaults)
        }

        var stale = Self.databaseFiles.map { folder.appending(path: $0) }
        if let projectID {
            // Firestore keeps "<app name>/<project>", and "<project>.<database>" for a named one.
            for app in contents(of: folder.appending(path: "firestore")) {
                stale += contents(of: app).filter { $0.lastPathComponent != projectID && !$0.lastPathComponent.hasPrefix(projectID + ".") }
            }
        }
        if let analyticsKey, let bundleID {
            // PostHog keeps "<bundle ID>/<project key>".
            stale += contents(of: folder.appending(path: bundleID)).filter { $0.lastPathComponent.hasPrefix("phc_") && $0.lastPathComponent != analyticsKey }
        }
        // Everything is tried; what couldn't go (the phone is still locked, say) goes next time.
        guard stale.map(remove).allSatisfy(\.self) else { return }
        for key in [Self.finishedSetupKey, Self.sharesUsageKey] + Self.otherKeys { defaults.removeObject(forKey: key) }
        defaults.set(true, forKey: Self.tidiedKey)
    }

    private func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// Whether the file is gone, or was never there.
    private func remove(_ url: URL) -> Bool {
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch CocoaError.fileNoSuchFile {
            return true
        } catch {
            logger.error("Couldn't remove an old file: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }
}
