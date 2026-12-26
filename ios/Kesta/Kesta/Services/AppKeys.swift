import Foundation
import os

/// Keys for the services Kesta pays with and measures through, read from `KestaKeys.plist`. The
/// file is git-ignored, like the Firebase one; `KestaKeys.example.plist` shows its shape. These
/// are client keys, safe to ship, but they name accounts that don't belong in the repo.
///
/// Without the file Kesta still runs: nothing is sold (so everything is open), and nothing is
/// measured. `ios/Tools/release.sh` refuses to build a release without it.
struct AppKeys: Equatable {
    var revenueCat: String?
    var postHog: String?
    var postHogHost = "https://us.i.posthog.com"

    static func load(from bundle: Bundle = .main) -> AppKeys {
        guard let url = bundle.url(forResource: "KestaKeys", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] else {
            Logger(subsystem: "app.kesta", category: "Keys").notice("No KestaKeys.plist: payments and analytics are off")
            return AppKeys()
        }
        var keys = AppKeys(revenueCat: filled(values["RevenueCatAPIKey"]), postHog: filled(values["PostHogProjectToken"]))
        if let host = filled(values["PostHogHost"]), host.hasPrefix("https://") { keys.postHogHost = host }
        return keys
    }

    private static func filled(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty, !value.hasPrefix("YOUR_") else { return nil }
        return value
    }
}
