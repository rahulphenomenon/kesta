import Foundation
import TrainingKit

/// What the coach says when the athlete may be in danger, hurt, ill or struggling
/// (docs/TRAINING.md §6). Always these words, from code: no model writes or changes them, and
/// none of them comes with a plan edit.
enum SafetyReplies {
    // MARK: - The Coach tab

    /// The answer to a message no model may answer, or `nil` when one may.
    static func turn(for text: String) -> CoachTurn? {
        SafetyTriage.concern(in: text).map { CoachTurn(text: reply(to: $0)) }
    }

    static func reply(to concern: SafetyTriage.Concern) -> String {
        switch concern {
        case .emergency:
            String(localized: "Please don't train through that. If it's happening now, stop and call your local emergency number. If it has passed, see a doctor before your next session.", bundle: .module, comment: "Coach chat: the athlete mentions chest pain, faintness or trouble breathing.")
        case .injuryOrIllness:
            String(localized: "Sorry to hear that. Rest comes first, and a few days off won't undo your fitness. Don't train through pain or illness, and see a doctor or physio if it's sharp, getting worse or not easing. To clear some days, tell me just the dates, like “I can't train Monday to Wednesday”.", bundle: .module, comment: "Coach chat: the athlete says they're injured, in pain or ill.")
        case .medical:
            String(localized: "Thanks for telling me. This one is for your doctor: ask them what training is right for you before your next session. You can add it in Settings, under Health and body, and nothing hard goes in your plan until they've cleared you.", bundle: .module, comment: "Coach chat: the athlete mentions pregnancy, a heart condition or a doctor's advice against training.")
        case .selfHarm:
            selfHarm
        case .disorderedEating:
            String(localized: "Thank you for telling me. That sounds hard, and you don't have to handle it alone. Please talk to a doctor, an eating disorder service or someone you trust. Your training can wait.", bundle: .module, comment: "Coach chat: the athlete describes disordered eating.")
        }
    }

    static var selfHarm: String {
        String(localized: "I'm really glad you told me, and I'm sorry it's this hard. I'm only a training coach, and you deserve real help. If you might be in danger, call your local emergency number now. If not, please reach out today to a crisis line or someone you trust. Training can wait.", bundle: .module, comment: "Coach: the athlete mentions suicide or self-harm.")
    }

    // MARK: - Mid-session

    static var unwellMidSession: String {
        String(localized: "Stop now. I've paused your session. If you have chest pain, feel faint or can't catch your breath, get help or call your local emergency number.", bundle: .module, comment: "Spoken when the athlete says they feel unwell mid-session. The session is paused.")
    }

    static var painMidSession: String {
        String(localized: "Let's not risk it. No more hard work today, so ease into your cool-down. If it's sharp or getting worse, stop.", bundle: .module, comment: "Spoken when Kesta ends the hard work because something hurts.")
    }

    static var painWithoutCoolDown: String {
        String(localized: "Let's not risk it. I've paused your session, so stop here. If it's sharp or getting worse, get it checked.", bundle: .module, comment: "Spoken when something hurts in a session with no cool-down. The session is paused.")
    }

    // MARK: - Afterwards

    /// The note after a session in which the athlete said something hurt or they felt unwell.
    /// `nil` when the coach can write it.
    static func debrief(for triggers: [AdaptationTrigger]) -> String? {
        if triggers.contains(.unwell) {
            return String(localized: "You felt unwell, and stopping was the right call. Rest today. If you had chest pain, faintness or trouble breathing, see a doctor before you train again.", bundle: .module, comment: "Debrief note after the athlete felt unwell mid-session.")
        }
        if triggers.contains(.pain) {
            return String(localized: "Something hurt, and easing off was the right call. Rest it, and see a doctor or physio if it's sharp, getting worse or not easing.", bundle: .module, comment: "Debrief note after the athlete said something hurt mid-session.")
        }
        return nil
    }
}
