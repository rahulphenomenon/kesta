import Foundation

/// Deterministic copy used when no model answers. Localized in CoachKit's String Catalog.
enum CoachTemplates {
    static var greeting: String {
        String(localized: "Ready when you are.", bundle: .module, comment: "Coach greeting used when no AI model is available.")
    }

    static var planFit: String {
        String(localized: "Every session fits the days and time you have.", bundle: .module, comment: "Second sentence of the plan's explanation when no AI model planned it.")
    }
}

