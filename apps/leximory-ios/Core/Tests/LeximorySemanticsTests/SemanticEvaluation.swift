import Foundation
@testable import LeximorySemantics

/// One evaluation line: a sentence, what the learner selected and how, and the expected reading.
struct EvaluationCase {
    let category: String
    let modality: SelectionModality
    let text: String
    let selection: NSRange
    /// Components joined by " … ", or nil to keep the literal selection.
    let expected: String?
    let source: String

    static func load(_ name: String) throws -> [EvaluationCase] {
        guard let url = Bundle.module.url(forResource: name, withExtension: "tsv", subdirectory: "Evaluation") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try parse(String(contentsOf: url, encoding: .utf8), source: name)
    }

    static func parse(_ contents: String, source: String) throws -> [EvaluationCase] {
        try contents.components(separatedBy: "\n").enumerated().compactMap { number, line in
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            let columns = line.components(separatedBy: "\t")
            guard columns.count == 4, let modality = ["p": SelectionModality.pencil, "f": .finger][columns[1]] else {
                throw EvaluationError(line: "\(source):\(number + 1)")
            }
            let marked = columns[2].replacingOccurrences(of: "\\n", with: "\n") as NSString
            let open = marked.range(of: "{"), close = marked.range(of: "}")
            guard open.location != NSNotFound, close.location != NSNotFound, close.location > open.location + 1 else {
                throw EvaluationError(line: "\(source):\(number + 1)")
            }
            let text = (marked.replacingCharacters(in: close, with: "") as NSString).replacingCharacters(in: open, with: "")
            return EvaluationCase(category: columns[0], modality: modality, text: text,
                                  selection: NSRange(location: open.location, length: close.location - open.location - 1),
                                  expected: columns[3] == "=" ? nil : columns[3], source: "\(source):\(number + 1)")
        }
    }

    func run(_ engine: SemanticSelectionEngine) -> (actual: String?, selection: SemanticSelection?) {
        let result = engine.resolve(in: text, evidence: SelectionEvidence(range: selection, modality: modality))
        return (result?.displayForm(in: text as NSString), result)
    }
}

struct EvaluationError: Error, CustomStringConvertible {
    let line: String
    var description: String { "Malformed evaluation line \(line)" }
}

/// Counts for the report. An expansion is correct only when its components are exactly the expected ones.
struct EvaluationScore {
    var correct = 0
    /// Expanded to the wrong components where an expansion was expected.
    var wrong = 0
    var missed = 0
    /// Expanded where the literal selection was expected.
    var falseExpansions = 0
    var keptLiteral = 0
    var failures: [String] = []

    var expansions: Int { correct + wrong + falseExpansions }
    var positives: Int { correct + wrong + missed }
    var literals: Int { falseExpansions + keptLiteral }
    var total: Int { positives + literals }
    var precision: Double { expansions == 0 ? 1 : Double(correct) / Double(expansions) }
    var recall: Double { positives == 0 ? 1 : Double(correct) / Double(positives) }
    var falseExpansionRate: Double { literals == 0 ? 0 : Double(falseExpansions) / Double(literals) }
    var abstentionRate: Double { total == 0 ? 0 : Double(total - expansions) / Double(total) }

    mutating func record(expected: String?, actual: String?, label: String) {
        switch (expected, actual) {
        case (nil, nil): keptLiteral += 1
        case (nil, let actual?): falseExpansions += 1; failures.append("\(label): expanded to “\(actual)”")
        case (let expected?, nil): missed += 1; failures.append("\(label): missed “\(expected)”")
        case (let expected?, let actual?):
            if expected == actual { correct += 1 } else {
                wrong += 1; failures.append("\(label): expected “\(expected)”, got “\(actual)”")
            }
        }
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        var sum = lhs
        sum.correct += rhs.correct; sum.wrong += rhs.wrong; sum.missed += rhs.missed
        sum.falseExpansions += rhs.falseExpansions; sum.keptLiteral += rhs.keptLiteral
        sum.failures += rhs.failures
        return sum
    }

    /// Wilson score interval for a proportion, as a percentage string.
    static func interval(_ successes: Int, _ trials: Int) -> String {
        guard trials > 0 else { return "n/a" }
        let z = 1.96, n = Double(trials), p = Double(successes) / n
        let centre = (p + z * z / (2 * n)) / (1 + z * z / n)
        let half = z * ((p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()) / (1 + z * z / n)
        return String(format: "%.1f%% [%.1f–%.1f]", p * 100, max(0, centre - half) * 100, min(1, centre + half) * 100)
    }

    var summary: String {
        """
        n=\(total) expansions=\(expansions) correct=\(correct) wrong=\(wrong) missed=\(missed) falseExpansions=\(falseExpansions)
          precision \(Self.interval(correct, expansions))
          recall \(Self.interval(correct, positives))
          false expansion on literal cases \(Self.interval(falseExpansions, literals))
          abstention \(String(format: "%.1f%%", abstentionRate * 100))
        """
    }
}
