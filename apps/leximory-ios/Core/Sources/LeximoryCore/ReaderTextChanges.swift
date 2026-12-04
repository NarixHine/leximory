import Foundation

public struct ReaderTextChanges: Sendable {
    public struct Edit: Sendable {
        public let previous: NSRange
        public let current: NSRange
    }

    public let edits: [Edit]
    private let runs: [Match]

    public init(previous: String, current: String) {
        let old = Array(previous.utf16), new = Array(current.utf16)
        let oldBoundaries = Self.boundaries(in: previous), newBoundaries = Self.boundaries(in: current)
        runs = Self.matches(old, new).compactMap { match in
            var start = 0, end = match.length
            while start < end && (!oldBoundaries.contains(match.previous + start) || !newBoundaries.contains(match.current + start)) { start += 1 }
            while end > start && (!oldBoundaries.contains(match.previous + end) || !newBoundaries.contains(match.current + end)) { end -= 1 }
            guard end > start else { return nil }
            return Match(previous: match.previous + start, current: match.current + start, length: end - start)
        }
        var edits: [Edit] = []
        var previousEnd = 0, currentEnd = 0
        for match in runs + [Match(previous: old.count, current: new.count, length: 0)] {
            if match.previous > previousEnd || match.current > currentEnd {
                edits.append(Edit(previous: NSRange(location: previousEnd, length: match.previous - previousEnd),
                                  current: NSRange(location: currentEnd, length: match.current - currentEnd)))
            }
            previousEnd = match.previous + match.length
            currentEnd = match.current + match.length
        }
        self.edits = edits
    }

    public func retaining(_ range: NSRange) -> NSRange? {
        guard range.location >= 0, range.length > 0,
              let run = runs.first(where: { $0.previous <= range.location && range.location < $0.previous + $0.length }) else { return nil }
        let offset = range.location - run.previous
        guard range.length <= run.length - offset else { return nil }
        return NSRange(location: run.current + offset, length: range.length)
    }

    public func position(afterUpdating offset: Int) -> Int {
        var change = 0
        for edit in edits {
            if offset < edit.previous.location { break }
            if offset < NSMaxRange(edit.previous) { return edit.current.location }
            change = NSMaxRange(edit.current) - NSMaxRange(edit.previous)
        }
        return offset + change
    }

    private struct Match: Sendable {
        let previous: Int
        let current: Int
        let length: Int
    }

    private static func boundaries(in text: String) -> Set<Int> {
        var offsets: Set<Int> = [0]
        var offset = 0
        for character in text {
            offset += String(character).utf16.count
            offsets.insert(offset)
        }
        return offsets
    }

    private static func matches(_ previous: [UInt16], _ current: [UInt16]) -> [Match] {
        let shared = min(previous.count, current.count)
        var prefix = 0, suffix = 0
        while prefix < shared, previous[prefix] == current[prefix] { prefix += 1 }
        while suffix < shared - prefix,
              previous[previous.count - suffix - 1] == current[current.count - suffix - 1] { suffix += 1 }
        let end = previous.count - suffix, currentEnd = current.count - suffix
        var result: [Match] = []
        if prefix > 0 { result.append(Match(previous: 0, current: 0, length: prefix)) }
        if prefix < end, prefix < currentEnd {
            result += changedRegionMatches(previous[prefix..<end], current[prefix..<currentEnd])
        }
        if suffix > 0 { result.append(Match(previous: end, current: currentEnd, length: suffix)) }
        return result
    }

    // Myers diff keeps exact runs through whitespace and punctuation edits. Bound the
    // edit distance so substantially rewritten text cannot stall an open reader.
    private static func changedRegionMatches(_ previous: ArraySlice<UInt16>, _ current: ArraySlice<UInt16>) -> [Match] {
        let limit = 512
        guard abs(previous.count - current.count) <= limit else { return [] }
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
                while x < previous.count, y < current.count,
                      previous[previous.startIndex + x] == current[current.startIndex + y] {
                    x += 1
                    y += 1
                }
                frontier[index] = x
                if x >= previous.count, y >= current.count {
                    return backtrack(trace, center: center, previous: previous, current: current)
                }
            }
        }
        return []
    }

    private static func backtrack(_ trace: [[Int]], center: Int, previous: ArraySlice<UInt16>, current: ArraySlice<UInt16>) -> [Match] {
        var x = previous.count, y = current.count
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
                result.append(Match(previous: previous.startIndex + x - length,
                                    current: current.startIndex + y - length, length: length))
            }
            x = previousX
            y = previousY
        }
        return result.reversed()
    }
}
