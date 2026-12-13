import Foundation

public enum HighlightFootnotes {
    /// Removes a footnote reference that a selection picked up at its end, such as
    /// "was calm.12", "calm¹²" or "calm[3]". Only marks that cannot be part of the
    /// prose are removed: numbers after a space ("in 1990"), decimals and thousands
    /// ("3.14", "1,000") and names with digits ("mp3", "COVID19", "iPhone15") stay.
    public static func trimmingTrailingMarker(_ quote: String) -> String {
        var text = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        while let marker = trailingMarker(in: text) {
            text = String(text[..<marker]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.isEmpty ? quote : text
    }

    private static func trailingMarker(in text: String) -> String.Index? {
        // Superscript digits and bracketed numbers are never prose at the end of a highlight.
        if let match = text.firstMatch(of: #/(?:[\u{2070}\u{00B9}\u{00B2}\u{00B3}\u{2074}-\u{2079}]+|\[\d{1,3}\])$/#),
           match.range.lowerBound > text.startIndex {
            return match.range.lowerBound
        }
        guard let match = text.firstMatch(of: #/\d{1,3}$/#), match.range.lowerBound > text.startIndex else { return nil }
        let before = text[..<match.range.lowerBound]
        let attached = before.last!
        // After punctuation that closes a word, as in "calm.12", not "3.14" or "the '92".
        if ".,;:!?)]\"'”’»」』。，、；：！？）】".contains(attached) {
            guard let word = before.dropLast().last, !word.isWhitespace, !word.isNumber else { return nil }
            return match.range.lowerBound
        }
        // After a lowercase word of three letters or more, as in "calm12", not "mp3" or "iPhone15".
        guard attached.isLowercase,
              let word = before.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last,
              word.count >= 3, word.last == attached,
              word.allSatisfy(\.isLetter), word.dropFirst().allSatisfy(\.isLowercase) else { return nil }
        return match.range.lowerBound
    }
}
