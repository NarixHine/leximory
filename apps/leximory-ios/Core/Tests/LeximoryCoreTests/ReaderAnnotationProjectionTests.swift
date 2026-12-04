import Foundation
import Testing
@testable import LeximoryCore

struct ReaderAnnotationProjectionTests {
    private let id = TextID(rawValue: "article")

    @Test func definitionsKeepTheirOwnOccurrencesThroughPunctuationAndProseEdits() throws {
        let original = "🙂 Café beside the bank. Later, the bank closed for the evening."
        let revised = "🙂 Café by the bank! Later, the bank closed for the night."
        let first = (revised as NSString).range(of: "bank")
        let second = (revised as NSString).range(of: "bank", options: .backwards)
        let document = article(revised, revision: "2", annotations: [
            annotation("River edge", in: first), annotation("Financial institution", in: second)
        ])
        let display = ReaderLayout(document: article(original, revision: "1"))
        let projection = ReaderAnnotationProjection(display: display, canonical: ReaderLayout(document: document))
        let definitions = projection.annotations(textID: id, revision: document.revision)
        #expect(definitions.map(\.range) == [
            (original as NSString).range(of: "bank"), (original as NSString).range(of: "bank", options: .backwards)
        ])
        #expect(definitions.map(\.definition.definition) == ["River edge", "Financial institution"])
        let selection = try projection.selection((original as NSString).range(of: "bank", options: .backwards),
                                                 document: document, textID: id)
        #expect(selection.revision == document.revision)
        #expect(selection.blockID == "block-2")
        #expect(selection.range.nsRange == second)
        #expect(selection.text == "bank")
    }

    @Test func changedWordsCannotBeSelectedOrReceiveUnrelatedDefinitions() {
        let original = "The cafe\u{301} is on this street."
        let revised = "The cafe is on that avenue."
        let document = article(revised, revision: "2", annotations: [
            annotation("Road", in: (revised as NSString).range(of: "avenue")),
            annotation("Coffee shop", in: (revised as NSString).range(of: "cafe"))
        ])
        let projection = ReaderAnnotationProjection(display: ReaderLayout(document: article(original, revision: "1")),
                                                    canonical: ReaderLayout(document: document))
        #expect(projection.annotations(textID: id, revision: document.revision).isEmpty)
        #expect(throws: SelectionError.staleRevision) {
            try projection.selection((original as NSString).range(of: "street"), document: document, textID: id)
        }
    }

    private func article(_ text: String, revision: String, annotations: [RenderSpan] = []) -> ReadingDocument {
        let block = RenderBlock(id: "block-" + revision, kind: .paragraph,
            sourceRange: UTF16Range(location: 0, length: text.utf16.count), displayText: text, spans: annotations,
            audioId: nil, notice: nil)
        return ReadingDocument(version: 1, revision: String(repeating: revision, count: 64), source: text, blocks: [block])
    }

    private func annotation(_ definition: String, in range: NSRange) -> RenderSpan {
        RenderSpan(range: UTF16Range(location: range.location, length: range.length),
                   style: .definition(Definition(lemma: "", definition: definition)))
    }
}
