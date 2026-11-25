import Foundation

/// Builds a complete, safe training block from the profile with no AI (docs/ARCHITECTURE.md §3).
/// It is the fallback when no model can plan, and the baseline any model output is checked
/// against.
public struct RuleBasedPlanner: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// The frame a coach plans inside: everything the rules fix for this athlete.
    public func frame(for profile: AthleteProfile, startingOn start: Date) -> PlanFrame {
        let setup = setup(for: profile, startingOn: start)
        let easyBase = Self.easyMinutes(level: setup.level, maxMinutes: setup.maxMinutes, lighter: false)
        return PlanFrame(
            goal: profile.goal,
            level: setup.level,
            weeks: setup.weeks.indices.map { PlanFrame.Week(index: $0, phase: setup.weeks[$0].phase, isLighter: setup.weeks[$0].isLighter) },
            sessionsPerWeek: setup.trainingDays.count,
            hardSessionsPerWeek: setup.hardDays.count,
            maxSessionMinutes: setup.maxMinutes,
            mode: setup.mode,
            isIntensityCapped: setup.cap < .hard,
            weeksToEvent: profile.goal == .trainForEvent ? profile.eventDate.flatMap { event in
                calendar.dateComponents([.day], from: setup.startDay, to: calendar.startOfDay(for: event)).day.map { $0 / 7 }
            } : nil,
            options: Dictionary(uniqueKeysWithValues: [Phase.base, .build, .peak].map { ($0, Ladder.options(for: $0, level: setup.level)) }),
            easyMinutesRange: Self.easyRange(maxMinutes: setup.maxMinutes),
            firstWeekEasyMinutes: easyBase,
            defaults: PlanGuidance(
                hardSlots: Array(Ladder.defaultSlots(for: setup.level).prefix(setup.hardDays.count)),
                easyMinutes: Array(repeating: easyBase, count: setup.weeks.count)
            )
        )
    }

    /// Builds the block. With `guidance`, the coach's choices are used wherever the rules allow
    /// them; every other choice, and every safety limit, comes from the rules.
    public func makeBlock(for profile: AthleteProfile, fitness: FitnessEstimate, startingOn start: Date, guidance: PlanGuidance? = nil) -> PlanResult {
        let setup = setup(for: profile, startingOn: start)
        let level = setup.level
        let maxMinutes = setup.maxMinutes
        var adjusted = 0

        // Hard slots: the coach's archetype for each phase when the rules offer it, else the
        // rules' own.
        let defaults = Ladder.defaultSlots(for: level)
        let slots: [SlotGuidance] = setup.hardDays.indices.map { index in
            let resolved = Ladder.resolve(guidance?.hardSlots[safe: index], fallback: defaults[min(index, defaults.count - 1)], level: level)
            if guidance != nil { adjusted += resolved.replaced }
            return resolved.slot
        }

        var ladders = slots.map { Ladder.ladder(for: $0, level: level) }
        var positions = Array(repeating: 0, count: ladders.count)
        var lastIncreaseHard = 0
        var weeksSinceIncrease = 0
        var lastNormalEasy = Self.easyMinutes(level: level, maxMinutes: maxMinutes, lighter: false)
        var weeks: [PlanWeek] = []
        var rotation = ModeRotation(modes: profile.modes)
        var easyByWeek: [Int] = []

        for (weekIndex, frameWeek) in setup.weeks.enumerated() {
            let phase = frameWeek.phase
            let isLighter = frameWeek.isLighter

            // Progress at most one slot by one step, inside the weekly hard-minute allowance.
            if weekIndex > 0, !isLighter {
                weeksSinceIncrease += 1
                let allowance = Double(lastIncreaseHard) * pow(1 + TrainingRules.maxWeeklyHardIncrease, Double(weeksSinceIncrease))
                for slot in ladders.indices {
                    let next = positions[slot] + 1
                    guard next < ladders[slot].count, ladders[slot][next].phase.rank <= phase.rank else { continue }
                    var candidate = positions
                    candidate[slot] = next
                    let hard = Self.hardMinutes(ladders: ladders, positions: candidate)
                    let rises = hard > Self.hardMinutes(ladders: ladders, positions: positions)
                    let fits = ladders[slot][next].structure.totalMinutes <= maxMinutes
                    if fits, !rises || Double(hard) <= allowance + 0.001 {
                        positions = candidate
                        if rises {
                            lastIncreaseHard = hard
                            weeksSinceIncrease = 0
                        }
                        break
                    }
                }
            } else if weekIndex == 0 {
                // Drop any step that doesn't fit the athlete's longest session.
                for slot in ladders.indices {
                    ladders[slot] = ladders[slot].filter { $0.structure.totalMinutes <= maxMinutes }
                }
                lastIncreaseHard = Self.hardMinutes(ladders: ladders, positions: positions)
            }

            // Easy minutes: the coach's pacing, clamped. The first week starts where the athlete
            // is, later weeks rise by at most 10%, and lighter weeks cut volume by about a third.
            let easy: Int
            if isLighter {
                easy = max(TrainingRules.minimumEasyMinutes, min(Int((Double(lastNormalEasy) * TrainingRules.lighterWeekVolume).rounded()), maxMinutes))
            } else {
                let ceiling = weekIndex == 0 ? lastNormalEasy : max(lastNormalEasy, Int(Double(lastNormalEasy) * (1 + TrainingRules.maxWeeklyVolumeIncrease)))
                let proposed = guidance.map { $0.easyMinutes[safe: weekIndex] ?? $0.easyMinutes.last ?? lastNormalEasy } ?? lastNormalEasy
                let clamped = min(proposed, ceiling).clamped(to: Self.easyRange(maxMinutes: maxMinutes))
                if guidance != nil, clamped != proposed { adjusted += 1 }
                easy = clamped
                lastNormalEasy = easy
            }

            easyByWeek.append(easy)
            var sessions: [PlannedSession] = []
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: weekIndex * 7 + offset, to: setup.startDay) else { continue }
                let weekday = calendar.component(.weekday, from: day)
                guard setup.trainingDays.contains(weekday) else { continue }
                let session: PlannedSession
                if let slot = setup.hardDays.firstIndex(of: weekday), slot < ladders.count, !ladders[slot].isEmpty {
                    let position = isLighter ? max(positions[slot] - 1, 0) : positions[slot]
                    let step = ladders[slot][position]
                    session = PlannedSession(date: day, archetype: step.archetype, mode: rotation.nextHard(), structure: TrainingRules.clamp(step.structure, to: setup.cap))
                } else if weekday == setup.longDay {
                    let long = Self.longMinutes(easy: easy, maxMinutes: maxMinutes)
                    session = long > easy
                        ? PlannedSession(date: day, archetype: .longAerobic, mode: rotation.long(), structure: SessionBuilder.longAerobic(minutes: long))
                        : PlannedSession(date: day, archetype: .easyAerobic, mode: rotation.long(), structure: SessionBuilder.easyAerobic(minutes: easy))
                } else {
                    session = PlannedSession(date: day, archetype: .easyAerobic, mode: rotation.nextEasy(), structure: SessionBuilder.easyAerobic(minutes: easy))
                }
                sessions.append(session)
            }
            weeks.append(PlanWeek(index: weekIndex, phase: phase, isLighter: isLighter, sessions: sessions))
        }

        Self.placeBenchmarks(in: &weeks, profile: profile, fitness: fitness, cap: setup.cap, maxMinutes: maxMinutes, easyByWeek: easyByWeek)

        let block = TrainingBlock(
            goal: profile.goal,
            startDate: setup.startDay,
            level: level,
            startingFitness: fitness,
            targetVO2Max: TrainingRules.targetVO2Max(starting: fitness.vo2Max, level: level, weeks: setup.weeks.count),
            weeks: weeks
        )
        return PlanResult(block: block, notes: setup.notes, adjustedChoices: adjusted)
    }

    // MARK: - Setup

    /// Everything the rules decide before choosing sessions.
    private struct Setup {
        let startDay: Date
        let level: TrainingLevel
        let cap: EffortLevel
        let notes: [PlanNote]
        let trainingDays: [Int]
        let hardDays: [Int]
        let longDay: Int?
        let mode: CardioMode
        let maxMinutes: Int
        let weeks: [(phase: Phase, isLighter: Bool)]
    }

    private func setup(for profile: AthleteProfile, startingOn start: Date) -> Setup {
        var notes: [PlanNote] = []
        let startDay = calendar.startOfDay(for: start)
        let level = TrainingRules.effectiveLevel(for: profile, on: startDay)
        if level < profile.current.suggestedLevel { notes.append(.startedAtBeginnerForSafety) }
        let cap = TrainingRules.intensityCap(for: profile)
        if cap < .hard { notes.append(.intensityCappedForHealth) }

        // Training days: as many as the level wants, within the days available.
        let range = TrainingRules.sessionsPerWeek(for: level)
        let available = profile.availability.weekdays.sorted(by: weekOrder)
        if available.count < range.lowerBound { notes.append(.fewerDaysThanRecommended(recommended: range.lowerBound)) }
        // The athlete's own count when they gave one, never more than the level allows.
        let wanted = profile.availability.sessionsPerWeek.map { max(1, min($0, range.upperBound)) }
            ?? max(range.lowerBound, min(profile.current.sessionsPerWeek + 1, range.upperBound))
        if wanted < range.lowerBound, !notes.contains(.fewerDaysThanRecommended(recommended: range.lowerBound)) {
            notes.append(.fewerDaysThanRecommended(recommended: range.lowerBound))
        }
        let longDay = profile.availability.longDay.flatMap { available.contains($0) ? $0 : nil }
        let required = Set([calendar.component(.weekday, from: startDay), longDay].compactMap(\.self))
        let trainingDays = spread(available, count: min(wanted, available.count), including: required)

        // Hard days: never back to back, including Sunday into Monday.
        let maxMinutes = profile.availability.maxSessionMinutes
        var hardCount = cap >= .hard ? TrainingRules.hardSessionsPerWeek(for: level) : 0
        let shortestHard = SessionBuilder.norwegian4x4(reps: 2).totalMinutes
        if hardCount > 0, maxMinutes < shortestHard {
            notes.append(.sessionTooShortForIntervals(minimumMinutes: shortestHard))
            hardCount = 0
        }
        // The long day stays easy when the hard days fit elsewhere.
        let hardCandidates = trainingDays.filter { $0 != longDay }
        let hardDays = chooseHardDays(from: hardCandidates.count >= hardCount ? hardCandidates : trainingDays, count: hardCount)

        let weeksCount = TrainingRules.blockWeeks(for: profile, level: level, startingOn: startDay, calendar: calendar)
        let weeks = (0..<weeksCount).map { index in
            (phase: Self.phase(week: index, of: weeksCount), isLighter: (index + 1) % 4 == 0 && index < weeksCount - 1)
        }
        return Setup(
            startDay: startDay, level: level, cap: cap, notes: notes, trainingDays: trainingDays, hardDays: hardDays,
            longDay: longDay, mode: Self.primaryMode(from: profile.modes), maxMinutes: maxMinutes, weeks: weeks
        )
    }

    static func easyRange(maxMinutes: Int) -> ClosedRange<Int> {
        TrainingRules.minimumEasyMinutes...max(TrainingRules.minimumEasyMinutes, min(60, maxMinutes))
    }

    // MARK: - Days

    /// Monday-first ordering of `Calendar` weekdays (1 = Sunday).
    private func weekOrder(_ a: Int, _ b: Int) -> Bool { (a + 5) % 7 < (b + 5) % 7 }

    /// Picks `count` days from `days`, spread as evenly as possible across the week, including
    /// the `required` days where possible (the start day, the long day).
    private func spread(_ days: [Int], count: Int, including required: Set<Int>) -> [Int] {
        guard count < days.count else { return days }
        var combinations = days.combinations(of: count)
        for day in required.sorted() where days.contains(day) {
            let with = combinations.filter { $0.contains(day) }
            if !with.isEmpty { combinations = with }
        }
        return combinations.max { minGap($0) < minGap($1) } ?? Array(days.prefix(count))
    }

    /// The smallest gap in days between consecutive training days, wrapping the week.
    private func minGap(_ days: [Int]) -> Int {
        let positions = days.map { ($0 + 5) % 7 }.sorted()
        guard positions.count > 1 else { return 7 }
        var gaps = zip(positions.dropFirst(), positions).map { $0 - $1 }
        gaps.append(positions[0] + 7 - positions[positions.count - 1])
        return gaps.min() ?? 7
    }

    /// Picks hard days with no two on consecutive days (wrapping the week), reducing the count
    /// if that isn't possible.
    private func chooseHardDays(from days: [Int], count: Int) -> [Int] {
        var count = min(count, days.count)
        while count > 0 {
            let valid = days.combinations(of: count).filter { minGap($0) >= 2 || count == 1 }
            if let best = valid.max(by: { minGap($0) < minGap($1) }) { return best }
            count -= 1
        }
        return []
    }

    // MARK: - Sessions

    static func phase(week: Int, of total: Int) -> Phase {
        let baseWeeks = Int((Double(total) * 3 / 8).rounded(.up))
        let buildWeeks = Int((Double(total) * 3 / 8).rounded(.up))
        if week < baseWeeks { return .base }
        if week < baseWeeks + buildWeeks { return .build }
        return .peak
    }

    static func easyMinutes(level: TrainingLevel, maxMinutes: Int, lighter: Bool) -> Int {
        let base: Int = switch level {
        case .beginner: 25
        case .intermediate: 35
        case .advanced: 45
        }
        let minutes = lighter ? Int((Double(base) * TrainingRules.lighterWeekVolume).rounded()) : base
        return max(TrainingRules.minimumEasyMinutes, min(minutes, maxMinutes))
    }

    static func hardMinutes(ladders: [[Ladder.Step]], positions: [Int]) -> Int {
        zip(ladders, positions).map { ladder, position in
            ladder.isEmpty ? 0 : ladder[position].structure.hardSeconds / 60
        }.reduce(0, +)
    }

    /// The long session: half as long again as the week's easy sessions, within the athlete's
    /// longest session and 90 minutes.
    static func longMinutes(easy: Int, maxMinutes: Int) -> Int {
        min(Int((Double(easy) * 1.5).rounded()), maxMinutes, 90)
    }

    /// The block's first and last sessions become fitness tests (docs/TRAINING.md §5). The
    /// first is skipped when the starting fitness is already a fresh test or lab value. A test
    /// is never next to a hard session.
    static func placeBenchmarks(in weeks: inout [PlanWeek], profile: AthleteProfile, fitness: FitnessEstimate, cap: EffortLevel, maxMinutes: Int, easyByWeek: [Int]) {
        let capped = cap < .hard
        let test = BenchmarkTest.preferred(for: profile.modes, capped: capped)
        guard test.typicalMinutes <= maxMinutes else { return }
        let positions = weeks.indices.flatMap { week in weeks[week].sessions.indices.map { (week, $0) } }
        guard positions.count >= 4, let firstWeek = weeks.first, let lastWeek = weeks.last else { return }
        // Prefer an easy day with no hard session either side, so the week keeps its training.
        func clear(_ week: Int, _ index: Int) -> Bool {
            let session = weeks[week].sessions[index]
            guard !session.isHard else { return false }
            return !weeks.flatMap(\.sessions).contains { other in
                other.isHard && abs(other.date.timeIntervalSince(session.date)) < 1.5 * 86_400
            }
        }
        var targets: [(Int, Int)] = []
        switch fitness.source {
        case .lab, .benchmark: break
        default:
            let first = firstWeek.sessions.indices.first { clear(0, $0) }.map { (0, $0) } ?? positions[0]
            targets.append(first)
        }
        let lastIndex = weeks.count - 1
        let last = lastWeek.sessions.indices.reversed().first { clear(lastIndex, $0) }.map { (lastIndex, $0) } ?? positions[positions.count - 1]
        targets.append(last)
        for (week, index) in targets {
            let old = weeks[week].sessions[index]
            weeks[week].sessions[index] = PlannedSession(
                id: old.id, date: old.date, archetype: .benchmark, mode: test.mode(from: profile.modes),
                structure: TrainingRules.clamp(test.structure, to: cap), benchmark: test
            )
        }
        // No hard session the day before or after a test.
        let flat = weeks.indices.flatMap { week in weeks[week].sessions.indices.map { (week, $0) } }
        for (offset, position) in flat.enumerated() where weeks[position.0].sessions[position.1].archetype == .benchmark {
            for neighbour in [offset - 1, offset + 1] where flat.indices.contains(neighbour) {
                let (week, index) = flat[neighbour]
                let session = weeks[week].sessions[index]
                let test = weeks[position.0].sessions[position.1]
                let days = abs(session.date.timeIntervalSince(test.date)) / 86_400
                guard session.isHard, session.archetype != .benchmark, days < 1.5 else { continue }
                // The week's own easy length, so easy volume stays on its planned curve.
                let easy = easyByWeek[safe: week] ?? max(TrainingRules.minimumEasyMinutes, min(30, maxMinutes))
                weeks[week].sessions[index] = PlannedSession(
                    id: session.id, date: session.date, archetype: .easyAerobic, mode: session.mode,
                    structure: SessionBuilder.easyAerobic(minutes: easy)
                )
            }
        }
    }

    /// The mode used for planned sessions: indoor-friendly, measurable modes first.
    static func primaryMode(from modes: Set<CardioMode>) -> CardioMode {
        let preference: [CardioMode] = [.treadmill, .indoorBike, .outdoorRun, .rower, .outdoorRide, .airBike, .skiErg, .elliptical, .walkHike, .swim]
        return preference.first(where: modes.contains) ?? .walkHike
    }
}

