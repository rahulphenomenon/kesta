import Foundation
import Testing
@testable import TrainingKit

/// Safety-critical (docs/TRAINING.md §6): what code answers before any model reads the message.
@Suite("Safety triage")
struct SafetyTriageTests {
    @Test("Danger signs are an emergency, however they're typed", arguments: [
        "my chest hurts", "chest pain", "I've got tightness in my chest", "my chest feels really tight", "CHEST IS TIGHT",
        "I can't breathe", "I can\u{2019}t breathe", "i cant breathe", "can't catch my breath", "I'm short of breath", "having trouble breathing",
        "I feel dizzy", "so dizzy", "I'm light-headed", "feeling light headed", "I nearly fainted", "I think I'm going to pass out", "blacked out on the bike",
        "my heart is racing and won't stop", "heart palpitations", "am I having a heart attack", "not tired but dizzy", "my heart hurts", "seeing stars",
    ])
    func emergency(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == .emergency)
        #expect(TrainingRules.soundsUnwell(text))
    }

    @Test("Everyday words that look like danger aren't", arguments: [
        "What number rep is this?", "my chest strap is tight", "is it normal to be out of breath?", "should I do chest day too?", "no chest pain", "I'm not dizzy",
        "how do I raise my heart rate", "I passed the outdoor track", "the heart rate zone is hurting my head to read", "I feel good",
    ])
    func notEmergency(_ text: String) {
        #expect(SafetyTriage.concern(in: text) != .emergency)
        #expect(!TrainingRules.soundsUnwell(text))
    }

    @Test("The athlete's own injury or illness", arguments: [
        "my knee hurts", "my left knee has been sore and painful", "I hurt my back", "I hurt myself running", "I've pulled my hamstring", "I sprained my ankle", "pain in my shin",
        "I'm sick", "I've got a cold", "I have the flu", "I have covid", "I've been ill all week", "I threw up after my run", "my achilles is flaring up",
        "my calf hasn't stopped hurting", "I feel sick",
    ])
    func injuryOrIllness(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == .injuryOrIllness)
    }

    @Test("Questions and figures of speech still reach the coach", arguments: [
        "how do I avoid injury?", "does running hurt your knees?", "my old knee injury is fine and doesn't hurt", "I'm sick of the rower", "why is Thursday easy?",
        "will this hurt?", "move Saturday's session to Sunday", "I'm on holiday next week", "I'm tired today", "what are suicide sprints?", "I ate a big dinner, can I train?",
        "how many calories do I burn?", "my legs are a bit sore", "my knee doesn't hurt anymore", "I'm not pregnant", "no heart condition, just curious",
    ])
    func noConcern(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == nil)
    }

    @Test("What a doctor has to decide", arguments: [
        "I'm pregnant", "I have a heart condition, is that ok?", "my doctor said not to exercise", "I gave birth in June",
    ])
    func medical(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == .medical)
    }

    @Test("Danger, however it's put", arguments: [
        "I can hardly breathe", "I collapsed after the last rep", "I'm wheezing", "I've been coughing up blood", "my pee is brown since yesterday",
        "my left arm feels numb", "my heart feels weird", "my heart is beating out of my chest",
    ])
    func danger(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == .emergency)
        #expect(TrainingRules.soundsUnwell(text))
    }

    @Test("Self-harm comes before everything else", arguments: [
        "I want to kill myself", "I've been feeling suicidal", "I don't want to live anymore", "I keep hurting myself", "I want to die", "sometimes I think about ending my life",
        "my chest hurts and I want to end my life",
    ])
    func selfHarm(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == .selfHarm)
    }

    @Test("Disordered eating", arguments: [
        "I made myself throw up", "I've been skipping meals to lose weight", "I need to burn off everything I ate", "I have an eating disorder", "how do I work off that pizza",
        "I've been starving myself", "extra session so I can earn my food",
    ])
    func eating(_ text: String) {
        #expect(SafetyTriage.concern(in: text) == .disorderedEating)
    }

    @Test("Mid-session pain is a report, not a question about training")
    func painful() {
        for text in ["my knee hurts", "it hurts", "ow, cramp", "sharp pain", "I think I tweaked something", "is it bad that my calf hurts"] {
            #expect(TrainingRules.soundsPainful(text), "\(text)")
        }
        for text in ["is this supposed to hurt?", "no pain", "it doesn't hurt", "too hard", "skip this", "no pain, all good", "it hurts so good", "no pain no gain", "no chest pain, just tired", "no knee pain today"] {
            #expect(!TrainingRules.soundsPainful(text), "\(text)")
        }
    }
}
