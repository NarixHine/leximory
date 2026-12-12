import Foundation

/// An occurrence of a lexicon expression in a sentence.
struct PhraseMatch: Sendable, Equatable {
    let entry: Int
    /// Token indices of the expression's words, ascending, including possessive and reflexive fillers.
    let components: [Int]
    /// Fillers such as "his" in "made up his mind": part of the surface, never a trigger.
    let fillers: [Int]
    /// Words skipped between parts of the expression.
    let gapLength: Int
}

/// Finds every lexicon expression in a tokenized sentence. Each token looks up only the patterns
/// whose first word can take its form; gaps are short and checked word by word, and each pattern
/// attempt has a fixed step budget, so repeated or hostile text cannot make matching expensive.
enum EnglishPatternMatcher {
    static let stepBudget = 96

    static func matches(in tokens: [Token], lexicon: PhraseLexicon) -> [PhraseMatch] {
        var results: [PhraseMatch] = []
        var seen: Set<[Int]> = []
        for start in tokens.indices where tokens[start].isWord {
            guard let references = lexicon.index[tokens[start].lower] else { continue }
            for reference in references {
                var state = State()
                let pattern = lexicon.entries[reference.entry].patterns[reference.pattern]
                guard match(pattern, 0, start, tokens, &state) else { continue }
                let key = [reference.entry] + state.components
                guard seen.insert(key).inserted else { continue }
                results.append(PhraseMatch(entry: reference.entry, components: state.components,
                                           fillers: state.fillers, gapLength: state.gaps))
            }
        }
        return results
    }

    private struct State {
        var components: [Int] = []
        var fillers: [Int] = []
        var gaps = 0
        var budget = EnglishPatternMatcher.stepBudget
    }

    private static func match(_ pattern: [PatternElement], _ element: Int, _ token: Int, _ tokens: [Token],
                              _ state: inout State) -> Bool {
        guard element < pattern.count else { return true }
        state.budget -= 1
        guard state.budget >= 0 else { return false }
        let current = pattern[element]
        guard current.optional else { return consume(pattern, element, token, tokens, &state) }
        let saved = (state.components.count, state.fillers.count, state.gaps)
        if consume(pattern, element, token, tokens, &state) { return true }
        state.components.removeSubrange(saved.0...)
        state.fillers.removeSubrange(saved.1...)
        state.gaps = saved.2
        return match(pattern, element + 1, token, tokens, &state)
    }

    private static func consume(_ pattern: [PatternElement], _ element: Int, _ token: Int, _ tokens: [Token],
                                _ state: inout State) -> Bool {
        let next = element + 1
        switch pattern[element].kind {
        case .word(let forms):
            guard token < tokens.count, tokens[token].kind != .punctuation, tokens[token].kind != .lineBreak,
                  forms.contains(tokens[token].lower) else { return false }
            return take(token, filler: false, pattern, next, tokens, &state)
        case .possessive:
            guard token < tokens.count, isPossessive(tokens[token]) else { return false }
            return take(token, filler: true, pattern, next, tokens, &state)
        case .reflexive:
            guard token < tokens.count, EnglishWordClasses.reflexives.contains(tokens[token].lower) else { return false }
            return take(token, filler: true, pattern, next, tokens, &state)
        case .gap(let minimum, let maximum):
            var length = 0
            while length < maximum, token + length < tokens.count,
                  isGapWord(tokens[token + length], first: length == 0) {
                length += 1
                guard length >= minimum else { continue }
                state.gaps += length
                if match(pattern, next, token + length, tokens, &state) { return true }
                state.gaps -= length
            }
            return false
        case .object(let constraint):
            guard token < tokens.count, startsObject(tokens, at: token, constraint) else { return false }
            return match(pattern, next, token, tokens, &state)
        case .boundary:
            guard isBoundary(tokens, at: token) else { return false }
            return match(pattern, next, token, tokens, &state)
        case .notObject:
            guard token >= tokens.count || !startsNominal(tokens[token]) else { return false }
            return match(pattern, next, token, tokens, &state)
        }
    }

    private static func take(_ token: Int, filler: Bool, _ pattern: [PatternElement], _ next: Int, _ tokens: [Token],
                             _ state: inout State) -> Bool {
        state.components.append(token)
        if filler { state.fillers.append(token) }
        if match(pattern, next, token + 1, tokens, &state) { return true }
        state.components.removeLast()
        if filler { state.fillers.removeLast() }
        return false
    }

    // MARK: Word evidence

    static func isPossessive(_ token: Token) -> Bool {
        EnglishWordClasses.possessiveDeterminers.contains(token.lower) || token.isPossessiveForm
    }