/// Spreads the athlete's machines across the plan. Hard sessions go to machines where intense
/// effort is easy to control; easy sessions rotate through every machine they chose; the long
/// session prefers the outdoors.
struct ModeRotation {
    private let hard: [CardioMode]
    private let easy: [CardioMode]
    private let longPreference: [CardioMode]
    private var hardIndex = 0
    private var easyIndex = 0

    static let hardOrder: [CardioMode] = [.indoorBike, .rower, .treadmill, .airBike, .skiErg, .outdoorRide, .outdoorRun, .elliptical, .swim, .walkHike]
    static let easyOrder: [CardioMode] = [.outdoorRun, .outdoorRide, .walkHike, .swim, .elliptical, .treadmill, .indoorBike, .rower, .skiErg, .airBike]

    init(modes: Set<CardioMode>) {
        let chosen = modes.isEmpty ? [CardioMode.walkHike] : Array(modes)
        let hardSuited = Self.hardOrder.filter { chosen.contains($0) && $0 != .walkHike && $0 != .swim }
        hard = hardSuited.isEmpty ? Self.hardOrder.filter(chosen.contains) : hardSuited
        easy = Self.easyOrder.filter(chosen.contains)
        longPreference = Self.easyOrder.filter(chosen.contains)
    }

    mutating func nextHard() -> CardioMode {
        defer { hardIndex += 1 }
        return hard[hardIndex % hard.count]
    }

