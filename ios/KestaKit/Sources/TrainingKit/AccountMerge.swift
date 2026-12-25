import Foundation

// How this iPhone's training and the account's become one. Pure, so the rules that keep an
// athlete's work are tested without a server.

public enum AccountMerge {
    /// Whether two values are the same once stored. The account keeps dates to the microsecond,
    /// so a value read back never equals the original exactly; to the millisecond it does.
    public static func isSame<Value: Codable & Equatable>(_ one: Value, _ other: Value) -> Bool {
        if one == other { return true }
        guard let one = stored(one), let other = stored(other) else { return false }
        return one == other
    }

    /// Whether two copies of a plan hold the same plan. Sessions done on either count as done on
    /// both: that follows from the finished sessions, which merge on their own, so it's no reason
    /// to replace one copy with the other.
    public static func isSamePlan(_ one: TrainingBlock, _ other: TrainingBlock) -> Bool {
        guard one.id == other.id, one.revision == other.revision else { return false }
        return isSame(one.completing(other.completedIDs), other.completing(one.completedIDs))
    }

    /// The library of built workouts, from this iPhone's, the account's, and the ones known to
    /// have been in the account when the two last agreed. That third list tells a workout deleted
    /// on one side from one added on the other.
    ///
    /// - Parameter isComplete: The account's list came from the server. A list from the offline
    ///   cache can lack workouts, so nothing is removed for missing from it.
    public static func library(local: [CustomWorkout], account: [CustomWorkout], known: Set<UUID>, isComplete: Bool) -> [CustomWorkout] {
        let theirs = Dictionary(account.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let mine = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var merged: [CustomWorkout] = []
        for workout in mine.values {
            if let other = theirs[workout.id] {
                merged.append(other.updatedAt > workout.updatedAt ? other : workout)
            } else if !(isComplete && known.contains(workout.id)) {
                merged.append(workout)
            }
        }
        for workout in theirs.values where mine[workout.id] == nil && !known.contains(workout.id) {
            merged.append(workout)
        }
        return merged.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }

    private static func stored<Value: Codable>(_ value: Value) -> Value? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode((date.timeIntervalSince1970 * 1000).rounded())
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let data = try? encoder.encode(value) else { return nil }
        return try? decoder.decode(Value.self, from: data)
    }
}

extension TrainingBlock {
    public var completedIDs: Set<UUID> { Set(sessions.filter { $0.status == .completed }.map(\.id)) }

    /// The block with these sessions done, if it has them.
    public func completing(_ ids: Set<UUID>) -> TrainingBlock {
        guard !ids.isEmpty else { return self }
        var block = self
        for week in block.weeks.indices {
            for session in block.weeks[week].sessions.indices where ids.contains(block.weeks[week].sessions[session].id) {
                block.weeks[week].sessions[session].status = .completed
            }
        }
        return block
    }
}
