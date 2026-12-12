import Foundation

/// A word, number or punctuation mark of English text, located by UTF-16 range.
struct Token: Sendable, Equatable {
    enum Kind: UInt8, Sendable { case word, number, punctuation, lineBreak }
    let range: NSRange
    /// Lowercased, with typographic apostrophes and hyphens folded to ASCII.
    let lower: String
    let kind: Kind
    let capitalized: Bool

    var isWord: Bool { kind == .word }
    /// "John's", "one's", "the students'".
    var isPossessiveForm: Bool {
        kind == .word && lower.count > 2 && (lower.hasSuffix("'s") || lower.hasSuffix("s'"))
    }
}

/// Deterministic tokenization for short passages. Words keep internal apostrophes and hyphens, so
/// "don't", "John's" and "well-being" are single tokens, and every token maps back to its exact
/// UTF-16 range, never splitting a composed character.
enum EnglishTokenizer {
    static func tokens(in text: NSString, range: NSRange? = nil) -> [Token] {
        let range = range ?? NSRange(location: 0, length: text.length)
        var tokens: [Token] = []
        var index = range.location
        let end = NSMaxRange(range)
        while index < end {
            let composed = text.rangeOfComposedCharacterSequence(at: index)
            let unit = scalar(in: text, at: index)
            if unit.properties.isWhitespace || isLineBreak(unit) {
                if isLineBreak(unit) {
                    tokens.append(Token(range: composed, lower: "\n", kind: .lineBreak, capitalized: false))
                }
                index = NSMaxRange(composed)
            } else if isWordCharacter(unit) {
                let start = index
                var cursor = NSMaxRange(composed)
                var digitsOnly = unit.properties.numericType != nil
                while cursor < end {
                    let next = scalar(in: text, at: cursor)
                    let nextRange = text.rangeOfComposedCharacterSequence(at: cursor)
                    if isWordCharacter(next) {
                        digitsOnly = digitsOnly && next.properties.numericType != nil
                        cursor = NSMaxRange(nextRange)
                    } else if isJoiner(next), NSMaxRange(nextRange) < end,
                              isWordCharacter(scalar(in: text, at: NSMaxRange(nextRange))) {
                        cursor = NSMaxRange(nextRange)
                    } else if isApostrophe(next), !digitsOnly {
                        // A trailing possessive apostrophe: "the students' rooms".
                        let previous = text.character(at: cursor - 1)
                        let after = NSMaxRange(nextRange) < end ? scalar(in: text, at: NSMaxRange(nextRange)) : " "
                        if (previous == 0x73 || previous == 0x53), !isWordCharacter(after) {
                            cursor = NSMaxRange(nextRange)
                        }
                        break
                    } else {
                        break
                    }
                }
                let tokenRange = NSRange(location: start, length: cursor - start)
                let raw = text.substring(with: tokenRange)
                tokens.append(Token(range: tokenRange, lower: normalize(raw), kind: digitsOnly ? .number : .word,
                                    capitalized: unit.properties.isUppercase))
                index = cursor
            } else {
                tokens.append(Token(range: composed, lower: normalize(text.substring(with: composed)), kind: .punctuation,
                                    capitalized: false))
                index = NSMaxRange(composed)
            }
        }
        return tokens
    }

    /// Ranges of the sentences in `text`. Breaks at line breaks and at terminal punctuation followed
    /// by space, except after common abbreviations and initials. Any closing quotes or brackets stay
    /// with the sentence they close.
    static func sentences(in text: NSString) -> [NSRange] {
        sentenceBreaks(in: text, tokens: tokens(in: text))
    }

    static func sentenceBreaks(in text: NSString, tokens: [Token]) -> [NSRange] {
        var sentences: [NSRange] = []
        var start: Int?
        var last: Int?
        func close() {
            if let start, let last { sentences.append(NSRange(location: start, length: last - start)) }
            start = nil; last = nil
        }
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if token.kind == .lineBreak { close(); index += 1; continue }
            if start == nil { start = token.range.location }
            last = NSMaxRange(token.range)
            if token.kind == .punctuation, terminal.contains(token.lower), !isAbbreviation(before: index, in: tokens) {
                while index + 1 < tokens.count, tokens[index + 1].kind == .punctuation,
                      closing.contains(tokens[index + 1].lower) || terminal.contains(tokens[index + 1].lower) {
                    index += 1
                    last = NSMaxRange(tokens[index].range)
                }
                let followedBySpace = index + 1 >= tokens.count
                    || tokens[index + 1].range.location > NSMaxRange(tokens[index].range)
                    || tokens[index + 1].kind == .lineBreak
                if followedBySpace { close() }
            }
            index += 1
        }
        close()
        return sentences
    }

    static func normalize(_ raw: String) -> String {
        var result = ""
        result.reserveCapacity(raw.utf8.count)
        for scalar in raw.lowercased().unicodeScalars {
            switch scalar {
            case "\u{2019}", "\u{2018}", "\u{02BC}", "\u{FF07}": result.unicodeScalars.append("'")
            case "\u{2010}", "\u{2011}", "\u{2012}": result.unicodeScalars.append("-")
            case "\u{00AD}": continue
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    // MARK: Characters

    private static let terminal: Set<String> = [".", "!", "?", "…"]
    private static let closing: Set<String> = ["\"", "'", ")", "]", "”", "’", "»", "」", "』"]
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "st", "sr", "jr", "vs", "etc", "e.g", "i.e", "fig", "no", "vol",
        "ca", "approx", "dept", "gen", "gov", "lt", "col", "sgt", "capt", "rev", "inc", "ltd", "co", "corp",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec", "u.s", "u.k",
    ]

    private static func isAbbreviation(before index: Int, in tokens: [Token]) -> Bool {
        guard tokens[index].lower == ".", index > 0 else { return false }
        let previous = tokens[index - 1]
        guard previous.kind == .word, NSMaxRange(previous.range) == tokens[index].range.location else { return false }
        // Initials such as "J. R." and dotted abbreviations such as "e.g." do not end sentences.
        return abbreviations.contains(previous.lower) || previous.lower.count == 1
    }

    private static func scalar(in text: NSString, at index: Int) -> Unicode.Scalar {
        let unit = text.character(at: index)
        if UTF16.isLeadSurrogate(unit), index + 1 < text.length {
            let trail = text.character(at: index + 1)
            if UTF16.isTrailSurrogate(trail) {
                return UTF16.decode(UTF16.EncodedScalar([unit, trail]))
            }
        }
        return Unicode.Scalar(unit) ?? " "
    }

    private static func isWordCharacter(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        return properties.isAlphabetic || properties.numericType != nil || properties.generalCategory == .nonspacingMark
    }

    private static func isApostrophe(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "'" || scalar == "\u{2019}" || scalar == "\u{02BC}"
    }

    /// Characters that join two word parts: apostrophes, hyphens and soft hyphens.
    private static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        isApostrophe(scalar) || scalar == "-" || scalar == "\u{2010}" || scalar == "\u{2011}" || scalar == "\u{00AD}"
    }

    private static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "\n" || scalar == "\r" || scalar == "\u{2028}" || scalar == "\u{2029}"
    }
}