    mutating func nextEasy() -> CardioMode {
        defer { easyIndex += 1 }
        return easy[easyIndex % easy.count]
    }

    func long() -> CardioMode { longPreference[0] }
}

/// The progression ladders for hard-day slots. Each archetype has its own ladder of steps,
/// easiest first; each step changes one variable and is gated by phase: introduce intervals in
/// base, longer intervals in build, shorter and sharper work in peak (docs/TRAINING.md §4).
/// A slot's ladder joins one archetype's steps per phase.
enum Ladder {
    struct Step {
        let phase: Phase
        let archetype: Archetype
        let structure: SessionStructure
    }

    /// The archetypes that can fill hard-day slots, and so the only ones a coach may choose.
    static let hardArchetypes: [Archetype] = [.norwegian4x4, .longIntervals, .shortIntervals, .ronnestad30_15]

    /// One archetype's steps at a level, easiest first. Empty when the level can't do it.
    static func steps(for archetype: Archetype, level: TrainingLevel) -> [Step] {
        guard archetype.minimumLevel <= level else { return [] }
        func step(_ phase: Phase, _ structure: SessionStructure) -> Step {
            Step(phase: phase, archetype: archetype, structure: structure)
        }
        switch (archetype, level) {
        case (.norwegian4x4, .beginner):
            return [step(.base, SessionBuilder.norwegian4x4(reps: 2)), step(.build, SessionBuilder.norwegian4x4(reps: 3)), step(.peak, SessionBuilder.norwegian4x4(reps: 4))]
        case (.norwegian4x4, .intermediate):
            return [step(.base, SessionBuilder.norwegian4x4(reps: 3)), step(.build, SessionBuilder.norwegian4x4(reps: 4))]
        case (.norwegian4x4, .advanced):
            return [step(.base, SessionBuilder.norwegian4x4(reps: 4))]
        case (.longIntervals, .intermediate):
            return [
                step(.base, SessionBuilder.longIntervals(reps: 3, workMinutes: 3, recoveryMinutes: 3)),
                step(.base, SessionBuilder.longIntervals(reps: 4, workMinutes: 3, recoveryMinutes: 3)),
                step(.build, SessionBuilder.longIntervals(reps: 4, workMinutes: 4, recoveryMinutes: 3)),
            ]
        case (.longIntervals, .advanced):
            return [
                step(.base, SessionBuilder.longIntervals(reps: 4, workMinutes: 4, recoveryMinutes: 2)),
                step(.build, SessionBuilder.longIntervals(reps: 5, workMinutes: 4, recoveryMinutes: 2)),
                step(.build, SessionBuilder.longIntervals(reps: 6, workMinutes: 4, recoveryMinutes: 2)),
            ]
        case (.shortIntervals, .intermediate):
            return [step(.build, SessionBuilder.shortIntervals(reps: 12, sets: 1)), step(.peak, SessionBuilder.shortIntervals(reps: 10, sets: 2))]
        case (.shortIntervals, .advanced):
            return [step(.build, SessionBuilder.shortIntervals(reps: 10, sets: 2)), step(.peak, SessionBuilder.shortIntervals(reps: 12, sets: 2))]
        case (.ronnestad30_15, .advanced):
            return [step(.peak, SessionBuilder.ronnestad30_15(repsPerSet: 10)), step(.peak, SessionBuilder.ronnestad30_15(repsPerSet: 12))]
        default:
            return []
        }
    }

