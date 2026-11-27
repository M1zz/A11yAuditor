import Foundation

/// A fuzzy fingerprint of a screen: a set of structural tokens compared with Jaccard similarity,
/// so clocks, counters and badge numbers don't make one screen look like many.
public struct ScreenSignature: Hashable, Sendable {
    public var tokens: Set<String>

    public init(tokens: Set<String>) {
        self.tokens = tokens
    }

    public init(elements: [InspectableElement]) {
        var tokens = Set<String>()
        for el in elements where !el.isInKeyboard {
            let label = Self.normalize(el.label)
            guard !label.isEmpty || !el.identifier.isEmpty else { continue }
            // Text field contents change as we type; only their identity matters.
            let text = el.role == .textInput ? "" : label
            tokens.insert("\(el.type)|\(el.identifier)|\(text)")
        }
        self.tokens = tokens
    }

    public func similarity(to other: ScreenSignature) -> Double {
        if tokens.isEmpty && other.tokens.isEmpty { return 1 }
        let inter = tokens.intersection(other.tokens).count
        let union = tokens.union(other.tokens).count
        return union == 0 ? 0 : Double(inter) / Double(union)
    }

    static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[0-9]+", with: "#", options: .regularExpression)
    }
}
