@testable import LeximoryCore
import Testing

struct HighlightPassagesTests {
    private typealias Entry = HighlightPassages.Entry<Int>

    @Test(arguments: [
        // One sentence: the omitted words become an ellipsis.
        ("en", "The river", " we walked beside every morning ", "was calm.", "The river … was calm."),
        // A sentence ends between them.
        ("en", "The river was calm.", " We walked on. ", "The garden", nil),
        ("en", "The river was calm", ". ", "The garden was quiet.", nil),
        // Abbreviations do not end a sentence.
        ("en", "Mr.", " Smith said that ", "the river was calm.", "Mr. … the river was calm."),
        // Punctuation alone is shown as written.
        ("en", "The river", ", ", "calm and wide", "The river, calm and wide"),
        ("en", "The river", " ", "was calm.", "The river was calm."),
        ("en", "The river", "", "side was calm.", "The riverside was calm."),
        // Soft line breaks are spaces; paragraph breaks always separate.
        ("en", "The river", "\nwe walked\nbeside ", "was calm.", "The river … was calm."),
        ("en", "The river", "\n\n", "was calm.", nil),
        ("en", "The river", "\u{2029}", "was calm.", nil),
        ("fr", "La rivière", " que nous longions ", "était calme.", "La rivière … était calme."),
        ("fr", "La rivière était calme.", " Puis ", "le jardin", nil),
        ("ja", "雨の庭で", "静かに", "本を読んだ。", "雨の庭で…本を読んだ。"),
        ("ja", "雨が降った。", "朝になると", "庭は静かだった。", nil),
        ("ja", "雨の", "\n", "庭", "雨の庭"),
        ("zh", "學而時習之", "，", "不亦說乎？", "學而時習之，不亦說乎？"),
        ("zh", "學而時習之，不亦說乎？", "有朋自遠方來，", "不亦樂乎？", nil),
        ("nl", "De rivier", " waar we langs liepen ", "was kalm.", "De rivier … was kalm."),
    ] as [(String, String, String, String, String?)])
    func joinsWithinASentence(language: String, first: String, gap: String, second: String, expected: String?) {
        let passages = HighlightPassages.group([Entry(id: 1, quote: first, gapBefore: nil),
                                                Entry(id: 2, quote: second, gapBefore: gap)], language: language)
        if let expected {
            #expect(passages.map(\.ids) == [[1, 2]])
            #expect(passages.first?.text == expected)
        } else {
            #expect(passages.map(\.ids) == [[1], [2]])
        }
    }

    @Test func ellipsisIsAPieceOfItsOwn() {
        let passage = HighlightPassages.group([Entry(id: 1, quote: " The river ", gapBefore: nil),
                                               Entry(id: 2, quote: "was calm.", gapBefore: " we saw ")], language: "en")
        #expect(passage.first?.pieces == [.quote("The river"), .ellipsis(spaced: true), .quote("was calm.")])
    }

    @Test func joinsARunAndStartsAgainAfterASentenceEnds() {
        let passages = HighlightPassages.group([
            Entry(id: 1, quote: "The river", gapBefore: nil),
            Entry(id: 2, quote: "was calm", gapBefore: " we saw "),
            Entry(id: 3, quote: "and wide.", gapBefore: " "),
            Entry(id: 4, quote: "The garden", gapBefore: " Then we walked home. "),
            Entry(id: 5, quote: "was quiet.", gapBefore: nil),
        ], language: "en")
        #expect(passages.map(\.ids) == [[1, 2, 3], [4], [5]])
        #expect(passages.first?.text == "The river … was calm and wide.")
    }

    @Test func longGapsAndRefusedPairsStayApart() {
        let long = " and" + String(repeating: " on", count: 300) + " "
        #expect(HighlightPassages.group([Entry(id: 1, quote: "The river", gapBefore: nil),
                                         Entry(id: 2, quote: "was calm.", gapBefore: long)], language: "en").count == 2)
        #expect(HighlightPassages.group([Entry(id: 1, quote: "The river", gapBefore: nil),
                                         Entry(id: 2, quote: "was calm.", gapBefore: " ")], language: "en",
                                        canJoin: { _, _ in false }).count == 2)
    }
}
