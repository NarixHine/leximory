import Foundation
import Testing
import LeximoryCore

struct ReaderTextChangesTests {
    @Test func keepsRepeatedWordsAndTranslatesOffsetsThroughRewrites() {
        let previous = "🙂 Café beside the bank. Later, the bank closed for the evening."
        let current = "😃 Café by the bank! Later, the bank closed for the night."
        let changes = ReaderTextChanges(previous: previous, current: current)
        let original = previous as NSString, revised = current as NSString
        let result = NSMutableString(string: previous)
        for edit in changes.edits.reversed() {
            #expect(Range(edit.previous, in: previous) != nil)
            #expect(Range(edit.current, in: current) != nil)
            result.replaceCharacters(in: edit.previous, with: revised.substring(with: edit.current))
        }
        #expect(result as String == current)
        for options: NSString.CompareOptions in [[], .backwards] {
            let before = original.range(of: "bank", options: options)
            let after = revised.range(of: "bank", options: options)
            #expect(changes.retaining(before) == after)
            #expect(changes.position(afterUpdating: before.location) == after.location)
        }
    }

    @Test func identicalProseProducesNoEdits() {
        let text = "🙂 Text with a cafe\u{301}."
        let changes = ReaderTextChanges(previous: text, current: text)
        #expect(changes.edits.isEmpty)
        let range = NSRange(location: 0, length: text.utf16.count)
        #expect(changes.retaining(range) == range)
    }
}
