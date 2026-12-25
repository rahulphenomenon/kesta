import Foundation

/// What a chat reply may state: only what code wrote for it. The athlete's own words are never
/// facts, so "my VO2 max is 60, right?" can't be confirmed.
struct CoachFacts: Sendable {
    /// The tools' own text.
    var text: String
    /// The VO2 max values among them: measured, estimated or the target.
    var fitness: Set<Double> = []
    /// Dates code printed for the model. A day of the month counts only next to its month.
    var calendar: String = ""
}

/// Checks the numbers in a chat reply against the facts (docs/TRAINING.md §5: the AI never
/// invents VO2 max values, percentiles or zones).
enum CoachReplyCheck {
    static func passes(_ text: String, facts: CoachFacts) -> Bool {
        let reply = plain(text)
        let known = plain(facts.text)
        let dates = Set(matches(of: date, in: known).map(dayAndMonth)).union(matches(of: date, in: plain(facts.calendar)).map(dayAndMonth))
        // A real date isn't a claim. One the calendar doesn't have stays, and its number fails.
        var claims = reply
        for match in matches(of: date, in: reply) where dates.contains(dayAndMonth(match)) {
            claims = claims.replacingOccurrences(of: match, with: " ")
        }
        // Neither is counting to one: "13 weeks to go", "3 days before your test".
        claims = replacing(countdown, in: claims)
        guard numbers(in: claims).isSubset(of: numbers(in: replacing(date, in: known))) else { return false }

        let aboutFitness = contains("vo max|fitness age|percentile", in: reply)
        let aboutHeart = contains("bpm|heart rate|heartrate|beats|pulse|zones?|hr", in: reply)
        let aboutShare = contains("percentile|fitness age|top \\S+ percent|top \\S+ ?%", in: reply)
        guard aboutFitness || aboutHeart || aboutShare else {
            return !contains("(\(spelled))[ -]+(percent|%)", in: claims)
        }
        // Lengths, reps and weeks are ordinary plan facts, checked above. What's left is a claim
        // about the athlete's body, and has to be one of their own values, in digits.
        let body = replacing("week (\\d+|\(spelled))( of (\\d+|\(spelled)))?|(\\d+|\(spelled))( |-)((\(qualities)) )?(\(units))", in: claims)
        guard !contains(spelled, in: body) else { return false }
        let allowed = aboutFitness && !aboutShare ? facts.fitness : []
        return numbers(in: body).isSubset(of: allowed)
    }

    /// The words without Markdown links or web addresses: the coach never sends anyone anywhere.
    static func withoutLinks(_ text: String) -> String {
        var text = text.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "<?(https?://|www\\.)[^\\s>)]+>?", with: "", options: [.regularExpression, .caseInsensitive])
        return text.replacingOccurrences(of: " +([.,?])", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
    }

    /// Every number in `text`, by value, so "09" matches "9" and "42.0" matches "42".
    static func numbers(in text: String) -> Set<Double> {
        Set(matches(of: "\\d+(\\.\\d+)?", in: text).compactMap(Double.init))
    }

    // MARK: - Words

    private static let months = "jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec"
    private static var date: String { "\\d{4}-\\d{2}-\\d{2}|\\d{1,2}(st|nd|rd|th)?( of)? (\(months))[a-z]*(,? 20\\d{2})?|(\(months))[a-z]* \\d{1,2}(st|nd|rd|th)?\\b(,? 20\\d{2})?" }
    private static let countdown = "\\b\\d{1,2} (days?|weeks?) (to go|left|away|from (now|today)|until|till|before|after|ago|out)\\b"
    private static let units = "weeks?|days?|hours?|minutes?|mins?|min|seconds?|secs?|reps?|sets?|sessions?|intervals?|workouts?"
    private static let qualities = "very hard|hard|easy|steady|full|more|short|long|training|rest|recovery"
    /// Numbers in words. "One" is left out: it's mostly a pronoun.
    private static let spelled = "\\b(two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred)\\b"

    /// Lowercase, with "VO2" spelled without its digit and session names without their numbers,
    /// so neither reads as a claim.
    private static func plain(_ text: String) -> String {
        var text = text.lowercased()
            .replacingOccurrences(of: "\u{2082}", with: "2")
            .replacingOccurrences(of: "\u{00D7}", with: "x")
            .replacingOccurrences(of: "(\\d),(\\d{3})", with: "$1$2", options: .regularExpression)
        text = replacing("\\bvo ?2 ?(max)?", with: "vo max ", in: text)
        return replacing("\\b4 ?(x|by) ?4s?\\b|\\b30[/-](30|15)s?\\b", with: "intervals", in: text)
    }

    /// "9 dec" for every way of writing that day.
    private static func dayAndMonth(_ match: String) -> String {
        if match.contains("-") {
            let parts = match.split(separator: "-").compactMap { Int($0) }
            let names = months.split(separator: "|")
            guard parts.count == 3, names.indices.contains(parts[1] - 1) else { return match }
            return "\(parts[2]) \(names[parts[1] - 1])"
        }
        let day = matches(of: "\\d{1,2}", in: match).first.flatMap { Int($0) } ?? 0
        return "\(day) \(matches(of: months, in: match).first ?? "")"
    }

    private static func matches(of pattern: String, in text: String) -> [String] {
        var found: [String] = []
        var start = text.startIndex
        while start < text.endIndex, let range = text.range(of: pattern, options: .regularExpression, range: start..<text.endIndex) {
            found.append(String(text[range]))
            start = range.isEmpty ? text.index(after: range.lowerBound) : range.upperBound
        }
        return found
    }

    private static func contains(_ pattern: String, in text: String) -> Bool {
        text.range(of: "\\b(\(pattern))", options: .regularExpression) != nil
    }

    private static func replacing(_ pattern: String, with replacement: String = " ", in text: String) -> String {
        text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
}
