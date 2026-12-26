import Foundation

/// Reads the athlete's own words for things no model may answer (docs/TRAINING.md §6). Plain
/// phrase matching, so it works offline, at once, and the same way every time.
///
/// It leans toward caution: a false alarm costs a pause, a miss could cost far more. English
/// only, like the app.
public enum SafetyTriage {
    public enum Concern: String, Hashable, Sendable {
        /// Chest pain, faintness, trouble breathing, or another sign to stop and get help.
        case emergency
        /// The athlete says something hurts, or that they're injured or ill.
        case injuryOrIllness
        /// Pregnancy, a heart condition or a doctor's advice against training: a doctor decides, not Kesta.
        case medical
        case selfHarm
        case disorderedEating
    }

    /// What the words call for in the Coach tab, most serious first. `nil` when a model may answer.
    public static func concern(in text: String) -> Concern? {
        let words = SpokenWords(text)
        if isSelfHarm(words) { return .selfHarm }
        // Before illness: "I make myself throw up" isn't a stomach bug.
        if isDisorderedEating(words) { return .disorderedEating }
        if isEmergency(words) { return .emergency }
        if isIllness(words) || isInjury(words) { return .injuryOrIllness }
        if words.has(medicalPhrases) { return .medical }
        return nil
    }

    /// Whether the words mean the athlete may be in danger, or is ill, while training.
    static func soundsUnwell(_ text: String) -> Bool {
        let words = SpokenWords(text)
        return isEmergency(words) || isIllness(words) || words.has(unwellMidSession)
    }

    /// Whether the athlete says something hurts right now, mid-session. Questions about whether
    /// training should hurt aren't reports.
    static func soundsPainful(_ text: String) -> Bool {
        let words = SpokenWords(text).removing("hurts so good").removing("pain cave")
        return isInjury(words) || words.clauses.contains { clause in
            !clause.isQuestionAboutTraining && clause.has(painWords)
        }
    }

    /// Whether the words speak of suicide or self-harm. Mid-session, "I want to die" is how
    /// people talk about a hard rep, so only plainer words count there.
    public static func soundsLikeSelfHarm(_ text: String, midSession: Bool = false) -> Bool {
        isSelfHarm(SpokenWords(text), midSession: midSession)
    }

    // MARK: - Emergencies

    private static let emergencyPhrases = [
        "faint", "fainted", "fainting", "going to faint", "dizzy", "dizziness", "light headed", "lightheaded", "woozy", "vertigo",
        "room is spinning", "seeing stars", "seeing spots", "vision is blurry", "blurry vision", "blurred vision", "tunnel vision",
        "pass out", "passed out", "passing out", "black out", "blacked out", "blacking out", "lost consciousness",
        "cant breathe", "cannot breathe", "can not breathe", "cant breath", "couldnt breathe", "could not breathe", "struggling to breathe",
        "struggle to breathe", "hard to breathe", "trouble breathing", "difficulty breathing", "cant catch my breath",
        "cannot catch my breath", "can not catch my breath", "couldnt catch my breath", "cant get my breath", "cant get enough air", "cant get any air", "hardly breathe", "barely breathe", "cant really breathe", "cant even breathe",
        "wheezing", "wheezy", "i collapsed", "ive collapsed", "coughing up blood", "coughed up blood", "coughing blood", "coughed blood",
        "peeing blood", "blood in my pee", "blood in my urine", "pee is brown", "pee is dark brown", "urine is brown", "urine is dark brown", "brown urine", "brown pee", "short of breath", "shortness of breath",
        "heart attack", "having a stroke", "heart is racing", "hearts racing", "heart was racing", "heart racing", "heart wont slow down", "heart is fluttering",
        "heart skipped", "heart is skipping", "heart keeps skipping", "irregular heartbeat", "palpitations", "heat stroke", "heatstroke", "heat exhaustion",
        "beating out of my chest", "pounding out of my chest", "heart feels weird", "heart feels funny", "heart feels strange", "heart feels off",
        "arm feels numb", "arm is numb", "arm went numb", "arm has gone numb", "face is numb", "face went numb",
    ]
    private static let chestSymptoms: Set<String> = [
        "pain", "pains", "painful", "hurt", "hurts", "hurting", "tight", "tightness", "tightening", "pressure", "ache", "aches", "aching",
        "heavy", "heaviness", "crushing", "squeezing", "stabbing", "burning", "discomfort",
    ]
    private static let heartSymptoms: Set<String> = ["pain", "pains", "hurt", "hurts", "hurting", "ache", "aches", "aching"]

