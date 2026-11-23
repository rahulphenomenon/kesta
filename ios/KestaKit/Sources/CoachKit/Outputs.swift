import FoundationModels

// Structured output DTOs. Models fill these through guided generation, then CoachKit validates
// them and maps them to public types. They never leave this module.

@Generable(description: "A greeting from the coach")
struct GreetingOutput: Sendable {
    @Guide(description: "One calm sentence of at most 12 words, with no numbers and no exclamation marks")
    var line: String
}

// MARK: - Block outline

// Short case names: they are what the model reads and writes. The prompt explains each.

@Generable(description: "A hard-session type")
enum HardTypeOutput: String, CaseIterable, Sendable {
    case fourByFour
    case longIntervals
    case thirtyThirty
    case thirtyFifteen
}

@Generable(description: "One hard session of the week: its type in each phase")
struct HardSlotOutput: Sendable {
    var base: HardTypeOutput
    var build: HardTypeOutput
    var peak: HardTypeOutput
}

@Generable(description: "How the easy sessions grow over the block")
enum EasyGrowthOutput: String, Sendable {
    case hold
    case gradual
    case steady
}

// Properties are generated in declaration order: the choices first, then the sentence about
// them. Code writes how the plan builds from the validated choices; the model writes only why it
// suits this athlete.
@Generable(description: "A training block plan")
struct BlockOutlineOutput: Sendable {
    // Always two, so constrained decoding can't drop one; only as many as the week has are used.
    @Guide(description: "Exactly two entries; the second is used only when the week has two hard sessions", .count(2))
    var hardSlots: [HardSlotOutput]
    var easyGrowth: EasyGrowthOutput
    @Guide(description: "Exactly one sentence, at most twenty words, on why this plan suits the athlete's goal and week")
    var fit: String
}
