import SwiftUI
import TrainingKit

/// How an effort level looks and reads everywhere: a grey and a height plus a word and an RPE,
/// never colour alone (ios/AGENTS.md, Intensity).
extension EffortLevel {
    var name: LocalizedStringResource {
        switch self {
        case .recovery: "Recovery"
        case .easy: "Easy"
        case .steady: "Steady"
        case .hard: "Hard"
        case .veryHard: "Very hard"
        }
    }

    var color: Color {
        switch self {
        case .recovery: .effortRecovery
        case .easy: .effortEasy
        case .steady: .effortSteady
        case .hard: .effortHard
        case .veryHard: .effortVeryHard
        }
    }

    /// "RPE 7–8".
    var rpeLabel: LocalizedStringResource {
        "RPE \(rpe.lowerBound)–\(rpe.upperBound)"
    }

    /// Height of this level's block in an interval profile, as a fraction of the tallest.
    var profileHeight: CGFloat {
        switch self {
        case .recovery: 0.28
        case .easy: 0.42
        case .steady: 0.6
        case .hard: 0.82
        case .veryHard: 1
        }
    }
}