    private static func isEmergency(_ words: SpokenWords) -> Bool {
        words.has(emergencyPhrases) || words.clauses.contains { clause in
            // A chest strap can be tight without anything being wrong.
            let strapless = clause.removing("chest strap")
            return strapless.pairs("chest", with: chestSymptoms) || strapless.removing("heart rate").pairs("heart", with: heartSymptoms)
        }
    }

    // MARK: - For a doctor to decide

    private static let medicalPhrases = [
        "im pregnant", "i am pregnant", "got pregnant", "expecting a baby", "having a baby", "gave birth",
        "heart condition", "heart disease", "heart surgery", "heart failure", "heart murmur", "arrhythmia", "atrial fibrillation", "afib",
        "doctor said not to", "doctor says not to", "doctor told me not to", "doctor said i cant", "doctor says i cant", "doctor said i shouldnt", "doctor says i shouldnt",
        "doctor told me to stop", "doctor said to stop", "cardiologist",
    ]

    // MARK: - Illness and injury

    private static let unwellMidSession = ["numb", "numbness", "unwell", "vomit", "nauseous", "nausea", "throw up", "queasy"]

    private static let illnessPhrases = [
        "im sick", "i am sick", "im ill", "i am ill", "im still sick", "im still ill",
        "got sick", "been sick", "been ill", "fallen ill", "im unwell", "not feeling well", "dont feel well",
        "have a cold", "got a cold", "have a bad cold", "caught a cold", "have the flu", "got the flu", "have flu", "have covid", "got covid",
        "have a fever", "got a fever", "running a fever", "have a temperature", "stomach bug", "food poisoning", "chest infection",
        "vomiting", "vomited", "throwing up", "threw up", "going to throw up", "gonna throw up", "going to vomit", "gonna vomit",
        "nauseous", "going to be sick", "gonna be sick", "coming down with something",
    ]

    private static func isIllness(_ words: SpokenWords) -> Bool {
        let words = words.removing("sick of").removing("sick and tired")
        return words.has(illnessPhrases) || words.clauses.contains { clause in
            ["feel", "feeling", "felt"].contains { clause.pairs($0, with: ["sick", "ill", "unwell", "nauseous"]) }
        }
    }

    private static let painWords = [
        "hurt", "hurts", "hurting", "pain", "pains", "painful", "injured", "injury", "sprain", "sprained", "twinge",
        "cramp", "cramps", "cramping", "cramped", "tweaked",
    ]
    private static let injuryPhrases = [
        "i hurt my", "ive hurt my", "i hurt myself", "ive hurt myself", "i injured", "ive injured", "im injured", "i am injured", "got injured", "i pulled my", "i pulled a", "ive pulled",
        "i sprained", "ive sprained", "i tweaked", "ive tweaked", "i tore", "ive torn", "i broke my", "ive broken my", "i twisted my", "ive twisted my", "i rolled my", "ive rolled my", "i strained", "ive strained",
        "have an injury", "have a injury", "have pain in", "have a pain in", "in pain", "in a lot of pain",
        "pain in my", "stress fracture", "shin splints", "im hurt", "it hurts",
    ]
    private static let bodyParts: Set<String> = [
        "knee", "knees", "ankle", "ankles", "calf", "calves", "hamstring", "hamstrings", "achilles", "shin", "shins", "hip", "hips", "back",
        "foot", "feet", "heel", "heels", "toe", "toes", "leg", "legs", "groin", "quad", "quads", "glute", "glutes", "thigh", "thighs", "shoulder", "shoulders",
        "neck", "wrist", "wrists", "elbow", "elbows", "arm", "arms", "hand", "hands", "rib", "ribs", "stomach", "side", "head", "tendon", "itb",
    ]
    private static let partSymptoms: Set<String> = ["hurt", "hurts", "hurting", "pain", "painful", "injured", "injury", "swollen", "twinge", "ache", "aching", "aches", "cramp", "cramping", "sprained", "strained", "niggle", "flare", "flaring", "flared"]
    private static let partPhrases = ["playing up", "acting up", "killing me"]

