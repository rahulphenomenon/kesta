import FirebaseCrashlytics
import Foundation
import ProductKit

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

    /// What later reports say about the app's state, the same as analytics gets.
    func describe(_ context: AnalyticsContext) {
        for (key, value) in context.properties {
            switch value {
            case .string(let value): crashlytics.setCustomValue(value, forKey: key)
            case .int(let value): crashlytics.setCustomValue(value, forKey: key)
            case .bool(let value): crashlytics.setCustomValue(value, forKey: key)
            }
        }
    }

    /// Reports a failure that didn't crash. `code` is the service's own error number.
    func record(_ problem: AnalyticsEvent.Problem, code: Int) {
        crashlytics.record(error: NSError(domain: "kesta.\(problem.rawValue)", code: code))
    }

    /// Leaves a mark in the log of the next crash report, such as "session started".
    func leaveMark(_ name: StaticString) {
        crashlytics.log("\(name)")
    }
}
