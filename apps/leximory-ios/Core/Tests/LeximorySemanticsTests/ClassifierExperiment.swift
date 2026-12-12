import Foundation
import Testing
@testable import LeximorySemantics

/// Milestone E: does a logistic regression over candidate features choose better than the
/// deterministic ranker? Trains on the tuning corpus, scores both on the held-out corpora, and
/// prints the comparison. The engine ships the deterministic ranker; see SEMANTIC-SELECTION.md.
@Suite struct ClassifierExperiment {
    struct Candidate { let features: [Double]; let display: String }

    static func candidates(_ test: EvaluationCase, engine: SemanticSelectionEngine) -> [Candidate] {
        let text = test.text as NSString
        guard let sentence = SemanticSelectionEngine.sentence(in: text, around: test.selection) else { return [] }
        let sentenceText = text.substring(with: sentence) as NSString
        let local = NSRange(location: test.selection.location - sentence.location, length: test.selection.length)
        let (tokens, matches) = engine.matches(in: sentenceText as String)
        let selected = Set(tokens.indices.filter { tokens[$0].isWord && (tokens[$0].range.intersection(local)?.length ?? 0) > 0 })
        guard !selected.isEmpty else { return [] }
        let found = matches.filter { selected.isSubset(of: $0.components) && $0.components.count > selected.count }
        return found.map { match in
            let entry = engine.lexicon.entries[match.entry]
            let last = match.components.last! + 1
            let next = last < tokens.count ? tokens[last] : nil
            let first = selected.min()!
            let nested = found.contains { Set(match.components).isStrictSubset(of: Set($0.components)) }
            var features: [Double] = [1, entry.ambiguous ? 1 : 0, Double(match.gapLength), Double(match.components.count),
                                      first == match.components.first ? 1 : 0,
                                      EnglishWordClasses.functionWords.contains(tokens[first].lower) ? 1 : 0,
                                      next.map { EnglishPatternMatcher.startsNominal($0) ? 1 : 0 } ?? 0,
                                      next.map { EnglishWordClasses.prepositions.contains($0.lower) ? 1 : 0 } ?? 0,
                                      next.map { $0.kind == .punctuation ? 1 : 0 } ?? 1,
                                      nested ? 1 : 0, Double(found.count), Double(selected.count),
                                      test.modality == .finger ? 1 : 0]
            features += ExpressionCategory.allCases.map { $0 == entry.category ? 1 : 0 }
            let display = SemanticSelectionEngine.ranges(of: match.components, in: tokens)
                .map { sentenceText.substring(with: $0) }.joined(separator: " … ")
            return Candidate(features: features, display: display)
        }
    }

    static func train(_ data: [(features: [Double], label: Double)]) -> [Double] {
        var weights = [Double](repeating: 0, count: data.first?.features.count ?? 0)
        for _ in 0..<400 {
            var gradient = [Double](repeating: 0, count: weights.count)
            for (features, label) in data {
                let p = 1 / (1 + exp(-zip(weights, features).map(*).reduce(0, +)))
                for i in weights.indices { gradient[i] += (p - label) * features[i] }
            }
            for i in weights.indices { weights[i] -= 0.05 * (gradient[i] / Double(data.count) + 0.01 * weights[i]) }
        }
        return weights
    }

    @Test func compareWithDeterministicRanker() throws {
        let engine = SemanticSelectionEngine.english!
        let training = try EvaluationCase.load("tuning").flatMap { test in
            Self.candidates(test, engine: engine).map { (features: $0.features, label: $0.display == test.expected ? 1.0 : 0.0) }
        }
        let weights = Self.train(training)
        var learned = EvaluationScore(), deterministic = EvaluationScore()
        for name in ["heldout", "heldout-2"] {
            for test in try EvaluationCase.load(name) {
                let scored = Self.candidates(test, engine: engine).map {
                    (display: $0.display, p: 1 / (1 + exp(-zip(weights, $0.features).map(*).reduce(0, +))))
                }
                let best = scored.max { $0.p < $1.p }
                learned.record(expected: test.expected, actual: best.flatMap { $0.p >= 0.5 ? $0.display : nil }, label: test.source)
                deterministic.record(expected: test.expected, actual: test.run(engine).actual, label: test.source)
            }
        }
        print("Classifier experiment: \(training.count) training candidates\nLogistic regression:\n\(learned.summary)\nDeterministic ranker:\n\(deterministic.summary)")
        #expect(!training.isEmpty)
    }
}
