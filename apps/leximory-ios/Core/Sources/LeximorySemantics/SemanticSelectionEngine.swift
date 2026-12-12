import Foundation
import NaturalLanguage
import Synchronization

/// Reads an English selection as the expression it belongs to, entirely on device.
///
/// Sentences are analyzed once, tokenized and matched against the phrase lexicon, and kept in a
/// small in-memory cache keyed by their text, so a selection only ranks the expressions already
/// found around it. Analysis is a pure function of a sentence's text, so a cached result can never
/// carry one document's state into another; surfaces still drop the cache with browsing data.
public final class SemanticSelectionEngine: Sendable {
    /// Changes whenever matching or ranking behavior changes.
    public static let engineVersion = "1"

    /// The bundled English lexicon, loaded on first use. Nil only if the bundled file is invalid,
    /// which the test suite rules out.
    public static let english: SemanticSelectionEngine? = bundledLexicon.flatMap { try? SemanticSelectionEngine(lexiconSource: $0) }

    static var bundledLexicon: String? {
        Bundle.module.url(forResource: "english-phrases", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    let lexicon: PhraseLexicon
    private let cache = Mutex(AnalysisCache())

    public init(lexiconSource: String) throws {
        lexicon = try PhraseLexicon(source: lexiconSource)
    }

    public var lexiconVersion: String { lexicon.version }
    public var entryCount: Int { lexicon.entries.count }
    public func entryCount(in category: ExpressionCategory) -> Int {
        lexicon.entries.count { $0.category == category }
    }

    // MARK: Preparation

    /// Analyzes the sentences of `text` ahead of selection, so later selections there rank cached
    /// candidates. Bounded to the first `limit` UTF-16 units; call it off the main thread.
    public func prepare(_ text: String, limit: Int = 12_000) {
        let source = text as NSString
        let bounded = NSRange(location: 0, length: min(source.length, limit))
        let tokens = EnglishTokenizer.tokens(in: source, range: bounded)
        for sentence in EnglishTokenizer.sentenceBreaks(in: source, tokens: tokens) where sentence.length <= Self.sentenceLimit {
            _ = analysis(of: source.substring(with: sentence))
        }
    }

    /// Forgets every analyzed sentence: on memory pressure, or when browsing data is cleared.
    public func purge() {
        cache.withLock { $0 = AnalysisCache() }
    }

    // MARK: Resolution

    /// The expression a selection belongs to, or nil to keep the literal selection. Returns nil
    /// whenever the evidence is weak, competing readings are close, the text is not English, or the
    /// selection already covers the whole expression.
    public func resolve(in text: String, evidence: SelectionEvidence) -> SemanticSelection? {
        let source = text as NSString
        let selection = evidence.range
        guard !evidence.explicitlyAdjusted, selection.location >= 0, selection.length > 0, selection.length <= 96,
              NSMaxRange(selection) <= source.length,
              let sentence = Self.sentence(in: source, around: selection) else { return nil }
        let analysis = analysis(of: source.substring(with: sentence))
        guard analysis.isEnglish else { return nil }
        let local = NSRange(location: selection.location - sentence.location, length: selection.length)
        guard let reading = choose(in: analysis, selection: local, modality: evidence.modality) else { return nil }
        let entry = lexicon.entries[reading.entry]
        let result = SemanticSelection(originalRange: selection,
                                       components: Self.ranges(of: reading.components, in: analysis.tokens).map {
                                           NSRange(location: $0.location + sentence.location, length: $0.length)
                                       },
                                       canonicalForm: entry.canonical, category: entry.category, entryID: entry.id)
        return result.isValid(inLength: source.length) ? result : nil
    }

    /// Every expression found in `text`, for diagnostics and evaluation.
    func matches(in sentence: String) -> (tokens: [Token], matches: [PhraseMatch]) {
        let analysis = analysis(of: sentence)
        return (analysis.tokens, analysis.matches)
    }

    // MARK: Ranking

    /// How much more a reading must score than the next one to be chosen.
    static let decisiveMargin: Float = 0.1

    private func choose(in analysis: SentenceAnalysis, selection: NSRange, modality: SelectionModality) -> PhraseMatch? {
        let tokens = analysis.tokens
        var selected: [Int] = []
        for (index, token) in tokens.enumerated() where token.range.intersection(selection)?.length ?? 0 > 0 {
            switch token.kind {
            case .word, .number: selected.append(index)
            case .lineBreak: return nil
            case .punctuation:
                // Punctuation inside the selection, rather than at its edge, makes it a deliberate passage.
                if let first = selected.first, index > first,
                   tokens.indices.contains(where: { $0 > index && tokens[$0].range.intersection(selection)?.length ?? 0 > 0 && tokens[$0].isWord }) {
                    return nil
                }
            }
        }
        guard let first = selected.first else { return nil }
        switch modality {
        case .finger:
            // A long press selects one whole word; anything else was placed with the handles.
            guard selected.count == 1, tokens[first].range == selection else { return nil }
        case .pencil:
            guard selected.count <= 3 else { return nil }
        }
        let selectedSet = Set(selected)
        let candidates = analysis.matches.filter { match in
            let components = Set(match.components)
            guard selectedSet.isSubset(of: components), components.count > selectedSet.count else { return false }
            let entry = lexicon.entries[match.entry]
            if entry.ambiguous, selected.count < 2 { return false }
            return selected.contains { isAnchor($0, of: match, entry: entry, tokens: tokens) }
        }
        var maximal = candidates.filter { candidate in
            let components = Set(candidate.components)
            return !candidates.contains { other in components.isStrictSubset(of: Set(other.components)) }
        }
        // A reading whose gap swallows another reading's words loses to it: in "took place in
        // Madrid", "take place" stands and "take … in" around "place" does not.
        let crossing = maximal.filter { candidate in
            let gap = Set(candidate.components.first!...candidate.components.last!).subtracting(candidate.components)
            return maximal.contains { other in !gap.isDisjoint(with: other.components) }
        }
        if crossing.count < maximal.count { maximal.removeAll { crossing.contains($0) } }
        let ranked = maximal.map { (match: $0, score: score($0)) }.sorted { $0.score > $1.score }
        guard let best = ranked.first else { return nil }
        if ranked.count > 1 {
            let second = ranked[1]
            // The same words read the same way by two entries is not a conflict.
            if second.match.components != best.match.components, best.score - second.score < Self.decisiveMargin { return nil }
        }
        return best.match
    }

    /// Whether selecting this word is reason enough to read the whole expression: "granted" in "take
    /// for granted" is, "for" is not. A phrasal verb's or idiom's verb always is, even "did" or
    /// "have", and an expression made only of function words, such as "more or less", is triggered
    /// by any of its words except articles, prepositions and the like.
    private func isAnchor(_ index: Int, of match: PhraseMatch, entry: PhraseEntry, tokens: [Token]) -> Bool {
        let word = tokens[index].lower
        guard !match.fillers.contains(index), !EnglishWordClasses.neverAnchors.contains(word) else { return false }
        if !EnglishWordClasses.functionWords.contains(word) { return true }
        if index == match.components.first, entry.category != .prepositional { return true }
        return match.components.allSatisfy { match.fillers.contains($0) || EnglishWordClasses.functionWords.contains(tokens[$0].lower) }
    }

    private func score(_ match: PhraseMatch) -> Float {
        let entry = lexicon.entries[match.entry]
        return 1 + 0.05 * Float(match.components.count) - 0.03 * Float(match.gapLength) - (entry.ambiguous ? 0.3 : 0)
    }

    /// Consecutive tokens joined into one range, with the spaces between them.
    static func ranges(of indices: [Int], in tokens: [Token]) -> [NSRange] {
        var ranges: [NSRange] = []
        var previous: Int?
        for index in indices {
            let range = tokens[index].range
            if let previous, index == previous + 1, let last = ranges.last {
                ranges[ranges.count - 1] = NSRange(location: last.location, length: NSMaxRange(range) - last.location)
            } else {
                ranges.append(range)
            }
            previous = index
        }
        return ranges
    }

    // MARK: Sentences

    static let sentenceLimit = 600

    /// The sentence holding `selection`, or nil when the selection crosses a sentence or line.
    static func sentence(in text: NSString, around selection: NSRange) -> NSRange? {
        let window = NSRange(location: max(0, selection.location - sentenceLimit),
                             length: min(text.length, NSMaxRange(selection) + sentenceLimit) - max(0, selection.location - sentenceLimit))
        let tokens = EnglishTokenizer.tokens(in: text, range: window)
        let sentences = EnglishTokenizer.sentenceBreaks(in: text, tokens: tokens)
        guard let sentence = sentences.first(where: {
            $0.location <= selection.location && NSMaxRange(selection) <= NSMaxRange($0) + trailingSpace(text, after: $0)
        }) else { return nil }
        // A sentence cut by the window is incomplete; analyze it only if it is not at the cut.
        let cutStart = window.location > 0 && sentence.location == tokens.first?.range.location
        let cutEnd = NSMaxRange(window) < text.length && NSMaxRange(sentence) == tokens.last.map { NSMaxRange($0.range) }
        guard !cutStart, !cutEnd, sentence.length <= sentenceLimit else { return nil }
        return sentence
    }

    private static func trailingSpace(_ text: NSString, after range: NSRange) -> Int {
        var index = NSMaxRange(range)
        while index < text.length, let scalar = Unicode.Scalar(text.character(at: index)),
              scalar.properties.isWhitespace, scalar != "\n" { index += 1 }
        return index - NSMaxRange(range)
    }

    // MARK: Analysis

    private func analysis(of sentence: String) -> SentenceAnalysis {
        if let cached = cache.withLock({ $0.value(for: sentence) }) { return cached }
        let source = sentence as NSString
        let tokens = EnglishTokenizer.tokens(in: source)
        let english = Self.isEnglish(sentence, tokens: tokens)
        let analysis = SentenceAnalysis(tokens: tokens, matches: english ? EnglishPatternMatcher.matches(in: tokens, lexicon: lexicon) : [],
                                        isEnglish: english)
        cache.withLock { $0.insert(analysis, for: sentence) }
        return analysis
    }

    /// Mostly Latin-script words, and those words not confidently another language. Only the Latin
    /// words are weighed, so an English quotation inside a Chinese paragraph still reads as English.
    static func isEnglish(_ sentence: String, tokens: [Token]) -> Bool {
        let words = tokens.filter(\.isWord)
        let latin = words.filter { $0.lower.unicodeScalars.allSatisfy(isLatin) }
        guard latin.count >= 2, Double(latin.count) >= Double(words.count) * 0.6 else { return false }
        let text = latin.map(\.lower).joined(separator: " ")
        guard text.utf16.count >= 12 else { return true }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
        let english = hypotheses[.english] ?? 0
        let other = hypotheses.filter { $0.key != .english }.map(\.value).max() ?? 0
        return english >= 0.2 || other < 0.6
    }
}

private func isLatin(_ scalar: Unicode.Scalar) -> Bool {
    scalar == "'" || scalar == "-" || (scalar.properties.isAlphabetic
        && (scalar.value <= 0x024F || (0x1E00...0x1EFF).contains(scalar.value)))
}

struct SentenceAnalysis: Sendable {
    let tokens: [Token]
    let matches: [PhraseMatch]
    let isEnglish: Bool
}

/// Two generations of analyses: lookups promote, and a full generation retires the older one, so
/// the cache stays bounded without bookkeeping per entry.
struct AnalysisCache: Sendable {
    static let generationSize = 256
    private var current: [String: SentenceAnalysis] = [:]
    private var previous: [String: SentenceAnalysis] = [:]

    mutating func value(for key: String) -> SentenceAnalysis? {
        if let value = current[key] { return value }
        guard let value = previous[key] else { return nil }
        insert(value, for: key)
        return value
    }

    mutating func insert(_ value: SentenceAnalysis, for key: String) {
        if current.count >= Self.generationSize {
            previous = current
            current = [:]
        }
        current[key] = value
    }
}
