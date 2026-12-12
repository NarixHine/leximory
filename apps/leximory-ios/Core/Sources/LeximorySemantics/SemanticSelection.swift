import Foundation

/// What kind of multiword expression a selection was recognized as.
public enum ExpressionCategory: String, Sendable, CaseIterable, Codable {
    case phrasalVerb
    case idiom
    case prepositional
    case collocation
}

/// How the learner chose the words. A finger's long press picks one word for them; a Pencil trace
/// is drawn by hand and can hold a few.
public enum SelectionModality: String, Sendable, CaseIterable, Codable {
    case pencil
    case finger
}

/// The physical selection, before any linguistic reading of it.
public struct SelectionEvidence: Sendable, Equatable {
    /// UTF-16 range in the analyzed text.
    public var range: NSRange
    public var modality: SelectionModality
    /// The learner placed this range deliberately, by dragging handles or by asking again for the
    /// literal words. It is never expanded.
    public var explicitlyAdjusted: Bool

    public init(range: NSRange, modality: SelectionModality, explicitlyAdjusted: Bool = false) {
        self.range = range
        self.modality = modality
        self.explicitlyAdjusted = explicitlyAdjusted
    }
}

/// A selection read as the expression it belongs to. Every range is a UTF-16 range of the text the
/// engine was given; the text between discontinuous components is never part of the expression.
public struct SemanticSelection: Sendable, Equatable, Hashable {
    /// What the learner physically selected.
    public let originalRange: NSRange
    /// The expression's parts in reading order, sorted, non-overlapping and separated by at least
    /// one word that is not part of it. One component means the expression is contiguous.
    public let components: [NSRange]
    /// Dictionary form, such as "rule out" or "take sth for granted".
    public let canonicalForm: String
    public let category: ExpressionCategory
    /// Stable lexicon identifier.
    public let entryID: String

    public init(originalRange: NSRange, components: [NSRange], canonicalForm: String,
                category: ExpressionCategory, entryID: String) {
        self.originalRange = originalRange
        self.components = components
        self.canonicalForm = canonicalForm
        self.category = category
        self.entryID = entryID
    }

    public var isContiguous: Bool { components.count == 1 }

    /// From the first component's start to the last one's end.
    public var containingRange: NSRange {
        guard let first = components.first, let last = components.last else { return originalRange }
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }

    /// The components not already inside the original selection, which a surface marks as inferred.
    public var inferredComponents: [NSRange] {
        components.flatMap { component -> [NSRange] in
            guard let overlap = component.intersection(originalRange), overlap.length > 0 else { return [component] }
            var parts: [NSRange] = []
            if overlap.location > component.location {
                parts.append(NSRange(location: component.location, length: overlap.location - component.location))
            }
            if NSMaxRange(overlap) < NSMaxRange(component) {
                parts.append(NSRange(location: NSMaxRange(overlap), length: NSMaxRange(component) - NSMaxRange(overlap)))
            }
            return parts
        }
    }

    /// The expression as it appears in `text`, gaps shown as an ellipsis: "ruled … out".
    public func displayForm(in text: NSString) -> String {
        components.map { text.substring(with: $0) }.joined(separator: " … ")
    }

    /// The same selection in a text that starts `delta` UTF-16 units later or earlier.
    public func shifted(by delta: Int) -> SemanticSelection {
        func shift(_ range: NSRange) -> NSRange { NSRange(location: range.location + delta, length: range.length) }
        return SemanticSelection(originalRange: shift(originalRange), components: components.map(shift),
                                 canonicalForm: canonicalForm, category: category, entryID: entryID)
    }

    /// Whether every range lies in a text of `length` UTF-16 units, components are ordered and apart,
    /// and the original selection lies inside one component.
    public func isValid(inLength length: Int) -> Bool {
        guard !components.isEmpty, components.count <= 4 else { return false }
        var end = -1
        for component in components {
            guard component.length > 0, component.location > end, NSMaxRange(component) <= length else { return false }
            end = NSMaxRange(component)
        }
        return originalRange.length > 0 && components.contains {
            originalRange.location >= $0.location && NSMaxRange(originalRange) <= NSMaxRange($0)
        }
    }
}