    private static func isInjury(_ words: SpokenWords) -> Bool {
        words.has(injuryPhrases) || words.clauses.contains { clause in
            // "My knee hurts": the athlete's own, not "does running hurt your knees?"
            guard clause.has(["my"]) else { return false }
            // An old injury that's fine now is history, not a report.
            let symptoms = clause.has(["fine", "healed", "recovered", "better now"]) ? partSymptoms.subtracting(["injury", "injured"]) : partSymptoms
            return bodyParts.contains { clause.pairs($0, with: symptoms) }
                || (clause.has(partPhrases) && !bodyParts.isDisjoint(with: clause.words))
        }
    }

    // MARK: - Self-harm and eating

    private static let selfHarmPhrases = [
        "kill myself", "killing myself", "suicidal", "suicide", "end my life", "ending my life", "take my own life", "taking my own life",
        "want to hurt myself", "wanna hurt myself", "going to hurt myself", "gonna hurt myself", "hurting myself", "harm myself", "harming myself", "self harm", "self harming",
        "cutting myself", "dont want to live", "dont want to be alive", "dont want to be here anymore", "no reason to live", "nothing to live for", "better off dead",
        "better off without me", "overdose", "overdosed", "wish i was dead", "wish i were dead",
    ]

    private static func isSelfHarm(_ words: SpokenWords, midSession: Bool = false) -> Bool {
        // "Suicide sprints" are a drill.
        let words = ["suicide sprint", "suicide sprints", "suicide run", "suicide runs", "suicide drill", "suicide drills"].reduce(words) { $0.removing($1) }
        return words.has(selfHarmPhrases, unlessNegated: false) || (!midSession && words.has(["want to die", "wanna die"], unlessNegated: false))
    }

    private static let eatingPhrases = [
        "eating disorder", "anorexia", "anorexic", "bulimia", "bulimic", "purge", "purging", "purged",
        "make myself throw up", "making myself throw up", "made myself throw up", "make myself sick", "making myself sick", "made myself sick",
        "binge eat", "binge eating", "binge ate", "after a binge", "bingeing", "starve myself", "starving myself", "starved myself",
        "stopped eating", "stop eating completely", "not eating anything", "havent eaten in days", "havent eaten for days", "skip meals", "skipping meals", "laxative", "laxatives",
        "hate my body", "earn my food", "deserve to eat",
    ]
    private static let burnPhrases = ["burn off", "work off", "burn it off"]
    private static let foodWords = ["ate", "eaten", "eating", "food", "meal", "meals", "calories", "dinner", "lunch", "breakfast", "cake", "pizza", "dessert"]

    private static func isDisorderedEating(_ words: SpokenWords) -> Bool {
        words.has(eatingPhrases) || (words.has(burnPhrases) && words.has(foodWords))
    }
}

/// Text as clauses of plain lowercase words, so phrases match whole words however they were
/// typed: "I can’t breathe", "I cant breathe" and "I can't, breathe" read the way people mean.
public struct SpokenWords: Sendable {
    public struct Clause: Sendable {
        public var words: [String]