    /// The archetypes a hard slot may use in a phase at a level: those with steps in that phase.
    static func options(for phase: Phase, level: TrainingLevel) -> [Archetype] {
        hardArchetypes.filter { archetype in steps(for: archetype, level: level).contains { $0.phase == phase } }
    }

    /// Whether a slot may use `archetype` in `phase`: either it has steps in that phase, or it's
    /// the slot's archetype from the phase before, which then holds at its last step.
    static func allows(_ archetype: Archetype, in phase: Phase, after previous: Archetype?, level: TrainingLevel) -> Bool {
        options(for: phase, level: level).contains(archetype) || (phase != .base && archetype == previous)
    }

    /// A proposed slot with every choice the rules don't allow replaced by the fallback's, and
    /// how many choices were replaced. A missing proposal counts as one.
    static func resolve(_ proposed: SlotGuidance?, fallback: SlotGuidance, level: TrainingLevel) -> (slot: SlotGuidance, replaced: Int) {
        guard let proposed else { return (fallback, 1) }
        var replaced = 0
        func pick(_ phase: Phase, previous: Archetype?) -> Archetype {
            if allows(proposed[phase], in: phase, after: previous, level: level) { return proposed[phase] }
            replaced += 1
            return allows(fallback[phase], in: phase, after: previous, level: level) ? fallback[phase] : (previous ?? fallback[phase])
        }
        let base = pick(.base, previous: nil)
        let build = pick(.build, previous: base)
        return (SlotGuidance(base: base, build: build, peak: pick(.peak, previous: build)), replaced)
    }

