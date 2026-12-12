import Foundation

/// One position of a compiled expression pattern.
struct PatternElement: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// A word of the expression, in any of these forms.
        case word(Set<String>)
        /// Words between parts of the expression, such as the object in "rule [the idea] out".
        /// They are not part of the expression.
        case gap(min: Int, max: Int)
        /// "his" in "make up his mind": part of the expression's surface, standing for one's.
        case possessive
        /// "himself" in "pride oneself on".
        case reflexive
        /// What must follow without being part of the expression: an object of some kind.
        case object(ObjectConstraint)
        /// The expression is used without an object here: nothing object-like follows.
        case boundary
        /// A separated particle is not the start of a prepositional phrase: no determiner follows.
        case notObject
    }
    let kind: Kind
    let optional: Bool

    var consumesToken: Bool {
        switch kind {
        case .word, .gap, .possessive, .reflexive: true
        case .object, .boundary, .notObject: false
        }
    }
}

enum ObjectConstraint: Sendable, Equatable {
    case any
    /// Not a place, so a motion verb's preposition is not literal: "came across a letter", not "the street".
    case notPlace
    /// A person: "ran into an old friend".
    case person
}

/// An expression of the lexicon with every pattern it can take.
struct PhraseEntry: Sendable {
    let id: String
    let canonical: String
    let category: ExpressionCategory
    let patterns: [[PatternElement]]
    /// Readings exist where the same words are literal and context cannot settle it; one selected
    /// word never expands these.
    let ambiguous: Bool
}

struct PatternReference: Sendable, Hashable {
    let entry: Int
    let pattern: Int
}

/// The phrase lexicon, compiled from `english-phrases.txt` and indexed by every form of each
/// pattern's first word, so a sentence is matched token by token without scanning the lexicon.
struct PhraseLexicon: Sendable {
    struct FormatError: Error, CustomStringConvertible {
        let line: Int
        let message: String
        var description: String { "english-phrases.txt:\(line): \(message)" }
    }

    let version: String
    let entries: [PhraseEntry]
    let index: [String: [PatternReference]]

    init(source: String) throws {
        var version = "0"
        var entries: [PhraseEntry] = []
        var identifiers: Set<String> = []
        var forms: Set<String> = []
        for (number, rawLine) in source.components(separatedBy: .newlines).enumerated() {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first
                .map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !line.isEmpty else { continue }
            if line.hasPrefix("@version ") {
                version = String(line.dropFirst("@version ".count)).trimmingCharacters(in: .whitespaces)
                continue
            }
            let entry = try Self.entry(from: line, number: number + 1)
            guard forms.insert(entry.category.rawValue + " " + entry.canonical.lowercased()).inserted else {
                throw FormatError(line: number + 1, message: "duplicate entry \(entry.canonical)")
            }
            var id = entry.id
            if identifiers.contains(id) { id += "-" + entry.category.rawValue }
            guard identifiers.insert(id).inserted else {
                throw FormatError(line: number + 1, message: "duplicate entry \(entry.canonical)")
            }
            entries.append(PhraseEntry(id: id, canonical: entry.canonical, category: entry.category,
                                       patterns: entry.patterns, ambiguous: entry.ambiguous))
        }
        var index: [String: [PatternReference]] = [:]
        for (entryIndex, entry) in entries.enumerated() {
            for (patternIndex, pattern) in entry.patterns.enumerated() {
                guard case .word(let forms) = pattern.first?.kind else { continue }
                for form in forms { index[form, default: []].append(PatternReference(entry: entryIndex, pattern: patternIndex)) }
            }
        }
        self.version = version
        self.entries = entries
        self.index = index
    }

    // MARK: Parsing

    private static let categories: [String: ExpressionCategory] = [
        "pv": .phrasalVerb, "id": .idiom, "pr": .prepositional, "co": .collocation,
    ]

