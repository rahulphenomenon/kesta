import FirebaseCrashlytics
import Foundation

/// Crash reports, through Firebase Crashlytics. Collection is off in Info.plist and turned on
/// here, so nothing is sent before the athlete's choice is known. Reports carry the account's
/// random ID and never a health value: only fixed names go in, from this file's callers.
@MainActor
final class CrashReporter {
    private let crashlytics = Crashlytics.crashlytics()

    func setSharing(_ on: Bool) {
        #if DEBUG
        crashlytics.setCrashlyticsCollectionEnabled(false)
        #else
        crashlytics.setCrashlyticsCollectionEnabled(on)
        // Reports gathered while sharing was off are never sent.
        if !on { crashlytics.deleteUnsentReports() }
        #endif
    }

    func identify(_ accountID: String?) {
        crashlytics.setUserID(accountID)
    }

    /// Leaves a mark in the log of the next crash report, such as "session started".
    func leaveMark(_ name: StaticString) {
        crashlytics.log("\(name)")
    }
}
