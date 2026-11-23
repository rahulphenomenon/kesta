import Foundation
import Testing
@testable import TrainingKit

/// Firestore stores the same shapes as TrainingKit, so the encoded form of provenance is a
/// persistence contract. These tests pin it.
@Suite("Measured and provenance")
struct MeasuredTests {
    @Test("Every provenance case survives a round trip", arguments: [
        Provenance.measured(source: "Apple Watch"),
        .estimated(method: "Tanaka 2001"),
        .demo,
    ])
    func provenanceRoundTrip(_ provenance: Provenance) throws {
        let value = Measured(142, provenance: provenance, recordedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(Measured<Int>.self, from: data)
        #expect(decoded == value)
    }

    @Test("Demo values encode with an explicit demo marker")
    func demoIsExplicit() throws {
        let data = try JSONEncoder().encode(Provenance.demo)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("demo"))
    }
}
