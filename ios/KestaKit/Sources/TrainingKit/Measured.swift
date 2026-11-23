import Foundation

/// Where a value came from. Kesta never shows a number without saying which of these it is.
///
/// See `docs/PRODUCT.md` §3 ("Honest data") and `docs/TRAINING.md`.
public enum Provenance: Hashable, Sendable, Codable {
    /// Read from a sensor or entered by the user from a real test.
    case measured(source: String)
    /// Computed from other values by a cited formula.
    case estimated(method: String)
    /// Produced by Kesta's demo signal generator. Shown with a persistent "Demo" label.
    case demo
}

/// A value paired with its provenance. Views that show heart rate, zones or VO2 max take
/// `Measured` values so they can't drop the label.
public struct Measured<Value: Sendable>: Sendable {
    public var value: Value
    public var provenance: Provenance
    public var recordedAt: Date

    public init(_ value: Value, provenance: Provenance, recordedAt: Date) {
        self.value = value
        self.provenance = provenance
        self.recordedAt = recordedAt
    }
}

extension Measured: Equatable where Value: Equatable {}
extension Measured: Hashable where Value: Hashable {}
extension Measured: Codable where Value: Codable {}
