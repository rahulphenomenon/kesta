import Foundation
import SessionKit
import TrainingKit

extension SessionEngine {
    /// The engine with the steps after the current one replaced by `adapted`, which may have
    /// fewer steps (`dropReps`, `coolDownNow`). Nil if it can't be done.
    ///
    /// `SessionEngine.replaceRemaining(with:)` only takes a same-length list and ignores the
    /// rest, so a change that removes steps would silently do nothing. Until SessionKit supports
    /// that, this rebuilds the engine through its own `Codable` form with the per-step arrays
    /// cut to the new length. Steps up to and including the current one never change.
    func replacingRemaining(with adapted: [SessionStep]) -> SessionEngine? {
        if adapted.count == steps.count {
            var engine = self
            engine.replaceRemaining(with: adapted)
            return engine
        }
        guard adapted.count > index, Array(adapted[...index]) == Array(steps[...index]) else { return nil }
        do {
            let encoder = JSONEncoder()
            guard var object = try JSONSerialization.jsonObject(with: encoder.encode(self)) as? [String: Any] else { return nil }
            let tail = adapted.count - index - 1
            object["steps"] = try JSONSerialization.jsonObject(with: encoder.encode(adapted))
            object["spent"] = Array(spent[...index]) + Array(repeating: 0.0, count: tail)
            object["skipped"] = Array(skipped[...index]) + Array(repeating: false, count: tail)
            let engine = try JSONDecoder().decode(SessionEngine.self, from: JSONSerialization.data(withJSONObject: object))
            return engine.steps == adapted && engine.index == index ? engine : nil
        } catch {
            return nil
        }
    }

    /// For each step of `adapted`, the index it had in `steps`. Adaptations after the current
    /// step only remove steps or change them in place, so steps are matched in order.
    func originalIndices(of adapted: [SessionStep]) -> [Int] {
        guard adapted.count != steps.count else { return Array(steps.indices) }
        guard adapted.count > index + 1 else { return Array(0..<adapted.count) }
        var result = Array(0...index)
        var old = index + 1
        for position in (index + 1)..<adapted.count {
            while old < steps.count, steps[old] != adapted[position], steps.count - old > adapted.count - position {
                old += 1
            }
            result.append(min(old, steps.count - 1))
            old += 1
        }
        return result
    }
}
