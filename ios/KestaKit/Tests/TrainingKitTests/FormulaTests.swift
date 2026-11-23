import Foundation
import Testing
@testable import TrainingKit

/// Each formula against a worked example computed by hand from the published equation.
@Suite("Fitness formulas")
struct FormulaTests {
    @Test("Tanaka HRmax: 208 − 0.7 × 40 = 180")
    func tanaka() {
        #expect(Formulas.tanakaHRMax(age: 40) == 180)
    }

    @Test("Cooper: 2,400 m in 12 minutes ≈ 42.37")
    func cooper() {
        #expect(abs(Formulas.cooperVO2Max(distanceMeters: 2400) - 42.367) < 0.01)
    }

    @Test("1.5-mile run: 12:00 → 3.5 + 483 / 12 = 43.75")
    func oneAndHalfMile() {
        #expect(abs(Formulas.oneAndHalfMileVO2Max(timeMinutes: 12) - 43.75) < 0.001)
    }

    @Test("Rockport: 70 kg, 30, male, 15:00, HR 140 ≈ 44.79")
    func rockport() {
        let value = Formulas.rockportVO2Max(weightKg: 70, age: 30, sex: .male, timeMinutes: 15, heartRateEnd: 140)
        #expect(abs(value - 44.786) < 0.01)
    }

    @Test("Ramp test: 250 W at 70 kg → 10.8 × 250 / 70 + 7 ≈ 45.57")
    func ramp() {
        #expect(abs(Formulas.rampTestVO2Max(maximalAerobicPowerWatts: 250, weightKg: 70) - 45.571) < 0.01)
    }

    @Test("HR ratio: 15.3 × 190 / 60 = 48.45")
    func heartRateRatio() {
        #expect(abs(Formulas.heartRateRatioVO2Max(hrMax: 190, hrRest: 60) - 48.45) < 0.001)
    }

    @Test("Jackson non-exercise: PA-R 5, 30, BMI 24, male ≈ 47.43")
    func nonExercise() {
        let value = Formulas.nonExerciseVO2Max(activityRating: 5, age: 30, bodyMassIndex: 24, sex: .male)
        #expect(abs(value - 47.429) < 0.01)
    }

    @Test("PA-R follows the published bands", arguments: [
        (CurrentTraining(sessionsPerWeek: 0, typicalMinutes: 0, usualEffort: .easy), 0),
        (CurrentTraining(sessionsPerWeek: 2, typicalMinutes: 20, usualEffort: .easy), 2),
        (CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 30, usualEffort: .easy), 3),
        (CurrentTraining(sessionsPerWeek: 1, typicalMinutes: 20, usualEffort: .moderate), 4),
        (CurrentTraining(sessionsPerWeek: 2, typicalMinutes: 20, usualEffort: .moderate), 5),
        (CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 45, usualEffort: .hard), 6),
        (CurrentTraining(sessionsPerWeek: 5, typicalMinutes: 60, usualEffort: .hard), 7),
    ])
    func activityRating(_ current: CurrentTraining, expected: Int) {
        #expect(current.activityRating == expected)
    }

    @Test("Effort levels map to the published HR fractions")
    func heartRateRanges() {
        #expect(EffortLevel.hard.heartRateRange(hrMax: 180) == 144...162)
        #expect(EffortLevel.easy.heartRateRange(hrMax: 200) == 120...140)
    }
}
