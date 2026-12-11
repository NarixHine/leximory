import Foundation
import Testing
@testable import LeximoryCore

@Suite struct VocabularyCheckTests {
    static let bank: VocabularyBank = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "App/Resources/VocabularyLevel/vocabulary-bank.json")
        return try! VocabularyBank(data: Data(contentsOf: url))
    }()

    /// A simulated reader who knows every word up to `ability` and claims made-up words with `overclaim`.
    private func run(_ language: String, ability: Int, overclaim: Double = 0, seed: UInt64 = 7) -> VocabularyCheck {
        let bank = Self.bank.languages[language]!
        var check = VocabularyCheck(language: language, version: Self.bank.version, seed: seed)
        var random = SeededRandom(seed: seed)
        while let prompt = check.prompt(in: bank) {
            switch prompt {
            case .word(let word):
                let rank = bank.words.first { $0.word == word }?.rank
                let claims = rank.map { $0 <= ability } ?? false
                check.answer(claims || Double.random(in: 0..<1, using: &random) < overclaim, in: bank)
            case .meaning(let word, _, _):
                let rank = bank.words.first { $0.word == word }!.rank
                check.answerMeaning(correct: rank <= ability)
            }
        }
        return check
    }

    @Test func bankCoversEachLanguageWithGlossesRanksAndLevels() {
        #expect(Set(Self.bank.languages.keys) == Set(VocabularyBank.languageCodes))
        for (_, language) in Self.bank.languages {
            #expect(language.words.count >= 80)
            #expect(language.pseudowords.count >= 12)
            #expect(language.words.allSatisfy { !$0.gloss.isEmpty && $0.rank > 0 })
            #expect(language.levels.last?.upTo == nil)
            #expect(language.sample.contains { $0.rank != nil })
        }
    }

    @Test(arguments: [("en", 2500), ("en", 9000), ("en", 25000), ("fr", 1500), ("fr", 8000), ("ja", 1200), ("ja", 10000)])
    func honestReadersLandNearTheirVocabulary(language: String, ability: Int) {
        let bank = Self.bank.languages[language]!
        let check = run(language, ability: ability)
        let estimate = Double(check.vocabularySize(in: bank))
        #expect(abs(log(estimate / Double(ability))) < 0.45, "estimated \(estimate) for \(ability)")
        #expect(check.realAnswers >= VocabularyCheck.minimumWords && check.realAnswers <= VocabularyCheck.maximumWords)
        #expect(check.progress(in: bank) == 1)
    }

    @Test func overclaimingIsDiscounted() {
        let bank = Self.bank.languages["en"]!
        let honest = run("en", ability: 6000).vocabularySize(in: bank)
        let boastful = run("en", ability: 6000, overclaim: 0.6).vocabularySize(in: bank)
        // Claims on made-up words and failed meaning questions keep the estimate near the truth.
        #expect(Double(boastful) < Double(honest) * 1.8)
    }

    @Test func aDraftReplaysTheSamePrompts() throws {
        let bank = Self.bank.languages["fr"]!
        var check = VocabularyCheck(language: "fr", version: 1, seed: 42)
        for _ in 0..<6 {
            if case .meaning = check.prompt(in: bank) { check.answerMeaning(correct: true) } else { check.answer(true, in: bank) }
        }
        let restored = try JSONDecoder().decode(VocabularyCheck.self, from: JSONEncoder().encode(check))
        #expect(restored.prompt(in: bank) == check.prompt(in: bank))
    }

    @Test func meaningQuestionsOfferTheGlossAmongDistinctOptions() {
        let bank = Self.bank.languages["ja"]!
        var check = VocabularyCheck(language: "ja", version: 1, seed: 3)
        var asked = false
        while let prompt = check.prompt(in: bank), !asked {
            switch prompt {
            case .word: check.answer(true, in: bank)
            case .meaning(let word, let options, let answer):
                #expect(options.count == 4 && Set(options).count == 4)
                #expect(options[answer] == bank.words.first { $0.word == word }?.gloss)
                asked = true
            }
        }
        #expect(asked)
    }

    @Test func meaningOptionsNeverShareACharacterOfMeaning() {
        for (code, bank) in Self.bank.languages {
            for seed in UInt64(1)...30 {
                var check = VocabularyCheck(language: code, version: Self.bank.version, seed: seed)
                while let prompt = check.prompt(in: bank) {
                    switch prompt {
                    case .word: check.answer(true, in: bank)
                    case .meaning(let word, let options, _):
                        let characters = options.map(VocabularyCheck.meaningCharacters)
                        for (index, first) in characters.enumerated() {
                            for second in characters.dropFirst(index + 1) {
                                #expect(first.isDisjoint(with: second), "\(word): \(options)")
                            }
                        }
                        check.answerMeaning(correct: true)
                    }
                }
            }
        }
    }

    /// Between neighbouring level cut-offs, each of the four slider steps changes what the sample
    /// paragraph underlines.
    @Test func everySliderStepMovesASampleUnderline() {
        for (code, bank) in Self.bank.languages {
            let ranks = bank.sample.compactMap(\.rank).map(Double.init)
            let cutoffs = bank.levels.compactMap(\.upTo).map(Double.init)
            for (lower, upper) in zip(cutoffs, cutoffs.dropFirst()) {
                let vocabulary = Int((lower * upper).squareRoot())
                let thresholds = (-2...2).map { VocabularyLevel.threshold(vocabulary: vocabulary, adjustment: $0) }
                for (high, low) in zip(thresholds, thresholds.dropFirst()) {
                    #expect(ranks.contains { $0 > low && $0 <= high }, "\(code) at \(vocabulary) between \(Int(low)) and \(Int(high))")
                }
            }
        }
    }

    @Test func stoppingEarlyNeedsEnoughAnswers() {
        let bank = Self.bank.languages["en"]!
        var check = VocabularyCheck(language: "en", version: 1, seed: 9)
        check.stopEarly(in: bank)
        #expect(check.prompt(in: bank) != nil)
        while check.realAnswers < VocabularyCheck.minimumForEarlyResult {
            if case .meaning = check.prompt(in: bank) { check.answerMeaning(correct: false) } else { check.answer(false, in: bank) }
        }
        if case .meaning = check.prompt(in: bank) { check.answerMeaning(correct: false) }
        check.stopEarly(in: bank)
        #expect(check.prompt(in: bank) == nil)
    }

    @Test func adjustmentMovesTheThresholdBothWays() {
        let level = VocabularyLevel(language: "en", vocabularySize: 10000, adjustment: 0, testedAt: "")
        #expect(VocabularyLevel.threshold(vocabulary: 10000, adjustment: 2) < level.threshold)
        #expect(VocabularyLevel.threshold(vocabulary: 10000, adjustment: -2) > level.threshold)
    }
}
