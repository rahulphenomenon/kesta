import Foundation

/// Kesta's copy rules (docs/PRODUCT.md §8), applied to every model-written line before it
/// can reach the UI. A line that breaks them is rejected and the router moves on.
public enum CopyRules {
    /// Returns the cleaned line, or `nil` if it breaks the rules.
    ///
    /// - Parameters:
    ///   - maxWords: the longest acceptable line.
    ///   - allowsDigits: `false` for lines that must not state any number. A model can't invent a
    ///     measurement if it can't write digits.
    public static func validatedLine(_ raw: String, maxWords: Int, allowsDigits: Bool) -> String? {
        let line = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        guard !line.contains("!") else { return nil }
        guard !line.contains(where: \.isNewline) else { return nil }
        if !allowsDigits, line.contains(where: \.isNumber) { return nil }
        let words = line.split(whereSeparator: \.isWhitespace)
        guard words.count <= maxWords else { return nil }
        return line
    }

    /// Returns the cleaned text of up to `maxSentences` sentences, or `nil` if it breaks the rules.
    public static func validatedText(_ raw: String, maxSentences: Int, maxWords: Int, allowsDigits: Bool) -> String? {
        guard let text = validatedLine(raw, maxWords: maxWords, allowsDigits: allowsDigits) else { return nil }
        var sentences = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { _, _, _, _ in sentences += 1 }
        guard (1...maxSentences).contains(sentences), text.last.map({ ".?".contains($0) }) == true else { return nil }
        return text
    }

    /// Kesta coaches cardio. A line about strength or muscle is off-topic, so it's rejected.
    static func mentionsStrength(_ text: String) -> Bool {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: ["strength", "stronger", "muscle", "muscles", "muscular"])
    }

    /// Formats a model's sentence: a capital first letter and a closing full stop. Wording is
    /// left untouched.
    static func asSentence(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return text }
        text.replaceSubrange(text.startIndex...text.startIndex, with: String(first).uppercased())
        if let last = text.last, !".?!".contains(last) { text.append(".") }
        return text
    }

    /// Whether a line talks about an event. A model that mentions one for an athlete who has
    /// none has invented it, so the line is rejected.
    static func mentionsEvent(_ text: String) -> Bool {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: ["event", "events", "race", "races", "racing", "competition", "marathon", "sportive"])
    }
}

