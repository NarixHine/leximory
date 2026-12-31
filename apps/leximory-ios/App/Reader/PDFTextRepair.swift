import Foundation
import CoreGraphics
import CoreText
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision
import LeximoryCore

/// Repairs a PDF whose text layer cannot be used for selection: OCR layers that
/// sit away from the words on the page, and fonts that extract as gibberish.
///
/// Each page is read with Vision and compared with its own text layer. Pages
/// whose text matches what is printed, and image-only scans (which
/// PDFView recognizes by itself), stay exactly as they are. On a broken page the
/// invisible text is removed and replaced with what Vision read, positioned over
/// the printed words; the drawing itself, including a scan's original image, is
/// untouched. Visible glyphs that PDFKit cannot decode get an invisible
/// overlay. Only when glyphs extract as the wrong text is the page redrawn
/// as an image under the recognized text.
///
/// Changes are appended to the file as an incremental update, so untouched
/// pages, annotations, links and the outline keep their exact bytes, and page
/// boxes and rotation stay put for positions, highlights and handwritten notes.
/// The structure tree is dropped: it marks the text being replaced, and iOS
/// selects through it.
enum PDFTextRepair {
    enum Action: Sendable, Equatable { case keep, repair }

    enum Failure: Error, Equatable { case unreadable, tooLarge }

    struct PagePlan: Sendable {
        var action: Action
        var words: [RecognizedWord]
    }

    /// Image settings for redrawn pages, from sharpest to smallest.
    struct Quality: Sendable {
        let bilevelDPI: CGFloat
        let toneDPI: CGFloat
        let jpegQuality: CGFloat
        static let ladder = [
            Quality(bilevelDPI: 300, toneDPI: 200, jpegQuality: 0.6),
            Quality(bilevelDPI: 240, toneDPI: 160, jpegQuality: 0.5),
            Quality(bilevelDPI: 200, toneDPI: 130, jpegQuality: 0.4),
        ]
    }

    // MARK: - Assessment

    struct Assessment: Sendable {
        var checked = IndexSet()
        var needsRepair = false
    }

    /// The first check samples the book. Later checks only visit pages that
    /// haven't been checked yet. Failed or cancelled reads remain retryable.
    static func assess(data: Data, language: String, around page: Int, excluding checked: IndexSet = []) async -> Assessment {
        var result = Assessment()
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else { return result }
        if checked.isEmpty, (try? PDFIncrementalEditor.earlierRepairToFinish(data)) != nil {
            result.needsRepair = true
            return result
        }
        for index in samplePages(count: document.pageCount, current: page) where !checked.contains(index) {
            if Task.isCancelled { break }
            guard let page = document.page(at: index), let plan = try? await plan(page, language: language) else { continue }
            result.checked.insert(index)
            if plan.action == .repair {
                result.needsRepair = true
                break
            }
        }
        return result
    }

    /// Up to four pages spread through the book, starting where the reader is.
    static func samplePages(count: Int, current: Int) -> [Int] {
        guard count > 0 else { return [] }
        let start = min(max(current, 0), count - 1)
        var pages = [start]
        for page in [count / 4, count / 2, (count * 3) / 4] where !pages.contains(page) { pages.append(page) }
        return pages
    }

    // MARK: - Repair

    /// What reading the whole book found: how each broken page will be fixed.
    /// Writing it out is quick, so it can be retried with a smaller size limit.
    struct Analysis: Sendable {
        fileprivate let data: Data
        fileprivate let work: Rewrite

        /// The repaired file, as large as `sizeLimit` allows.
        func output(sizeLimit: Int) throws -> Data {
            guard let document = PDFDocument(data: data) else { throw Failure.unreadable }
            if work.edits.isEmpty {
                guard data.count <= sizeLimit else { throw Failure.tooLarge }
                return data
            }
            var failure = Failure.tooLarge
            func acceptable(_ output: Data) throws -> Bool {
                guard output.count <= sizeLimit else { return false }
                guard try verify(output, pageCount: document.pageCount, edits: work.edits) else {
                    failure = .unreadable
                    return false
                }
                return true
            }
            for quality in Quality.ladder {
                try Task.checkCancellation()
                let output = try work.incremental
                    ? write(work, data: data, document: document, quality: quality)
                    : rebuild(data, edits: work.edits, quality: quality)
                if try acceptable(output) { return output }
                // Only redrawn pages shrink with lower settings.
                if !work.edits.values.contains(where: { if case .redraw = $0 { true } else { false } }) { break }
            }
            if work.incremental, let compact = CompactOverlay(work.edits) {
                let output = try write(work, data: data, document: document, quality: Quality.ladder.last!, compact: compact)
                if try acceptable(output) { return output }
            }
            throw failure
        }
    }