    /// A word that can stand inside a noun phrase between parts of an expression.
    static func isGapWord(_ token: Token, first: Bool) -> Bool {
        guard token.kind == .word || token.kind == .number else { return false }
        let word = token.lower
        if word == "of" { return !first }
        if word == "that" { return true }
        if word.contains("n't") { return false }
        return !EnglishWordClasses.prepositions.contains(word) && !EnglishWordClasses.conjunctions.contains(word)
            && !EnglishWordClasses.subordinators.contains(word) && !EnglishWordClasses.auxiliaries.contains(word)
            && !EnglishWordClasses.subjectPronouns.contains(word) && word != "not" && word != "to"
    }

    /// A determiner, possessive, pronoun or number: the start of a noun phrase.
    static func startsNominal(_ token: Token) -> Bool {
        let word = token.lower
        return token.kind == .number || EnglishWordClasses.determiners.contains(word)
            || EnglishWordClasses.possessiveDeterminers.contains(word) || EnglishWordClasses.objectPronouns.contains(word)
            || token.isPossessiveForm || word == "it"
    }

    /// Whether a noun phrase that can serve as the expression's object starts here.
    static func startsObject(_ tokens: [Token], at index: Int, _ constraint: ObjectConstraint) -> Bool {
        let token = tokens[index]
        guard token.kind == .word || token.kind == .number else { return false }
        let word = token.lower
        // "too much work", "so many people": a degree word before a quantifier opens a noun phrase.
        if degreeWords.contains(word), index + 1 < tokens.count, EnglishWordClasses.determiners.contains(tokens[index + 1].lower) {
            return startsObject(tokens, at: index + 1, constraint)
        }
        let opensClause = EnglishWordClasses.subordinators.contains(word) && !["that", "what", "which", "whose"].contains(word)
        if EnglishWordClasses.prepositions.contains(word) || EnglishWordClasses.conjunctions.contains(word) || opensClause
            || EnglishWordClasses.auxiliaries.contains(word) || EnglishWordClasses.subjectPronouns.contains(word)
            || word == "not" || word.contains("n't") || EnglishWordClasses.isAdverbLike(word) {
            return false
        }
        switch constraint {
        case .any:
            return true
        case .notPlace:
            let head = headNoun(tokens, from: index)
            return !isPlace(head)
        case .person:
            if EnglishWordClasses.objectPronouns.contains(word) || EnglishWordClasses.reflexives.contains(word) { return true }
            return EnglishWordClasses.personNouns.contains(headNoun(tokens, from: index))
        }
    }

    /// Nothing object-like follows, as in "The talks went on." or "They gave up smoking."
    static func isBoundary(_ tokens: [Token], at index: Int) -> Bool {
        guard index < tokens.count else { return true }
        let token = tokens[index]
        if token.kind == .punctuation || token.kind == .lineBreak { return true }
        // "ran out into the street" moves somewhere; it is not the expression used alone.
        if directions.contains(token.lower) { return false }
        if token.lower.hasSuffix("ing"), !startsNominal(token) { return true }
        guard startsObject(tokens, at: index, .any) else { return true }
        // A time adverbial is not an object: "showed up an hour late", "dragged on all day".
        return EnglishWordClasses.durations.contains(headNoun(tokens, from: index))
    }

    static let degreeWords: Set<String> = ["too", "so", "very", "far", "quite", "rather", "how"]
    /// After an intransitive phrasal verb these start a literal path: "ran out into the street",
    /// "looked out of the window". Longer expressions such as "run out of" are separate entries.
    static let directions: Set<String> = ["into", "onto", "toward", "towards", "across", "through", "along", "past", "of"]

    /// The last word of the noun phrase starting at `index`, before any "of", preposition, clause,
    /// adverb or second determiner.
    static func headNoun(_ tokens: [Token], from index: Int) -> String {
        var last = index
        var cursor = index
        while cursor < tokens.count, cursor - index < 6, tokens[cursor].lower != "of",
              isGapWord(tokens[cursor], first: cursor == index) {
            if cursor > index, startsNominal(tokens[cursor]) || EnglishWordClasses.isAdverbLike(tokens[cursor].lower) { break }
            last = cursor
            cursor += 1
        }
        return tokens[last].lower
    }

    private static func isPlace(_ word: String) -> Bool {
        if EnglishWordClasses.placeNouns.contains(word) { return true }
        if word.hasSuffix("s"), EnglishWordClasses.placeNouns.contains(String(word.dropLast())) { return true }
        if word.hasSuffix("es"), EnglishWordClasses.placeNouns.contains(String(word.dropLast(2))) { return true }
        return false
    }
}