    /// `<category> <canonical> [: <pattern> ; <pattern>] [| <flags>]`. See the file's header.
    private static func entry(from line: String, number: Int) throws -> PhraseEntry {
        let flagSplit = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let flags = Set((flagSplit.count > 1 ? flagSplit[1] : "").split(separator: " ").map(String.init))
        let known: Set<String> = ["sep", "obj", "objp", "sb", "intr", "amb"]
        if let unknown = flags.subtracting(known).first { throw FormatError(line: number, message: "unknown flag \(unknown)") }
        let patternSplit = flagSplit[0].components(separatedBy: " : ")
        let head = patternSplit[0].split(separator: " ", maxSplits: 1).map(String.init)
        guard head.count == 2, let category = categories[head[0]] else {
            throw FormatError(line: number, message: "expected a category and a canonical form")
        }
        let canonical = head[1]
        let explicit = patternSplit.count > 1
        let sources = explicit ? patternSplit[1].components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) } : [canonical]
        var patterns: [[PatternElement]] = []
        for source in sources {
            var pattern = try compile(source, category: category, number: number)
            if !explicit, category == .phrasalVerb {
                let words = pattern.filter { if case .word = $0.kind { true } else { false } }
                if flags.contains("sep"), words.count == 2, pattern.count == 2 {
                    patterns.append([pattern[0], PatternElement(kind: .gap(min: 1, max: 4), optional: false), pattern[1],
                                     PatternElement(kind: .notObject, optional: false)])
                }
                let base = pattern
                var objects: [PatternElement.Kind] = []
                if flags.contains("obj") { objects.append(.object(.any)) }
                if flags.contains("objp") { objects.append(.object(.notPlace)) }
                if flags.contains("sb") { objects.append(.object(.person)) }
                if flags.contains("intr") { objects.append(.boundary) }
                // Both an object and intr: two contiguous readings, as in "turned up the heat" and "turned up late".
                for (number, kind) in objects.enumerated() {
                    if number == 0 { pattern.append(PatternElement(kind: kind, optional: false)) }
                    else { patterns.append(base + [PatternElement(kind: kind, optional: false)]) }
                }
            }
            guard case .word? = pattern.first?.kind, pattern.first?.optional == false else {
                throw FormatError(line: number, message: "a pattern must start with a required word")
            }
            guard pattern.filter({ if case .word = $0.kind { true } else { false } }).count >= 2 else {
                throw FormatError(line: number, message: "an expression needs at least two words")
            }
            patterns.append(pattern)
        }
        let id = canonical.lowercased().replacingOccurrences(of: "'", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        return PhraseEntry(id: id, canonical: canonical, category: category, patterns: patterns, ambiguous: flags.contains("amb"))
    }

    private static func compile(_ source: String, category: ExpressionCategory, number: Int) throws -> [PatternElement] {
        let parts = source.split(separator: " ").map(String.init)
        var elements: [PatternElement] = []
        for (position, rawPart) in parts.enumerated() {
            var part = rawPart
            let last = position == parts.count - 1
            var optional = false
            if part.hasPrefix("("), part.hasSuffix(")") { optional = true; part = String(part.dropFirst().dropLast()) }
            let kind: PatternElement.Kind
            switch part {
            case "sth", "<np>": kind = last ? .object(.any) : .gap(min: 1, max: 5)
            case "sb": kind = last ? .object(.person) : .gap(min: 1, max: 4)
            case "<obj>": kind = .object(.any)
            case "<objp>": kind = .object(.notPlace)
            case "<sb>": kind = .object(.person)
            case "one's", "<poss>": kind = .possessive
            case "oneself", "<self>": kind = .reflexive
            case "<end>": kind = .boundary
            case "<nonp>": kind = .notObject
            default:
                if part.hasPrefix("<np:"), part.hasSuffix(">") {
                    let bounds = part.dropFirst(4).dropLast().split(separator: "-").compactMap { Int($0) }
                    guard bounds.count == 2, bounds[0] >= 1, bounds[1] >= bounds[0], bounds[1] <= 8 else {
                        throw FormatError(line: number, message: "bad gap \(part)")
                    }
                    kind = .gap(min: bounds[0], max: bounds[1])
                } else if part.hasPrefix("<") {
                    throw FormatError(line: number, message: "unknown slot \(part)")
                } else {
                    kind = .word(forms(of: part, first: position == 0, category: category))
                }
            }
            elements.append(PatternElement(kind: kind, optional: optional))
        }
        return elements
    }

    /// `take+` inflects as a verb, `length~` as a noun, `means=` never. The first word of a phrasal verb
    /// inflects as a verb, as does that of an idiom or collocation unless it is a function word.
    private static func forms(of part: String, first: Bool, category: ExpressionCategory) -> Set<String> {
        var word = part
        var mode: Character?
        if let last = word.last, "+~=".contains(last) { mode = last; word.removeLast() }
        let alternatives = word.lowercased().split(separator: "/").map(String.init)
        if mode == nil, first, category == .phrasalVerb
            || (category != .prepositional && !alternatives.contains(where: EnglishWordClasses.functionWords.contains)) {
            mode = "+"
        }
        var forms: Set<String> = []
        for alternative in alternatives {
            switch mode {
            case "+": forms.formUnion(EnglishMorphology.verbForms(alternative))
            case "~": forms.formUnion(EnglishMorphology.nounForms(alternative))
            default: forms.insert(alternative)
            }
        }
        return forms
    }
}
