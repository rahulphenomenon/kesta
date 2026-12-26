import Foundation
import Testing
@testable import TrainingKit

/// Every session Kesta can plan must be drawable (a longer one once stopped the app).
@Suite("Session shapes")
struct SessionShapeTests {
    static let everyStep: [Ladder.Step] = TrainingLevel.allCases.flatMap { level in
        Archetype.allCases.flatMap { Ladder.steps(for: $0, level: level) }
    }

    private func check(_ steps: [SessionStep], limit: Int = SessionShape.maximumBars) {
        let bars = SessionShape.bars(for: steps, limit: limit)
        #expect(!bars.isEmpty)
        #expect(bars.count <= limit)
        #expect(abs(bars.map(\.width).reduce(0, +) - 1) < 1e-9)
        var x = 0.0
        for bar in bars {
            #expect(abs(bar.start - x) < 1e-9)
            #expect(bar.width > 0)
            x += bar.width
        }
    }

    @Test("Every step of every ladder at every level fits, one bar a step")
    func ladders() {
        #expect(!Self.everyStep.isEmpty)
        for step in Self.everyStep {
            check(step.structure.steps)
            #expect(SessionShape.bars(for: step.structure.steps).count == step.structure.steps.count)
        }
    }

    @Test("The 30/15 sessions have more steps than 64, and still fit")
    func thirtyFifteen() {
        let steps = SessionBuilder.ronnestad30_15(repsPerSet: 12).steps
        #expect(steps.count > 64)
        check(steps)
    }

    @Test("Every fitness test draws, open and distance steps included")
    func benchmarks() {
        for test in BenchmarkTest.allCases { check(test.structure.steps) }
    }

    @Test("More steps than bars join their neighbours instead of being dropped")
    func joins() {
        let steps = (0..<200).map { SessionStep.seconds($0.isMultiple(of: 2) ? .work : .recovery, $0.isMultiple(of: 2) ? 30 : 15, $0.isMultiple(of: 2) ? .veryHard : .easy) }
        check(steps)
        #expect(SessionShape.bars(for: steps).contains { $0.effort == .veryHard })
        check(steps, limit: 1)
        #expect(SessionShape.bars(for: steps, limit: 1).first?.effort == .veryHard)
    }

    @Test("Nothing to draw gives no bars")
    func empty() {
        #expect(SessionShape.bars(for: []).isEmpty)
        #expect(SessionShape.bars(for: [.seconds(.work, 0, .hard)]).isEmpty)
    }
}
