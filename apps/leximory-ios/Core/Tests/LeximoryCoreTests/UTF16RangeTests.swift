import Foundation
import Testing
@testable import LeximoryCore

struct UTF16RangeTests {
    @Test func allEndpointPairsMatchCharacterBoundaries() throws {
        for text in ["", "abc", "a\r\nb", "e\u{301}o\u{308}", "日本語👩🏽‍💻🇫🇷🇨🇦", "한글", "क्‍ष العربية", "❤️1️⃣"] {
            let boundaries = Set(text.indices).union([text.endIndex])
            for start in 0...text.utf16.count {
                for end in start...text.utf16.count {
                    let candidate = UTF16Range(location: start, length: end - start)
                    if start < end, let range = Range(candidate.nsRange, in: text),
                       boundaries.contains(range.lowerBound), boundaries.contains(range.upperBound) {
                        #expect(try candidate.validated(in: text) == range)
                    } else {
                        #expect(throws: SelectionError.invalidRange) { try candidate.validated(in: text) }
                    }
                }
            }
        }
    }

    @Test func rejectsOutOfBoundsWithoutOverflow() {
        for (location, length) in [(-1, 1), (0, -1), (2, 1), (3, 1), (1, Int.max), (Int.max, 1)] {
            #expect(throws: SelectionError.invalidRange) {
                try UTF16Range(location: location, length: length).validated(in: "ab")
            }
        }
    }
}