    /// Reads every page. Nil when no page needs repair. `progress` receives the
    /// number of pages read so far and the page count.
    static func analyze(data: Data, language: String, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> Analysis? {
        // Clean up older repairs, but still check the pages they skipped.
        let prior = try? PDFIncrementalEditor.earlierRepairToFinish(data)
        let source = try prior.map { pages in
            try PDFIncrementalEditor.apply(pages.mapValues { .replaceText(content: $0, overlay: nil) },
                                           to: data, graft: nil, origins: [:])
        } ?? data
        guard let document = PDFDocument(data: source), !document.isLocked, document.pageCount > 0 else { throw Failure.unreadable }
        let count = document.pageCount
        var plans: [PagePlan] = []
        plans.reserveCapacity(count)
        progress(0, count)
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw Failure.unreadable }
            plans.append(try await plan(page, language: language))
            progress(index + 1, count)
        }
        let broken = plans.indices.filter { plans[$0].action == .repair }
        guard !broken.isEmpty else {
            return prior == nil ? nil : Analysis(data: source, work: Rewrite(edits: [:], incremental: true))
        }
        do { return Analysis(data: source, work: try rewrite(source, document: document, plans: plans, broken: broken)) }
        catch is CancellationError { throw CancellationError() }
        catch {
            // A file this editor cannot read in place is rebuilt by PDFKit instead.
            return Analysis(data: source, work: Rewrite(edits: Dictionary(uniqueKeysWithValues: broken.map { ($0, .redraw(plans[$0].words)) }),
                                                      incremental: false))
        }
    }

    // MARK: - Page analysis

    static func plan(_ page: PDFPage, language: String) async throws -> PagePlan {
        let geometry = PageGeometry(page)
        guard geometry.isValid else { return PagePlan(action: .keep, words: []) }
        let existing = page.string ?? ""
        // A true scan has neither readable text nor text-showing operators.
        // Avoid running Vision on every image-only page the reader visits.
        let bytes = existing.isEmpty ? textBytes(on: page) : nil
        if bytes == 0 { return PagePlan(action: .keep, words: []) }
        // PDFs can use pixel-sized coordinates for high-resolution scans.
        // Bound the raster size independently of the page's units.
        let scale = 2200 / max(geometry.upright.width, geometry.upright.height)
        guard let image = render(page, geometry: geometry, scale: scale, color: false) else { return PagePlan(action: .keep, words: []) }
        let lines = try await recognize(image, language: language)
        let words = lines.flatMap(\.words)
        let confidence = lines.isEmpty ? 0 : lines.map(\.confidence).reduce(0, +) / Float(lines.count)
        let recognized = lines.map(\.text).joined(separator: "\n")
        let placement = existing.isEmpty ? Placement() : placement(of: words, existing: existing, on: page, geometry: geometry)
        let action: Action = placement.displaced ? .repair :
            decide(existing: existing, recognized: recognized, confidence: confidence,
                   placement: placement.share, textBytes: bytes ?? textBytes(on: page))
        return PagePlan(action: action, words: action == .keep ? [] : words)
    }

    /// Kept separate from Vision so it can be tested with plain strings.
    /// `placement` is the share of recognized words found under their own
    /// position in the existing text layer, or nil when too few could be checked.
    static func decide(existing: String, recognized: String, confidence: Float, placement: Double?, textBytes: @autoclosure () -> Int = 0) -> Action {
        let printed = significantCount(recognized)
        guard printed >= 12 else { return .keep }
        if looksGarbled(existing) { return .repair }
        let present = significantCount(existing)
        // A missing Unicode map can make a whole typeset page extract as an
        // empty string. A scan with only a short publisher stamp is different.
        if present < max(12, printed / 5) {
            return confidence >= 0.6 && textBytes() >= max(12, printed / 5, 3 * present) ? .repair : .keep
        }
        let agreement = similarity(existing, recognized)
        // A confident reading that shares almost nothing with the text layer.
        if agreement < 0.25 { return confidence >= 0.6 ? .repair : .keep }
        // The right words in the wrong places.
        if let placement, placement < 0.5 { return .repair }
        return .keep
    }

    /// Count actual text operands, including those inside invoked form XObjects.
    /// A font resource alone is not evidence that the page uses it.
    static func textBytes(on page: PDFPage) -> Int {
        guard let ref = page.pageRef else { return 0 }
        let stream = CGPDFContentStreamCreateWithPage(ref)
        defer { CGPDFContentStreamRelease(stream) }
        let counter = TextCounter()
        counter.scan(stream)
        return counter.bytes
    }

    private final class TextCounter {
        var bytes = 0
        private var visited = Set<CGPDFStreamRef>()
        private var depth = 0

        func scan(_ stream: CGPDFContentStreamRef) {
            guard depth < 32, let table = CGPDFOperatorTableCreate() else { return }
            depth += 1
            defer { depth -= 1; CGPDFOperatorTableRelease(table) }
            for op in ["Tj", "'", "\""] {
                CGPDFOperatorTableSetCallback(table, op) { scanner, info in
                    var text: CGPDFStringRef?
                    if let info, CGPDFScannerPopString(scanner, &text), let text {
                        Unmanaged<TextCounter>.fromOpaque(info).takeUnretainedValue().bytes += CGPDFStringGetLength(text)
                    }
                }
            }
            CGPDFOperatorTableSetCallback(table, "TJ") { scanner, info in
                var array: CGPDFArrayRef?
                guard let info, CGPDFScannerPopArray(scanner, &array), let array else { return }
                let counter = Unmanaged<TextCounter>.fromOpaque(info).takeUnretainedValue()
                for i in 0..<CGPDFArrayGetCount(array) {
                    var text: CGPDFStringRef?
                    if CGPDFArrayGetString(array, i, &text), let text { counter.bytes += CGPDFStringGetLength(text) }
                }
            }
            CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
                var name: UnsafePointer<CChar>?
                var form: CGPDFStreamRef?
                var subtype: UnsafePointer<CChar>?
                guard let info, CGPDFScannerPopName(scanner, &name), let name,
                      let object = CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), "XObject", name),
                      CGPDFObjectGetValue(object, .stream, &form), let form, let dict = CGPDFStreamGetDictionary(form),
                      CGPDFDictionaryGetName(dict, "Subtype", &subtype), let subtype, String(cString: subtype) == "Form" else { return }
                let counter = Unmanaged<TextCounter>.fromOpaque(info).takeUnretainedValue()
                guard counter.visited.insert(form).inserted else { return }
                var resources: CGPDFDictionaryRef?
                CGPDFDictionaryGetDictionary(dict, "Resources", &resources)
                let nested = CGPDFContentStreamCreateWithStream(form, resources ?? dict, CGPDFScannerGetContentStream(scanner))
                defer { CGPDFContentStreamRelease(nested) }
                counter.scan(nested)
            }
            let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
            defer { CGPDFScannerRelease(scanner) }
            CGPDFScannerScan(scanner)
        }
    }

    /// Letters and digits, the characters both readings can be compared on.
    static func significantCount(_ text: String) -> Int {
        text.unicodeScalars.reduce(0) { $0 + (CharacterSet.alphanumerics.contains($1) ? 1 : 0) }
    }

    /// Text from fonts without a Unicode map often extracts as private-use,
    /// replacement or control characters. NUL padding, common in publishers'
    /// stamps, is ignored.
    static func looksGarbled(_ text: String) -> Bool {
        var total = 0, unusable = 0
        for scalar in text.unicodeScalars where scalar.value != 0 && !CharacterSet.whitespacesAndNewlines.contains(scalar) {
            total += 1
            switch scalar.properties.generalCategory {
            case .privateUse, .control, .unassigned, .surrogate: unusable += 1
            default: if scalar.value == 0xFFFD { unusable += 1 }
            }
        }
        return total >= 12 && Double(unusable) / Double(total) > 0.1
    }

    /// Dice similarity of character pairs, ignoring case, spacing and punctuation.
    static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let left = bigrams(lhs), right = bigrams(rhs)
        let total = left.values.reduce(0, +) + right.values.reduce(0, +)
        guard total > 0 else { return 0 }
        let shared = left.reduce(0) { $0 + min($1.value, right[$1.key] ?? 0) }
        return Double(2 * shared) / Double(total)
    }

    private static func bigrams(_ text: String) -> [String: Int] {
        let characters = normalized(text).map(String.init)
        guard characters.count > 1 else { return characters.isEmpty ? [:] : [characters[0]: 1] }
        var counts: [String: Int] = [:]
        for index in 1..<characters.count { counts[characters[index - 1] + characters[index], default: 0] += 1 }
        return counts
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { character in character.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) } }
    }

    private struct Placement {
        var checked = 0
        var matched = 0
        var displaced = false
        var share: Double? { checked >= 8 ? Double(matched) / Double(checked) : nil }
    }

    /// Check the beginning, middle and end of each line. A fixed stride through
    /// the page can miss an entire column or a short block of shifted lines.
    private static func probes(_ words: ArraySlice<RecognizedWord>) -> [RecognizedWord] {
        let candidates = words.filter { significantCount($0.text) > 0 }
        guard candidates.count > 3 else { return candidates }
        return [candidates[0], candidates[candidates.count / 2], candidates[candidates.count - 1]]
    }

    private static func placement(of words: [RecognizedWord], existing: String, on page: PDFPage, geometry: PageGeometry) -> Placement {
        var result = Placement()
        var previous: CGVector?
        let source = existing as NSString
        for line in lineGroups(words) {
            var missed = false
            for word in probes(line) {
                let reading = reading(under: word, on: page, geometry: geometry)
                guard reading != .unknown else { continue }
                result.checked += 1
                if reading == .same { result.matched += 1 } else { missed = true }
            }
            // A local miss could just be bad OCR. Check the entire suspect line
            // for text that occurs unambiguously outside its printed box.
            var current: CGVector?
            if missed && line.allSatisfy({ $0.confidence >= 0.8 }) {
                for word in line {
                    guard let shift = displacement(of: word, source: source, page: page, geometry: geometry) else { continue }
                    // A displaced layer moves neighboring selections together.
                    // Swapped reading order can move them in opposite directions.
                    if let other = current ?? previous, shift.dx * other.dx + shift.dy * other.dy > 0 {
                        result.displaced = true
                        return result
                    }
                    current = shift
                }
            }
            previous = current
        }
        // A title or an unspaced script may have only one selection box.
        // A unanimous miss is meaningful when the readings agree closely.
        if (1..<8).contains(result.checked), result.matched == 0 {
            let text = words.map(\.text).joined()
            // Vision confidence varies across scripts. Exact agreement with
            // the embedded text independently corroborates a short reading.
            let agrees = normalized(existing) == normalized(text)
                || (words.allSatisfy { $0.confidence >= 0.8 } && similarity(existing, text) >= 0.8)
            result.displaced = significantCount(text) >= 4 && agrees
        }
        return result
    }

    private static func displacement(of word: RecognizedWord, source: NSString, page: PDFPage, geometry: PageGeometry) -> CGVector? {
        let token = word.text.trimmingCharacters(in: .punctuationCharacters)
        guard significantCount(token) > 0 else { return nil }
        let range = source.range(of: token, options: .caseInsensitive)
        guard range.location != NSNotFound, range == source.range(of: token, options: [.caseInsensitive, .backwards]),
              NSMaxRange(range) <= page.numberOfCharacters,
              let selection = page.selection(for: range) else { return nil }
        let actual = selection.bounds(for: page)
        let printed = geometry.pageRect(for: word.corners)
        guard !actual.isEmpty, !actual.intersects(printed) else { return nil }
        return CGVector(dx: actual.midX - printed.midX, dy: actual.midY - printed.midY)
    }

    enum Reading { case same, different, none, unknown }

    /// What the page's text layer says under a recognized word.
    private static func reading(under word: RecognizedWord, on page: PDFPage, geometry: PageGeometry) -> Reading {
        let bounds = geometry.pageRect(for: word.corners)
        let expected = normalized(word.text)
        guard bounds.width > 0, bounds.height > 0, !expected.isEmpty else { return .unknown }
        // PDFKit selects in reading order between the rectangle's corners, which can
        // reach text elsewhere on a sparse page; only lines overlapping the word count.
        let probe = bounds.insetBy(dx: 0, dy: bounds.height * 0.2)
        let lines = page.selection(for: probe)?.selectionsByLine() ?? []
        let actual = normalized(lines.filter { line in
            let overlap = line.bounds(for: page).intersection(probe)
            return !overlap.isNull && overlap.height >= probe.height * 0.5
        }.compactMap(\.string).joined())
        if actual.isEmpty { return .none }
        return actual.contains(expected) || similarity(expected, actual) >= 0.6 ? .same : .different
    }

    // MARK: - Rewriting

    enum PageEdit: Sendable {
        /// Remove the invisible text and draw these words over the page instead.
        case retext(content: Data, words: [RecognizedWord])
        /// Draw the page as an image under these words.
        case redraw([RecognizedWord])
        case overlay([RecognizedWord])
    }

    struct Rewrite: Sendable {
        var edits: [Int: PageEdit]
        /// Appended to the original file, rather than rebuilt by PDFKit.
        var incremental: Bool
    }

    /// Decides how each broken page is fixed, by removing its invisible text and
    /// reading what remains. Throws when the file cannot be edited in place.
    private static func rewrite(_ data: Data, document: PDFDocument, plans: [PagePlan], broken: [Int]) throws -> Rewrite {
        let file = try PDFFile(data)
        let pages = try file.pages()
        guard pages.count == document.pageCount else { throw Failure.unreadable }
        var edits: [Int: PageEdit] = [:]
        var stripped: [Int: PDFContentEditor.Result] = [:]
        for index in broken {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw Failure.unreadable }
            // With no selectable characters there is nothing competing with
            // the overlay. Keep the drawing even when its filters are unknown.
            if page.numberOfCharacters == 0 {
                edits[index] = .overlay(plans[index].words)
            } else {
                do {
                    stripped[index] = try PDFContentEditor.removingInvisibleText(try file.content(of: pages[index]))
                } catch {
                    // One unsupported stream shouldn't flatten the rest of the book.
                    edits[index] = .redraw(plans[index].words)
                }
            }
        }
        let removals = stripped.filter { $0.value.removed > 0 }
        var remaining: PDFDocument?
        if !removals.isEmpty {
            let edits = removals.mapValues { PDFPageEdit.replaceText(content: $0.content, overlay: nil) }
            remaining = PDFDocument(data: try PDFIncrementalEditor.apply(edits, to: data, graft: nil, origins: [:]))
            guard remaining?.pageCount == document.pageCount else { throw Failure.unreadable }
        }
        for (index, result) in stripped {
            try Task.checkCancellation()
            let words = plans[index].words
            guard let page = (result.removed > 0 ? remaining : document)?.page(at: index) else { throw Failure.unreadable }
            let kept = page.string ?? ""
            if kept.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                edits[index] = result.removed == 0 ? .overlay(words) : .retext(content: result.content, words: words)
                continue
            }
            if result.removed == 0, significantCount(kept) >= max(12, words.reduce(0) { $0 + significantCount($1.text) } / 5) {
                edits[index] = .redraw(words)
                continue
            }
            // Visible text left on the page (a publisher's footer, say) stays unless it
            // contradicts what is printed where it sits.
            let geometry = PageGeometry(page)
            let readings = words.map { reading(under: $0, on: page, geometry: geometry) }
            let contradicted = zip(words, readings).filter { $0.1 == .different }.reduce(0) { $0 + significantCount($1.0.text) }
            if looksGarbled(kept) || contradicted > max(12, significantCount(kept) / 3) {
                edits[index] = .redraw(words)
            } else {
                edits[index] = .retext(content: result.content, words: zip(words, readings).filter { $0.1 != .same }.map(\.0))
            }
        }
        return Rewrite(edits: edits, incremental: true)
    }

    private static func lineGroups(_ words: [RecognizedWord]) -> [ArraySlice<RecognizedWord>] {
        var groups: [ArraySlice<RecognizedWord>] = []
        var start = words.startIndex
        while start < words.endIndex {
            var end = start + 1
            while end < words.endIndex, words[end - 1].trailingSpace, words[end].line == words[start].line { end += 1 }
            groups.append(words[start..<end])
            start = end
        }
        return groups
    }

    /// Reopen the actual bytes before replacing the reader's copy. A valid
    /// page tree alone says nothing about selection or the font's Unicode map.
    static func verify(_ data: Data, pageCount: Int, edits: [Int: PageEdit]) throws -> Bool {
        guard let document = PDFDocument(data: data), document.pageCount == pageCount else { return false }
        for (index, edit) in edits {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { return false }
            let words: [RecognizedWord]
            switch edit {
            case .retext(_, let overlay), .overlay(let overlay), .redraw(let overlay): words = overlay
            }
            let result = placement(of: words, existing: page.string ?? "", on: page, geometry: PageGeometry(page))
            if result.checked == 0 && words.contains(where: { significantCount($0.text) > 0 }) { return false }
            if result.displaced || result.matched * 2 < result.checked { return false }
        }
        return true
    }

    /// Appends the edits to the original file. Overlays and redrawn pages are
    /// drawn with Core Graphics first, then grafted in.
    private static func write(_ work: Rewrite, data: Data, document: PDFDocument, quality: Quality, compact: CompactOverlay? = nil) throws -> Data {
        var drawings: [GraftPage] = []
        var edits: [Int: PDFPageEdit] = [:]
        var origins: [Int: (Double, Double)] = [:]
        for index in work.edits.keys.sorted() {
            guard let page = document.page(at: index) else { throw Failure.unreadable }
            let crop = page.bounds(for: .cropBox)
            origins[index] = (crop.minX, crop.minY)
            switch work.edits[index]! {
            case .retext(let content, let words):
                if words.isEmpty { edits[index] = .replaceText(content: content, overlay: nil); continue }
                edits[index] = .replaceText(content: content, overlay: drawings.count)
                drawings.append(GraftPage(index: index, image: false, words: words))
            case .overlay(let words):
                if let compact {
                    edits[index] = compact.edit(words, geometry: PageGeometry(page))
                    continue
                }
                edits[index] = .replaceText(content: nil, overlay: drawings.count)
                drawings.append(GraftPage(index: index, image: false, words: words))
            case .redraw(let words):
                edits[index] = .replaceDrawing(page: drawings.count)
                drawings.append(GraftPage(index: index, image: true, words: words))
            }
        }
        let graft = drawings.isEmpty ? nil : try draw(drawings, from: document, quality: quality)
        return try PDFIncrementalEditor.apply(edits, to: data, graft: graft, origins: origins)
    }

    /// For long, typeset books a Core Graphics form per page can exceed the upload
    /// limit. Share single-byte fonts across pages and switch maps as needed
    /// within a line. Printable ASCII has the same code in every map.
    struct CompactOverlay {
        struct Code {
            let byte: UInt8
            let font: Int?
        }
        let codes: [Character: Code]
        let widths: [Character: CGFloat]
        let unicode: [Data]

        init?(_ edits: [Int: PageEdit]) {
            var alphabet = Set<Character>()
            for edit in edits.values {
                guard case .overlay(let words) = edit else { continue }
                for word in words { alphabet.formUnion(word.text) }
            }
            guard !alphabet.isEmpty else { return nil }
            alphabet.insert(" ")
            var codes: [Character: Code] = [:]
            var widths: [Character: CGFloat] = [:]
            let font = CTFontCreateWithName("Helvetica" as CFString, 1000, nil)
            var asciiMappings: [String] = []
            var subsets: [[String]] = [[]]
            for character in alphabet.sorted() {
                let code: UInt8
                let subset: Int?
                if let ascii = character.asciiValue, (32...126).contains(ascii) {
                    code = ascii
                    subset = nil
                } else {
                    if subsets[subsets.count - 1].count == 95 { subsets.append([]) }
                    subset = subsets.count - 1
                    code = UInt8(161 + subsets[subsets.count - 1].count)
                }
                codes[character] = Code(byte: code, font: subset)
                let utf16 = String(character).utf16.map { String(format: "%04X", $0) }.joined()
                let mapping = String(format: "<%02X> ", code) + "<\(utf16)>"
                if let subset { subsets[subset].append(mapping) } else { asciiMappings.append(mapping) }
                var scalar = UniChar(code)
                var glyph: CGGlyph = 0
                CTFontGetGlyphsForCharacters(font, &scalar, &glyph, 1)
                widths[character] = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1).rounded() / 1000
            }
            self.codes = codes
            self.widths = widths
            unicode = subsets.map { Self.cmap(asciiMappings + $0) }
        }

        private static func cmap(_ mappings: [String]) -> Data {
            var map = """
            /CIDInit /ProcSet findresource begin
            12 dict begin begincmap
            /CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
            /CMapName /LexOCR def /CMapType 2 def
            1 begincodespacerange <00> <FF> endcodespacerange

            """
            for start in stride(from: 0, to: mappings.count, by: 100) {
                let group = mappings[start..<min(start + 100, mappings.count)]
                map += "\(group.count) beginbfchar\n" + group.joined(separator: "\n") + "\nendbfchar\n"
            }
            map += "endcmap CMapName currentdict /CMap defineresource pop end end"
            return Data(map.utf8)
        }

        func edit(_ words: [RecognizedWord], geometry: PageGeometry) -> PDFPageEdit {
            var runs: [(unicode: Data, content: Data)] = []
            var font = words.first?.text.first.flatMap { codes[$0]?.font } ?? 0
            var content = Data()
            let rows = lineGroups(words).map { group in
                let first = group[group.startIndex]
                return (words: group, box: geometry.pageRect(for: first.line ?? first.corners))
            }
            for row in rows {
                let line = row.words.map(geometry.place)
                guard let first = line.first, let last = line.last, first.height > 0 else { continue }
                let dx = cos(first.angle), dy = sin(first.angle)
                func offset(_ word: Word) -> CGFloat {
                    (word.origin.x - first.origin.x) * dx + (word.origin.y - first.origin.y) * dy
                }
                let strings = line.map { $0.text + ($0.trailingSpace ? " " : "") }
                let advances = strings.map { text in text.reduce(CGFloat.zero) { $0 + widths[$1]! } }
                let width = offset(last) + last.width
                let scale = width / advances.reduce(0, +)
                guard scale.isFinite, scale > 0 else { continue }
                // PDFKit merges overlapping rows of the shared font into one
                // selection. Keep each centered on its print with a gap to the
                // next row in the same column, including on rotated pages.
                let vertical = abs(dy) > abs(dx)
                var height = first.height
                for other in rows {
                    let overlaps = vertical
                        ? other.box.minY < row.box.maxY && other.box.maxY > row.box.minY
                        : other.box.minX < row.box.maxX && other.box.maxX > row.box.minX
                    guard overlaps else { continue }
                    let distance = vertical ? abs(other.box.midX - row.box.midX) : abs(other.box.midY - row.box.midY)
                    if distance > first.height * 0.4 { height = min(height, distance * 0.75) }
                }
                let baseline = (first.height - height) / 2 + height * 0.22
                let x = geometry.crop.minX + first.origin.x - dy * baseline
                let y = geometry.crop.minY + first.origin.y + dx * baseline
                let matrix = [dx * scale, dy * scale, -dy * height, dx * height, x, y].map { String(Int(($0 * 10).rounded())) }
                content.append(contentsOf: (matrix.joined(separator: " ") + " Tm[(").utf8)
                var pen: CGFloat = 0
                for (index, word) in line.enumerated() {
                    let delta = pen - offset(word)
                    if abs(delta) > first.height * 0.28 {
                        let move = Int((delta * 1000 / scale).rounded())
                        content.append(contentsOf: ")\(move)(".utf8)
                        pen -= CGFloat(move) * scale / 1000
                    }
                    for character in strings[index] {
                        let glyph = codes[character]!
                        if let next = glyph.font, next != font {
                            content.append(contentsOf: ")]TJ\n".utf8)
                            runs.append((unicode[font], content))
                            font = next
                            content = Data("[(".utf8)
                        }
                        let code = glyph.byte
                        if code == 40 || code == 41 || code == 92 { content.append(92) }
                        content.append(code)
                    }
                    pen += advances[index] * scale
                }
                content.append(contentsOf: " )]TJ\n".utf8)
            }
            runs.append((unicode[font], content))
            return .selection(runs: runs)
        }
    }

    struct GraftPage {
        let index: Int
        let image: Bool
        let words: [RecognizedWord]
    }

    /// One page per graft at its page's crop size: invisible words, over an
    /// image of the page when it is being redrawn.
    private static func draw(_ pages: [GraftPage], from document: PDFDocument, quality: Quality) throws -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw Failure.unreadable }
        for graft in pages {
            try Task.checkCancellation()
            guard let page = document.page(at: graft.index) else { throw Failure.unreadable }
            let geometry = PageGeometry(page)
            var box = CGRect(origin: .zero, size: geometry.crop.size)
            context.beginPage(mediaBox: &box)
            if graft.image {
                guard let image = pageImage(page, geometry: geometry, quality: quality) else { throw Failure.unreadable }
                context.saveGState()
                context.concatenate(geometry.output.inverted())
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(origin: .zero, size: geometry.upright))
                context.restoreGState()
            }
            drawInvisible(graft.words.map(geometry.place), in: context)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }

    /// For files that cannot be edited in place: PDFKit rebuilds the file with
    /// every broken page redrawn.
    private static func rebuild(_ data: Data, edits: [Int: PageEdit], quality: Quality) throws -> Data {
        guard let source = PDFDocument(data: data), let result = PDFDocument(data: data) else { throw Failure.unreadable }
        let order = edits.keys.sorted()
        let graft = try draw(order.map { index in
            if case .redraw(let words) = edits[index]! { GraftPage(index: index, image: true, words: words) }
            else { GraftPage(index: index, image: true, words: []) }
        }, from: source, quality: quality)
        guard let generated = PDFDocument(data: graft), generated.pageCount == order.count else { throw Failure.unreadable }
        // Removed pages stay alive so their identities are not reused while destinations are remapped.
        let originals = (0..<result.pageCount).compactMap { result.page(at: $0) }
        guard originals.count == result.pageCount else { throw Failure.unreadable }
        let indexOf = Dictionary(uniqueKeysWithValues: originals.enumerated().map { (ObjectIdentifier($1), $0) })
        var replacements: [Int: PDFPage] = [:]
        for (position, index) in order.enumerated() {
            guard let page = generated.page(at: position) else { throw Failure.unreadable }
            let original = originals[index]
            let offset = PageGeometry(original).crop.origin
            page.rotation = original.rotation
            for annotation in original.annotations where !["Widget", "Popup"].contains(annotation.type ?? "") {
                guard let copy = annotation.copy() as? PDFAnnotation else { continue }
                copy.bounds = annotation.bounds.offsetBy(dx: -offset.x, dy: -offset.y)
                page.addAnnotation(copy)
            }
            result.removePage(at: index)
            result.insert(page, at: index)
            replacements[index] = result.page(at: index)
        }
        func remap(_ destination: PDFDestination?) -> PDFDestination? {
            guard let destination, let page = destination.page,
                  let index = indexOf[ObjectIdentifier(page)], let target = replacements[index] else { return nil }
            let shift = PageGeometry(originals[index]).crop.origin
            let point = destination.point
            let mapped = PDFDestination(page: target, at: CGPoint(
                x: point.x == kPDFDestinationUnspecifiedValue ? point.x : point.x - shift.x,
                y: point.y == kPDFDestinationUnspecifiedValue ? point.y : point.y - shift.y))
            mapped.zoom = destination.zoom
            return mapped
        }
        func remapOutline(_ node: PDFOutline) {
            if let mapped = remap(node.destination) { node.destination = mapped }
            else if let action = node.action as? PDFActionGoTo, let mapped = remap(action.destination) { action.destination = mapped }
            for index in 0..<node.numberOfChildren { node.child(at: index).map(remapOutline) }
        }
        if let root = result.outlineRoot { remapOutline(root) }
        for index in 0..<result.pageCount {
            for annotation in result.page(at: index)?.annotations ?? [] where annotation.type == "Link" {
                if let action = annotation.action as? PDFActionGoTo {
                    if let mapped = remap(action.destination) { action.destination = mapped; annotation.action = action }
                } else if let mapped = remap(annotation.destination) { annotation.destination = mapped }
            }
        }
        withExtendedLifetime(originals) {}
        guard let output = result.dataRepresentation() else { throw Failure.unreadable }
        return output
    }

    // MARK: - Recognition

    struct RecognizedWord: Sendable, Equatable {
        let text: String
        /// Lower-left, lower-right and upper-left corners, normalized to the upright page.
        let corners: [CGPoint]
        let trailingSpace: Bool
        /// The same corners of the word's whole line.
        var line: [CGPoint]? = nil
        var confidence: Float = 1
    }

    struct RecognizedLine: Sendable {
        let text: String
        let words: [RecognizedWord]
        var confidence: Float { words.first?.confidence ?? 0 }

        var bounds: CGRect? {
            guard let corners = words.first?.line else { return nil }
            return corners.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
    }

    /// Reads the page in two overlapping bands. On full book pages Vision can
    /// drop a whole paragraph depending on a pixel of image size; each band is
    /// read reliably, and lines cut by a band's edge are taken from the other.
    /// Uses `VNRecognizeTextRequest`: the newer `RecognizeTextRequest` skipped
    /// paragraphs on scanned pages that this one reads.
    private static func recognize(_ image: CGImage, language: String) async throws -> [RecognizedLine] {
        let bands = [CGRect(x: 0, y: 0.45, width: 1, height: 0.55), CGRect(x: 0, y: 0, width: 1, height: 0.55)]
        let lines = try recognize(image, language: language, bands: bands)
        // Sideways lines can cross both horizontal bands and be discarded as
        // cut at both edges. Read the whole image before giving up on them.
        let sideways = lines.filter { line in
            guard let corners = line.words.first?.line else { return false }
            return abs(corners[1].y - corners[0].y) > abs(corners[1].x - corners[0].x)
        }
        if lines.isEmpty || sideways.count * 2 >= lines.count {
            let whole = try recognize(image, language: language, bands: [CGRect(x: 0, y: 0, width: 1, height: 1)])
            return quality(whole) > quality(lines) ? whole : lines
        }
        // Dot leaders can cause Vision to flip one half of a contents page.
        // Recheck with different boundaries. Leave genuinely rotated pages alone.
        func reversed(_ line: RecognizedLine) -> Bool {
            guard let points = line.words.first?.line else { return false }
            return points[1].x < points[0].x
        }
        guard lines.filter(reversed).count >= 3, lines.contains(where: { !reversed($0) }) else { return lines }
        let whole = try recognize(image, language: language, bands: [CGRect(x: 0, y: 0, width: 1, height: 1)])
        if !whole.contains(where: reversed), !whole.isEmpty { return whole }
        let tiles = [0.5, 0.25, 0.0].map { CGRect(x: 0, y: $0, width: 1, height: 0.5) }
        let retry = try recognize(image, language: language, bands: tiles)
        let upright = retry.filter { !reversed($0) }
        let original = lines.filter { !reversed($0) }
        let replacements = upright.filter { candidate in
            guard let bounds = candidate.bounds else { return false }
            return !original.contains { line in
                guard let other = line.bounds else { return false }
                return overlapRatio(bounds, other) > 0.5
            }
        }
        guard !replacements.isEmpty else { return lines }
        return (original + replacements).sorted { ($0.bounds?.midY ?? 0) > ($1.bounds?.midY ?? 0) }
    }

    private static func quality(_ lines: [RecognizedLine]) -> Float {
        lines.reduce(0) { $0 + $1.confidence * Float(significantCount($1.text)) }
    }

    private static func recognize(_ image: CGImage, language: String, bands: [CGRect]) throws -> [RecognizedLine] {
        let requests = bands.map { band in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.regionOfInterest = band
            switch language {
            case "English": request.recognitionLanguages = ["en-US"]
            case "French": request.recognitionLanguages = ["fr-FR", "en-US"]
            case "Japanese": request.recognitionLanguages = ["ja-JP", "en-US"]
            case "Chinese": request.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
            default: request.automaticallyDetectsLanguage = true
            }
            return request
        }
        try Task.checkCancellation()
        try VNImageRequestHandler(cgImage: image).perform(requests)
        var merged: [(line: RecognizedLine, box: CGRect)] = []
        for (band, request) in zip(bands, requests) {
            // Observations are normalized to the band; map them to the page.
            func page(_ point: CGPoint) -> CGPoint {
                CGPoint(x: band.minX + point.x * band.width, y: band.minY + point.y * band.height)
            }
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let text = candidate.string
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let box = CGRect(origin: page(observation.boundingBox.origin), size: CGSize(
                    width: observation.boundingBox.width * band.width, height: observation.boundingBox.height * band.height))
                // A line touching a cut edge is read whole by the other band.
                let cut = (band.minY > 0 && box.minY < band.minY + 0.004) || (band.maxY < 1 && box.maxY > band.maxY - 0.004)
                guard !cut else { continue }
                let ranges = wordRanges(in: text)
                let lineCorners = [page(observation.bottomLeft), page(observation.bottomRight), page(observation.topLeft)]
                var words: [RecognizedWord] = []
                for (offset, range) in ranges.enumerated() {
                    guard let word = try? candidate.boundingBox(for: range) else { words = []; break }
                    words.append(RecognizedWord(text: String(text[range]), corners: [page(word.bottomLeft), page(word.bottomRight), page(word.topLeft)],
                                                trailingSpace: offset < ranges.count - 1, line: lineCorners, confidence: candidate.confidence))
                }
                if words.isEmpty {
                    words = [RecognizedWord(text: text, corners: lineCorners, trailingSpace: false, line: lineCorners, confidence: candidate.confidence)]
                }
                let line = RecognizedLine(text: text, words: words)
                if let twin = merged.firstIndex(where: { overlapRatio($0.box, box) > 0.5 }) {
                    if text.count > merged[twin].line.text.count { merged[twin] = (line, box) }
                } else { merged.append((line, box)) }
            }
        }
        // Vision's reading order within each band, upper band first.
        return merged.map(\.line)
    }

    /// The overlap as a share of the smaller box.
    private static func overlapRatio(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let overlap = lhs.intersection(rhs)
        guard !overlap.isNull else { return 0 }
        let smaller = min(lhs.width * lhs.height, rhs.width * rhs.height)
        return smaller > 0 ? overlap.width * overlap.height / smaller : 0
    }

    static func wordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            if text[index].isWhitespace {
                if let begin = start { ranges.append(begin..<index); start = nil }
            } else if start == nil { start = index }
            index = text.index(after: index)
        }
        if let begin = start { ranges.append(begin..<text.endIndex) }
        return ranges
    }

    // MARK: - Geometry

    /// A recognized word positioned on a graft page, measured from the crop
    /// box's lower-left corner before the page's rotation.
    struct Word: Sendable, Equatable {
        var text: String
        var origin: CGPoint
        var width: CGFloat
        var height: CGFloat
        var angle: CGFloat
        var trailingSpace: Bool
    }

    /// Maps between three spaces: the page's own space, the upright page as it
    /// is shown, and a graft page, which is the crop box moved to the origin with
    /// the page's rotation left to the page rather than drawn in.
    struct PageGeometry {
        let crop: CGRect
        let upright: CGSize
        /// Graft page space to upright points.
        let output: CGAffineTransform
        /// The page's own space to upright points.
        var display: CGAffineTransform { CGAffineTransform(translationX: -crop.minX, y: -crop.minY).concatenating(output) }

        init(_ page: PDFPage) {
            crop = page.bounds(for: .cropBox)
            let width = crop.width, height = crop.height
            // Rotation turns the page clockwise for display.
            switch ((page.rotation % 360) + 360) % 360 {
            case 90:
                upright = CGSize(width: height, height: width)
                output = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
            case 180:
                upright = crop.size
                output = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
            case 270:
                upright = CGSize(width: height, height: width)
                output = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
            default:
                upright = crop.size
                output = .identity
            }
        }

        var isValid: Bool { crop.width.isFinite && crop.height.isFinite && crop.width >= 1 && crop.height >= 1 }

        private func uprightPoint(_ normalized: CGPoint) -> CGPoint {
            CGPoint(x: normalized.x * upright.width, y: normalized.y * upright.height)
        }

        /// Sets the word on its line's baseline, at the line's angle and height, as
        /// typeset text is. Words each tilted and sized by their own boxes make a
        /// ragged line that iOS's text selection resolves to the wrong place.
        func place(_ word: RecognizedWord) -> Word {
            let inverse = output.inverted()
            let own = word.corners.map { uprightPoint($0).applying(inverse) }
            let line = (word.line ?? word.corners).map { uprightPoint($0).applying(inverse) }
            let base = CGPoint(x: line[1].x - line[0].x, y: line[1].y - line[0].y)
            let length = hypot(base.x, base.y)
            guard length > 0 else { return Word(text: word.text, origin: own[0], width: 0, height: 0, angle: 0, trailingSpace: word.trailingSpace) }
            let along = CGPoint(x: base.x / length, y: base.y / length)
            let rise = CGPoint(x: line[2].x - line[0].x, y: line[2].y - line[0].y)
            func offset(_ point: CGPoint) -> CGFloat { (point.x - line[0].x) * along.x + (point.y - line[0].y) * along.y }
            let start = offset(own[0]), end = offset(own[1])
            return Word(text: word.text, origin: CGPoint(x: line[0].x + along.x * start, y: line[0].y + along.y * start),
                        width: end - start, height: abs(rise.y * along.x - rise.x * along.y),
                        angle: atan2(along.y, along.x), trailingSpace: word.trailingSpace)
        }

        /// The rectangle in the page's own space covering a recognized word, for PDFKit selection.
        func pageRect(for corners: [CGPoint]) -> CGRect {
            let inverse = display.inverted()
            let base = corners.map { uprightPoint($0).applying(inverse) }
            let opposite = CGPoint(x: base[1].x + base[2].x - base[0].x, y: base[1].y + base[2].y - base[0].y)
            let points = base + [opposite]
            let xs = points.map(\.x), ys = points.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
    }

    // MARK: - Rendering

    private static func render(_ page: PDFPage, geometry: PageGeometry, scale: CGFloat, color: Bool) -> CGImage? {
        guard let pageRef = page.pageRef else { return nil }
        guard let width = Int(exactly: (geometry.upright.width * scale).rounded()),
              let height = Int(exactly: (geometry.upright.height * scale).rounded()),
              width > 0, height > 0, width <= 60_000_000 / height else { return nil }
        let space = color ? CGColorSpaceCreateDeviceRGB() : CGColorSpaceCreateDeviceGray()
        let info = color ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.none.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: info) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        context.concatenate(geometry.display)
        context.clip(to: geometry.crop)
        context.drawPDFPage(pageRef)
        return context.makeImage()
    }

    /// The smallest faithful image of a page: one bit for black-on-white print,
    /// otherwise gray or color JPEG.
    private static func pageImage(_ page: PDFPage, geometry: PageGeometry, quality: Quality) -> CGImage? {
        let toneScale = quality.toneDPI / 72
        guard let color = render(page, geometry: geometry, scale: toneScale, color: true) else { return nil }
        let tones = Tones(color)
        if tones.colorful { return jpeg(color, quality: quality.jpegQuality) }
        if tones.bilevel, let gray = render(page, geometry: geometry, scale: quality.bilevelDPI / 72, color: false),
           let bits = bilevel(gray) { return bits }
        guard let gray = render(page, geometry: geometry, scale: toneScale, color: false) else { return nil }
        return jpeg(gray, quality: quality.jpegQuality)
    }

    private struct Tones {
        var colorful = false
        var bilevel = false
        init(_ image: CGImage) {
            guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
                  image.bitsPerPixel == 32 else { return }
            let row = image.bytesPerRow
            let step = max(1, Int((Double(image.width * image.height) / 250_000).squareRoot()))
            var samples = 0, tinted = 0, midtones = 0
            for y in stride(from: 0, to: image.height, by: step) {
                for x in stride(from: 0, to: image.width, by: step) {
                    let offset = y * row + x * 4
                    let r = Int(bytes[offset]), g = Int(bytes[offset + 1]), b = Int(bytes[offset + 2])
                    samples += 1
                    if max(r, g, b) - min(r, g, b) > 28 { tinted += 1 }
                    let luma = (r * 299 + g * 587 + b * 114) / 1000
                    if luma > 70 && luma < 185 { midtones += 1 }
                }
            }
            guard samples > 0 else { return }
            colorful = Double(tinted) / Double(samples) > 0.01
            bilevel = Double(midtones) / Double(samples) < 0.04
        }
    }

    /// One-bit image using Otsu's threshold, so tinted paper still drops to white.
    private static func bilevel(_ gray: CGImage) -> CGImage? {
        guard gray.bitsPerPixel == 8, let data = gray.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let width = gray.width, height = gray.height, row = gray.bytesPerRow
        var histogram = [Int](repeating: 0, count: 256)
        for y in 0..<height { for x in 0..<width { histogram[Int(bytes[y * row + x])] += 1 } }
        let total = width * height
        let sum = histogram.enumerated().reduce(0.0) { $0 + Double($1.offset * $1.element) }
        var background = 0.0, weight = 0, best = 0.0, threshold = 128
        for level in 0..<256 {
            weight += histogram[level]
            guard weight > 0, weight < total else { continue }
            background += Double(level * histogram[level])
            let lowMean = background / Double(weight)
            let highMean = (sum - background) / Double(total - weight)
            let between = Double(weight) * Double(total - weight) * (lowMean - highMean) * (lowMean - highMean)
            if between > best { best = between; threshold = level }
        }
        let packedRow = (width + 7) / 8
        var packed = [UInt8](repeating: 0, count: packedRow * height)
        for y in 0..<height {
            for x in 0..<width where Int(bytes[y * row + x]) > threshold {
                packed[y * packedRow + x / 8] |= 0x80 >> UInt8(x % 8)
            }
        }
        guard let provider = CGDataProvider(data: Data(packed) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: packedRow,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A JPEG-backed image, which Core Graphics embeds in the PDF without recompressing.
    private static func jpeg(_ image: CGImage, quality: CGFloat) -> CGImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Draws words as invisible text sized to cover the printed words, so
    /// selection follows what is on the page.
    private static func drawInvisible(_ words: [Word], in context: CGContext) {
        guard !words.isEmpty else { return }
        let reference: CGFloat = 100
        let base = CTFontCreateWithName("Helvetica" as CFString, reference, nil)
        let span = CTFontGetAscent(base) + CTFontGetDescent(base)
        context.saveGState()
        context.setTextDrawingMode(.invisible)
        context.textMatrix = .identity
        for word in words where word.width > 0.5 && word.height > 0.5 {
            let size = reference * word.height / span
            let font = CTFontCreateCopyWithAttributes(base, size, nil, nil)
            // Plain glyphs: kerning and ligatures would add adjustments and ActualText spans.
            let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTKernAttributeName as String): 0, NSAttributedString.Key(kCTLigatureAttributeName as String): 0]
            let measured = CTLineCreateWithAttributedString(NSAttributedString(string: word.text, attributes: attributes))
            let natural = CGFloat(CTLineGetTypographicBounds(measured, nil, nil, nil))
            guard natural > 0 else { continue }
            // PDFKit may join the last word to the first through undecodable
            // glyphs in the original drawing. Terminate even the final line.
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: word.text + " ", attributes: attributes))
            context.saveGState()
            context.translateBy(x: word.origin.x, y: word.origin.y)
            context.rotate(by: word.angle)
            context.scaleBy(x: word.width / natural, y: 1)
            context.textPosition = CGPoint(x: 0, y: CTFontGetDescent(font))
            CTLineDraw(line, context)
            context.restoreGState()
        }
        context.restoreGState()
    }
}