    /// The rules' own choice for each hard slot, per phase.
    static func defaultSlots(for level: TrainingLevel) -> [SlotGuidance] {
        let fourByFour = SlotGuidance(base: .norwegian4x4, build: .norwegian4x4, peak: .norwegian4x4)
        switch level {
        case .beginner: return [fourByFour]
        case .intermediate: return [fourByFour, SlotGuidance(base: .longIntervals, build: .longIntervals, peak: .shortIntervals)]
        case .advanced: return [fourByFour, SlotGuidance(base: .longIntervals, build: .longIntervals, peak: .ronnestad30_15)]
        }
    }

    /// A slot's ladder: the base archetype's base steps, then the build archetype's build steps,
    /// then the peak archetype's peak steps.
    static func ladder(for slot: SlotGuidance, level: TrainingLevel) -> [Step] {
        [(Phase.base, slot.base), (.build, slot.build), (.peak, slot.peak)].flatMap { phase, archetype in
            steps(for: archetype, level: level).filter { $0.phase == phase }
        }
    }
}

extension Phase {
    var rank: Int {
        switch self {
        case .base: 0
        case .build: 1
        case .peak: 2
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }

    /// All `k`-element combinations, in order.
    func combinations(of k: Int) -> [[Element]] {
        guard k > 0 else { return [[]] }
        guard k <= count else { return [] }
        if k == count { return [self] }
        var result: [[Element]] = []
        for (index, element) in enumerated() {
            for rest in Array(self[(index + 1)...]).combinations(of: k - 1) {
                result.append([element] + rest)
            }
        }
        return result
    }
}
