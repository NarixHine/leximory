import PDFKit
import UIKit
import LeximoryCore

/// A highlight's place in reading order, with the source text between it and the
/// highlight before it. The renderer that has the book's text reports these: PDFKit
/// for PDFs, the EPUB web reader for EPUBs. The gap is nil when the two highlights
/// cannot be placed next to each other.
struct EbookHighlightOrderEntry: Equatable {
    let id: Int
    let gapBefore: String?
}

/// Highlights shown together in the overview because they come from one sentence.
struct EbookHighlightGroup: Identifiable {
    let bookmarks: [EbookBookmark]
    let passage: HighlightPassages.Passage<Int>
    var id: Int { bookmarks[0].id }
    var lead: EbookBookmark { bookmarks[0] }
}

extension EbookReaderState {
    /// The overview's rows: highlights in reading order, with neighbours of one
    /// sentence and one color joined. Highlights the renderer has not placed yet,
    /// such as one saved a moment ago, follow on their own.
    func highlightGroups(language: String) -> [EbookHighlightGroup] {
        let byID = Dictionary(bookmarks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var entries: [HighlightPassages.Entry<Int>] = []
        var previousPlaced: Int?
        for placed in highlightOrder {
            defer { previousPlaced = placed.id }
            guard let bookmark = byID[placed.id] else { continue }
            // A gap measured to a highlight since removed no longer ends at the previous row.
            let gap = entries.last?.id == previousPlaced ? placed.gapBefore : nil
            entries.append(.init(id: bookmark.id, quote: displayQuote(bookmark, language: language), gapBefore: gap))
        }
        let ordered = Set(entries.map(\.id))
        entries += bookmarks.filter { !ordered.contains($0.id) }
            .map { .init(id: $0.id, quote: displayQuote($0, language: language), gapBefore: nil) }
        return HighlightPassages.group(entries, language: language, canJoin: { byID[$0]?.color == byID[$1]?.color })
            .map { passage in EbookHighlightGroup(bookmarks: passage.ids.compactMap { byID[$0] }, passage: passage) }
    }

    /// Highlights saved before footnote references were removed on saving lose them here.
    private func displayQuote(_ bookmark: EbookBookmark, language: String) -> String {
        let quote = format == "pdf"
            ? PDFHighlightExcerpt.reflow(bookmark.quote, language: language, isWord: PDFWrapSpelling.isWord(language: language))
            : bookmark.quote
        return HighlightFootnotes.trimmingTrailingMarker(quote)
    }
}

/// The system dictionary, which tells a hyphen that wraps a word across PDF lines from one
/// that belongs to the word.
@MainActor enum PDFWrapSpelling {
    private static let checker = UITextChecker()

    static func isWord(language: String) -> (String) -> Bool {
        let code = learningLanguageCode(language)
        guard let dictionary = UITextChecker.availableLanguages.first(where: { $0 == code })
                ?? UITextChecker.availableLanguages.first(where: { $0.hasPrefix(code + "_") || $0.hasPrefix(code + "-") })
        else { return { _ in false } }
        return { word in
            let range = NSRange(word.startIndex..., in: word)
            return checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: dictionary).location == NSNotFound
        }
    }

    private static func learningLanguageCode(_ language: String) -> String {
        ["English": "en", "French": "fr"][language] ?? language
    }
}

enum PDFHighlightOrder {
    /// Highlights by page, then by where their quote starts on the page. Gaps are
    /// measured within a page or across a page turn, where a sentence often continues.
    static func entries(_ bookmarks: [EbookBookmark], in document: PDFDocument) -> [EbookHighlightOrderEntry] {
        var pageText: [Int: String] = [:]
        func text(_ page: Int) -> String? {
            if let text = pageText[page] { return text }
            let text = document.page(at: page - 1)?.string
            pageText[page] = text
            return text
        }
        let placed = bookmarks.compactMap { bookmark -> (id: Int, page: Int, range: Range<String.Index>?)? in
            guard let page = Int(bookmark.location ?? ""), let source = text(page) else { return nil }
            return (bookmark.id, page, source.range(of: bookmark.quote))
        }.sorted { a, b in
            guard a.page == b.page else { return a.page < b.page }
            guard let first = a.range, let second = b.range else { return a.range != nil && b.range == nil }
            return first.lowerBound < second.lowerBound
        }
        return placed.enumerated().map { index, entry in
            guard index > 0, let range = entry.range, let source = text(entry.page) else { return .init(id: entry.id, gapBefore: nil) }
            let previous = placed[index - 1]
            guard let previousRange = previous.range, let previousSource = text(previous.page) else { return .init(id: entry.id, gapBefore: nil) }
            if previous.page == entry.page {
                guard previousRange.upperBound <= range.lowerBound else { return .init(id: entry.id, gapBefore: nil) }
                return .init(id: entry.id, gapBefore: String(source[previousRange.upperBound..<range.lowerBound]))
            }
            guard previous.page + 1 == entry.page else { return .init(id: entry.id, gapBefore: nil) }
            return .init(id: entry.id, gapBefore: previousSource[previousRange.upperBound...] + "\n" + source[..<range.lowerBound])
        }
    }
}
