import LeximoryCore
import Testing

struct HighlightFootnotesTests {
    @Test(arguments: [
        ("The river was calm.12", "The river was calm."),
        ("The river was calm12", "The river was calm"),
        ("the river was calm,3", "the river was calm,"),
        ("“The river was calm.”4 ", "“The river was calm.”"),
        ("The river was calm¹²", "The river was calm"),
        ("The river was calm.[3]", "The river was calm."),
        ("The river was calm.³[4]", "The river was calm."),
        ("雨の庭で本を読んだ。12", "雨の庭で本を読んだ。"),
        ("雨の庭で本を読んだ²", "雨の庭で本を読んだ"),
        ("學而時習之，不亦說乎？3", "學而時習之，不亦說乎？"),
    ])
    func removesFootnoteMarkers(quote: String, expected: String) {
        #expect(HighlightFootnotes.trimmingTrailingMarker(quote) == expected)
    }

    @Test(arguments: ["It happened in 1990", "Chapter 12", "pi is 3.14", "about 1,000", "an old mp3", "the COVID19",
                      "her iPhone15", "back in the '92", "12", "Route 66.", "第3"])
    func keepsNumbersThatArePartOfTheText(quote: String) {
        #expect(HighlightFootnotes.trimmingTrailingMarker(quote) == quote)
    }
}
