import PDFKit
import NaturalLanguage

struct PDFTextLayout {
    struct Segment {
        var bounds: CGRect
        var range: NSRange
        let vertical: Bool
    }

    let page: PDFPage
    let text: NSString

    func segments(for selection: PDFSelection) -> [Segment] {
        var segments: [Segment] = []
        for line in selection.selectionsByLine() {
            let count = line.numberOfTextRanges(on: page)
            guard count > 0 else { continue }
            let first = line.range(at: 0, on: page)
            let last = line.range(at: count - 1, on: page)
            let bounds = line.bounds(for: page)
            guard first.location != NSNotFound, last.location != NSNotFound,
                  max(NSMaxRange(first), NSMaxRange(last)) <= text.length,
                  !bounds.isEmpty else { continue }
            let range = NSUnionRange(first, last)
            let vertical = isVertical(bounds, range: range)
            if vertical, let previous = segments.last, previous.vertical,
               Self.stacked(previous.bounds, above: bounds), NSMaxRange(previous.range) <= range.location,
               glyph(in: NSRange(NSMaxRange(previous.range)..<range.location)) == nil {
                segments[segments.count - 1] = Segment(bounds: previous.bounds.union(bounds),
                    range: NSUnionRange(previous.range, range), vertical: true)
            } else {
                segments.append(Segment(bounds: bounds, range: range, vertical: vertical))
            }
        }
        return segments
    }

    private func isVertical(_ bounds: CGRect, range: NSRange) -> Bool {
        guard let first = glyph(in: range), let last = glyph(in: range, backwards: true) else { return false }
        if first != last, let head = glyphBounds(first), let tail = glyphBounds(last) {
            return tail.midY < head.midY - head.height * 0.25 && abs(head.midX - tail.midX) < head.width * 0.5
        }
        // Some PDFs report each vertical glyph as its own line. Adjacent text ranges
        // retain their real positions even when PDFKit inserts line breaks between them.
        let next = glyph(in: NSRange(NSMaxRange(range)..<text.length)).flatMap(glyphBounds)
        let previous = glyph(in: NSRange(0..<range.location), backwards: true).flatMap(glyphBounds)
        if [previous, next].compactMap({ $0 }).contains(where: {
            let advance = abs(bounds.midX - $0.midX)
            return advance > min(bounds.width, $0.width) * 0.25 && advance <= max(bounds.height, $0.height)
                && abs(bounds.midY - $0.midY) <= min(bounds.height, $0.height) * 0.25
        }) { return false }
        return next.map { Self.stacked(bounds, above: $0) } == true
            || previous.map { Self.stacked($0, above: bounds) } == true
    }

    private static func stacked(_ upper: CGRect, above lower: CGRect) -> Bool {
        let step = upper.midY - lower.midY
        let width = min(upper.width, lower.width)
        return abs(upper.midX - lower.midX) <= width * 0.45
            && step > min(upper.height, lower.height) * 0.25
            && upper.minY - lower.maxY <= width * 0.65
    }

    private func glyph(in range: NSRange, backwards: Bool = false) -> NSRange? {
        guard range.length > 0 else { return nil }
        let match = text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted,
            options: backwards ? .backwards : [], range: range)
        guard match.location != NSNotFound else { return nil }
        return text.rangeOfComposedCharacterSequence(at: match.location)
    }

    private func glyphBounds(_ range: NSRange) -> CGRect? {
        page.selection(for: range)?.bounds(for: page)
    }

    func expandedSelection(_ selection: PDFSelection) -> PDFSelection? {
        guard selection.pages.count == 1, selection.pages.first === page, selection.numberOfTextRanges(on: page) == 1 else { return nil }
        let range = selection.range(at: 0, on: page)
        guard range.location != NSNotFound, range.length > 0, range.length < 1024,
              NSMaxRange(range) <= text.length, let head = glyph(in: range),
              let tail = glyph(in: range, backwards: true) else { return nil }

        let window = text.rangeOfComposedCharacterSequences(for: NSRange(
            max(0, head.location - 48)..<min(text.length, NSMaxRange(tail) + 48)))
        guard let nearby = page.selection(for: window),
              let column = segments(for: nearby).first(where: {
                  $0.vertical && NSLocationInRange(tail.location, $0.range)
              }) else { return nil }
        // Tokenize the column without PDFKit's line breaks, retaining a mapping back
        // to its original UTF-16 offsets for the actual PDFSelection.
        var columnText = ""
        var offsets: [Int] = []
        let source = text.substring(with: column.range)
        var index = column.range.location
        for character in source {
            let length = character.utf16.count
            if !character.isNewline {
                columnText.append(character)
                offsets.append(contentsOf: index..<(index + length))
            }
            index += length
        }
        guard let end = offsets.firstIndex(of: tail.location),
              let endIndex = Range(NSRange(location: end, length: tail.length), in: columnText)?.lowerBound else { return nil }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = columnText
        tokenizer.setLanguage(.japanese)
        let token = NSRange(tokenizer.tokenRange(at: endIndex), in: columnText)
        if head == tail, token.length > 0, NSLocationInRange(end, token), NSMaxRange(token) <= offsets.count {
            let word = offsets[token.location]..<(offsets[NSMaxRange(token) - 1] + 1)
            if word.lowerBound < head.location || word.upperBound > NSMaxRange(tail) {
                return page.selection(for: NSRange(word))
            }
        }
        let after = NSMaxRange(tail)
        guard after < NSMaxRange(column.range), let next = glyph(in: NSRange(after..<NSMaxRange(column.range))),
              let nextOffset = offsets.firstIndex(of: next.location),
              let nextIndex = Range(NSRange(location: nextOffset, length: next.length), in: columnText)?.lowerBound else { return nil }
        let nextToken = NSRange(tokenizer.tokenRange(at: nextIndex), in: columnText)
        let endOfWord = NSLocationInRange(nextOffset, nextToken) && NSMaxRange(nextToken) <= offsets.count
            ? offsets[NSMaxRange(nextToken) - 1] + 1 : NSMaxRange(next)
        let expanded = NSRange(head.location..<max(NSMaxRange(next), endOfWord))
        return expanded.length <= 1024 ? page.selection(for: expanded) : nil
    }
}