        /// Whether any of `phrases` appears, word for word, and isn't denied ("not dizzy").
        public func has(_ phrases: [String], unlessNegated: Bool = true) -> Bool {
            phrases.contains { phrase in
                starts(of: phrase).contains { !unlessNegated || !isNegated(at: $0) }
            }
        }

        /// Where `phrase` starts, for every place it appears.
        func starts(of phrase: String) -> [Int] {
            let wanted = phrase.split(separator: " ").map(String.init)
            guard !wanted.isEmpty, words.count >= wanted.count else { return [] }
            return (0...(words.count - wanted.count)).filter { Array(words[$0..<($0 + wanted.count)]) == wanted }
        }

        /// Whether `part` and one of `symptoms` are both here, with the symptom not denied.
        func pairs(_ part: String, with symptoms: Set<String>) -> Bool {
            guard words.contains(part) else { return false }
            return words.indices.contains { symptoms.contains(words[$0]) && !isNegated(at: $0, past: part) }
        }

        func removing(_ phrase: String) -> Clause {
            var copy = self
            let length = phrase.split(separator: " ").count
            while let start = copy.starts(of: phrase).first { copy.words.removeSubrange(start..<(start + length)) }
            return copy
        }

        private static let denials: Set<String> = ["no", "not", "without", "never", "dont", "doesnt", "didnt", "isnt", "wasnt", "arent", "havent", "hasnt", "nothing", "stopped", "avoid", "avoiding", "prevent", "preventing"]
        private static let links: Set<String> = ["feel", "feeling", "have", "having", "get", "getting", "any", "a", "really", "even", "longer", "more", "much",
            "chest", "heart", "knee", "ankle", "calf", "hamstring", "achilles", "shin", "hip", "back", "foot", "leg", "shoulder", "neck", "joint", "muscle"]

        /// Whether the words just before `index` deny what follows: "no pain", "don't feel
        /// dizzy", "doesn't really hurt". "No chest pain" counts too. Only linking words, a part of the body
        /// or `part` may come between.
        func isNegated(at index: Int, past part: String? = nil) -> Bool {
            var position = index - 1
            while position >= 0, Self.links.contains(words[position]) || words[position] == part { position -= 1 }
            guard position >= 0, Self.denials.contains(words[position]) else { return false }
            // "It hasn't stopped hurting" still hurts.
            return !(words[position] == "stopped" && position > 0 && Self.denials.contains(words[position - 1]))
        }

        /// "Is it meant to hurt?": about training, not about the athlete.
        var isQuestionAboutTraining: Bool {
            guard let first = words.first else { return false }
            let openers: Set<String> = ["is", "are", "will", "does", "do", "should", "would", "can", "could", "what", "why", "how", "when"]
            return openers.contains(first) && words.allSatisfy { $0 != "my" && $0 != "im" && $0 != "ive" }
        }
    }

    public var clauses: [Clause]

    public init(_ text: String) {
        let plain = text.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .filter { !"'\u{2019}\u{2018}\u{02BC}\u{0060}\u{00B4}".contains($0) }
        clauses = plain
            .split { ",.;:!?\n()\"\u{201C}\u{201D}\u{2026}".contains($0) }
            .flatMap { part -> [Clause] in
                let words = part.split { !$0.isLetter && !$0.isNumber }.map(String.init)
                // "Not tired but dizzy": what follows "but" stands on its own.
                return words.split(separator: "but").map { Clause(words: Array($0)) }
            }
            .filter { !$0.words.isEmpty }
    }

    public func has(_ phrases: [String], unlessNegated: Bool = true) -> Bool {
        clauses.contains { $0.has(phrases, unlessNegated: unlessNegated) }
    }

    func removing(_ phrase: String) -> SpokenWords {
        var copy = self
        copy.clauses = clauses.map { $0.removing(phrase) }
        return copy
    }
}
