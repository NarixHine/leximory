import Foundation

/// Keeps displayed ranges separate from the revision and block IDs used by the API.
public struct ReaderAnnotationProjection: Sendable {
    private let canonical: ReaderLayout
    private let runs: [Match]
    private let displayBoundaries: Set<Int>?

    public init(display: ReaderLayout, canonical: ReaderLayout) {
        self.canonical = canonical
        if display.text.utf16.elementsEqual(canonical.text.utf16) {
            runs = [Match(display: 0, canonical: 0, length: display.text.utf16.count)]
            displayBoundaries = nil
            return
        }
        runs = Self.matches(Array(display.text.utf16), Array(canonical.text.utf16))
        var boundaries: Set<Int> = [0]
        var offset = 0
        for character in display.text {
            offset += String(character).utf16.count
            boundaries.insert(offset)
        }
        displayBoundaries = boundaries
    }

    public func annotations(textID: TextID, revision: String) -> [ReaderLayout.Annotation] {
        canonical.annotations(textID: textID, revision: revision).compactMap { annotation in
            guard let range = Self.translate(annotation.range, in: runs, from: \.canonical, to: \.display),
                  displayBoundaries?.contains(range.location) != false,
                  displayBoundaries?.contains(NSMaxRange(range)) != false else { return nil }
            return ReaderLayout.Annotation(range: range, selection: annotation.selection, definition: annotation.definition)
        }
    }

    public func selection(_ range: NSRange, document: ReadingDocument, textID: TextID) throws -> ReadingSelection {
        guard let current = Self.translate(range, in: runs, from: \.display, to: \.canonical) else {
            throw SelectionError.staleRevision
        }
        return try canonical.selection(current, document: document, textID: textID)
    }

    private struct Match: Sendable {
        let display: Int
        let canonical: Int
        let length: Int
    }

    private static func translate(_ range: NSRange, in runs: [Match], from: KeyPath<Match, Int>, to: KeyPath<Match, Int>) -> NSRange? {
        guard range.location >= 0, range.length > 0 else { return nil }
        var low = 0, high = runs.count
        while low < high {
            let middle = (low + high) / 2
            let run = runs[middle]
            if run[keyPath: from] + run.length <= range.location { low = middle + 1 }
            else { high = middle }
        }
        guard low < runs.count else { return nil }
        let run = runs[low]
        let offset = range.location - run[keyPath: from]
        guard offset >= 0, range.length <= run.length - offset else { return nil }
        return NSRange(location: run[keyPath: to] + offset, length: range.length)
    }

    private static func matches(_ display: [UInt16], _ canonical: [UInt16]) -> [Match] {
        let shared = min(display.count, canonical.count)
        var prefix = 0, suffix = 0
        while prefix < shared, display[prefix] == canonical[prefix] { prefix += 1 }
        while suffix < shared - prefix,
              display[display.count - suffix - 1] == canonical[canonical.count - suffix - 1] { suffix += 1 }
        let end = display.count - suffix, canonicalEnd = canonical.count - suffix
        var result: [Match] = []
        if prefix > 0 { result.append(Match(display: 0, canonical: 0, length: prefix)) }
        if prefix < end, prefix < canonicalEnd {
            result += changedRegionMatches(display[prefix..<end], canonical[prefix..<canonicalEnd])
        }
        if suffix > 0 { result.append(Match(display: end, canonical: canonicalEnd, length: suffix)) }
        return result
    }

    // Myers diff keeps exact runs through whitespace and punctuation edits. Bound the
    // edit distance so substantially rewritten text cannot stall an open reader.
    private static func changedRegionMatches(_ display: ArraySlice<UInt16>, _ canonical: ArraySlice<UInt16>) -> [Match] {
        let limit = 512
        guard abs(display.count - canonical.count) <= limit else { return [] }
        let center = limit + 1
        var frontier = [Int](repeating: -1, count: 2 * center + 1)
        frontier[center + 1] = 0
        var trace: [[Int]] = []
        for distance in 0...limit {
            trace.append(frontier)
            for diagonal in stride(from: -distance, through: distance, by: 2) {
                let index = center + diagonal
                let insert = diagonal == -distance || (diagonal != distance && frontier[index - 1] < frontier[index + 1])
                var x = insert ? frontier[index + 1] : frontier[index - 1] + 1
                var y = x - diagonal
                while x < display.count, y < canonical.count,
                      display[display.startIndex + x] == canonical[canonical.startIndex + y] {
                    x += 1
                    y += 1
                }
                frontier[index] = x
                if x >= display.count, y >= canonical.count {
                    return backtrack(trace, center: center, display: display, canonical: canonical)
                }
            }
        }
        return []
    }

    private static func backtrack(_ trace: [[Int]], center: Int, display: ArraySlice<UInt16>, canonical: ArraySlice<UInt16>) -> [Match] {
        var x = display.count, y = canonical.count
        var result: [Match] = []
        for distance in trace.indices.reversed() {
            let diagonal = x - y, index = center + diagonal
            let frontier = trace[distance]
            let insert = diagonal == -distance || (diagonal != distance && frontier[index - 1] < frontier[index + 1])
            let previousDiagonal = diagonal + (insert ? 1 : -1)
            let previousX = frontier[center + previousDiagonal]
            let previousY = previousX - previousDiagonal
            let length = min(x - previousX, y - previousY)
            if length > 0 {
                result.append(Match(display: display.startIndex + x - length,
                                    canonical: canonical.startIndex + y - length, length: length))
            }
            x = previousX
            y = previousY
        }
        return result.reversed()
    }
}
