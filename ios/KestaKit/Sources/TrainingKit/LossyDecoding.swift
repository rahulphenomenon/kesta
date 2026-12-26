import Foundation

// For files that no longer read whole: one value Kesta can't read must not cost the athlete the
// ones next to it.

/// A value, or `nil` when it can't be read.
public struct Lossy<Value: Decodable>: Decodable {
    public let value: Value?

    public init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// The elements of a list that can be read, in order, and how many couldn't.
public struct LossyList<Element: Decodable>: Decodable {
    public let elements: [Element]
    public let skipped: Int

    public init(from decoder: any Decoder) throws {
        guard var container = try? decoder.unkeyedContainer() else {
            elements = []
            skipped = 1
            return
        }
        var elements: [Element] = []
        var skipped = 0
        while !container.isAtEnd {
            if let element = try container.decode(Lossy<Element>.self).value {
                elements.append(element)
            } else {
                skipped += 1
            }
        }
        self.elements = elements
        self.skipped = skipped
    }
}

extension Lossy: Sendable where Value: Sendable {}
extension LossyList: Sendable where Element: Sendable {}
