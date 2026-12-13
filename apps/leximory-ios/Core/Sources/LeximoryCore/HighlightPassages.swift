import Foundation
import NaturalLanguage

/// Joins highlights that fall within one sentence into a single passage for the
/// highlight overview, so "The river … was calm." reads as the sentence it came from.
///
/// The reader that renders the book supplies the highlights in reading order, each
/// with the source text between it and the previous highlight. The reader knows the
/// source; this type only decides, from text, where a sentence ends. A `nil` gap means
/// the reader could not place the two highlights next to each other, such as in
/// different chapters, and they are never joined.
public enum HighlightPassages {
    public struct Entry<ID: Hashable>: Equatable {
        public let id: ID
        public let quote: String
        /// The source text between the previous entry and this one. Paragraph breaks
        /// are "\n\n" or U+2029. Single line breaks are treated as spaces.
        public let gapBefore: String?
        public init(id: ID, quote: String, gapBefore: String?) {
            self.id = id; self.quote = quote; self.gapBefore = gapBefore
        }
    }

    public enum Piece: Equatable, Sendable {
        case quote(String)
        /// Source text short enough to show as is, such as a space or ", ".
        case join(String)
        /// Omitted source text, set off by spaces in scripts written with them.
        case ellipsis(spaced: Bool)
    }

    public struct Passage<ID: Hashable>: Equatable {
        public let ids: [ID]
        public let pieces: [Piece]
        public var text: String {
            pieces.map { piece in
                switch piece {
                case .quote(let text), .join(let text): text
                case .ellipsis(let spaced): spaced ? " … " : "…"
                }
            }.joined()
        }
    }

    /// A gap longer than this is not shown as one sentence even if no boundary is found,
    /// since the ellipsis would stand for most of a page.
    static let maximumGap = 600
    /// Context on each side of a gap that the sentence tokenizer sees.
    static let context = 200

    /// Groups entries in the order given. `canJoin` can keep entries apart for reasons
    /// outside the text, such as different highlight colors.
    public static func group<ID>(_ entries: [Entry<ID>], language: String,
                                 canJoin: (ID, ID) -> Bool = { _, _ in true }) -> [Passage<ID>] {
        var passages: [(ids: [ID], pieces: [Piece])] = []
        var previous: Entry<ID>?
        for entry in entries {
            let quote = entry.quote.trimmingCharacters(in: .whitespacesAndNewlines)
            if let previous, let gap = entry.gapBefore, canJoin(previous.id, entry.id),
               let separator = separator(after: previous.quote, gap: gap, before: quote, language: language) {
                passages[passages.count - 1].ids.append(entry.id)
                passages[passages.count - 1].pieces += [separator, .quote(quote)]
            } else {
                passages.append(([entry.id], [.quote(quote)]))
            }
            previous = Entry(id: entry.id, quote: quote, gapBefore: entry.gapBefore)
        }
        return passages.map { Passage(ids: $0.ids, pieces: $0.pieces) }
    }

    /// What goes between two highlights of one sentence, or nil when they belong to
    /// different sentences.
    static func separator(after previous: String, gap: String, before next: String, language: String) -> Piece? {
        let previous = previous.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = next.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !previous.isEmpty, !next.isEmpty, gap.count <= maximumGap,
              gap.firstMatch(of: #/\n[ \t]*\n|\u{2029}/#) == nil else { return nil }
        let gap = collapsingWhitespace(gap)
        guard sameSentence(previous, gap: gap, next, language: language) else { return nil }
        // Scripts written without spaces join directly, as the source has them.
        let unspaced = writtenWithoutSpaces(previous.last!) && writtenWithoutSpaces(next.first!)
        if gap.contains(where: { $0.isLetter || $0.isNumber }) { return .ellipsis(spaced: !unspaced) }
        if gap.allSatisfy(\.isWhitespace) { return .join(gap.isEmpty || unspaced ? "" : " ") }
        return .join(gap)
    }

    /// Whether the end of `previous` and the start of `next` fall in one sentence of
    /// `previous + gap + next`.
    static func sameSentence(_ previous: String, gap: String, _ next: String, language: String) -> Bool {
        let head = String(previous.suffix(context)), tail = String(next.prefix(context))
        let text = head + gap + tail
        let last = text.index(text.startIndex, offsetBy: head.count - 1)
        let first = text.index(text.startIndex, offsetBy: head.count + gap.count)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        if let language = naturalLanguage(language) { tokenizer.setLanguage(language) }
        return tokenizer.tokenRange(at: last) == tokenizer.tokenRange(at: first)
    }

    static func naturalLanguage(_ code: String) -> NLLanguage? {
        switch learningLanguageName(code) {
        case "English": .english
        case "French": .french
        case "Japanese": .japanese
        case "Chinese": .traditionalChinese
        default: nil
        }
    }

    private static func collapsingWhitespace(_ text: String) -> String {
        text.replacing(#/\s+/#, with: " ")
    }

    private static func writtenWithoutSpaces(_ character: Character) -> Bool {
        String(character).wholeMatch(of: #/[\p{scx=Han}\p{scx=Hiragana}\p{scx=Katakana}\u{3000}-\u{303F}\u{FF01}-\u{FF60}]/#) != nil
    }
}
