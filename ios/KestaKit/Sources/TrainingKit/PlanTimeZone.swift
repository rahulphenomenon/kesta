import Foundation

// A plan is made of calendar days, stored as the instant each day starts where it was made. After
// a flight those instants belong to other days: midnight in New York is nine the evening before in
// Los Angeles. Re-anchoring moves each one to the start of the same calendar day in the new time
// zone, so Tuesday's session stays on Tuesday.

extension Date {
    /// The start of the same calendar day in another time zone.
    ///
    /// - Parameter old: The time zone the date was anchored in. `nil` when it isn't known (a plan
    ///   saved before Kesta kept it): the date is then taken to the nearest midnight, which is
    ///   right for any two time zones up to 12 hours apart, and leaves a midnight as it is.
    public func sameDay(from old: TimeZone?, in new: TimeZone) -> Date {
        let target = Self.gregorian(in: new)
        guard let old else { return target.startOfDay(for: addingTimeInterval(12 * 3600)) }
        var day = Self.gregorian(in: old).dateComponents([.year, .month, .day], from: self)
        // Noon exists every day everywhere; midnight doesn't where clocks change at midnight.
        day.hour = 12
        guard let noon = target.date(from: day) else { return self }
        return target.startOfDay(for: noon)
    }

    private static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

extension TrainingBlock {
    /// The same plan, day for day, in another time zone. Only the days move: when a fitness value
    /// was measured is a moment in time, so it stays, and so does the revision, because nothing in
    /// the plan changed.
    public func reanchored(from old: TimeZone?, to new: TimeZone) -> TrainingBlock {
        var block = self
        block.startDate = startDate.sameDay(from: old, in: new)
        for week in block.weeks.indices {
            for session in block.weeks[week].sessions.indices {
                block.weeks[week].sessions[session].date = block.weeks[week].sessions[session].date.sameDay(from: old, in: new)
            }
        }
        return block
    }
}

extension AthleteProfile {
    /// The same profile with the event on the same day in another time zone.
    public func reanchored(from old: TimeZone?, to new: TimeZone) -> AthleteProfile {
        guard let eventDate else { return self }
        var profile = self
        if let old {
            profile.eventDate = eventDate.sameDay(from: old, in: new)
        }
        // With no zone kept, the event stays the moment it was: it can be any time of its day,
        // so the nearest midnight could be the wrong one.
        return profile
    }
}

extension PlanAdjustment {
    /// The same change, with its session on the same day in another time zone.
    public func reanchored(from old: TimeZone?, to new: TimeZone) -> PlanAdjustment {
        var adjustment = self
        adjustment.sessionDate = sessionDate.sameDay(from: old, in: new)
        return adjustment
    }
}
