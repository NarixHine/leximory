import UIKit
import PDFKit
import LeximoryCore

/// 圈选查词 on a PDF. The Pencil scrolls the pages as well as tracing on them; pages without a text
/// layer leave it to scroll alone, and the handles of an existing selection stay PDFKit's.
@MainActor final class PDFScribbleLookup: ScribbleLookup {
    private weak var pdf: LearningPDFView?
    private let reader: EbookReaderState
    private var glyphBounds: [ObjectIdentifier: [Int: CGRect]] = [:]
    private var pagesWithText: [Int: Bool] = [:]

    init(pdf: LearningPDFView, reader: EbookReaderState) {
        self.pdf = pdf
        self.reader = reader
        super.init(host: pdf)
    }

    override func armed(at point: CGPoint? = nil) -> Bool {
        guard ScribbleLookupPreference.isEnabled, reader.ready, !reader.drawingEnabled,
              let pdf, let document = pdf.document else { return false }
        guard let point, let page = pdf.page(for: point, nearest: true) else { return true }
        let index = document.index(for: page)
        if let known = pagesWithText[index] { return known }
        let hasText = page.numberOfCharacters > 0
        pagesWithText[index] = hasText
        return hasText
    }

    override func allowsTrace(at point: CGPoint) -> Bool {
        nearText(point) && !onSelectionHandle(point)
    }

    /// Margins, gutters and the gaps between pages hold nothing to trace: a Pencil stroke starting
    /// there scrolls without waiting. A loop starts close beside the words it goes round.
    private func nearText(_ point: CGPoint) -> Bool {
        guard let pdf, let page = pdf.page(for: point, nearest: false) else { return false }
        let reach = Self.textReach / max(pdf.scaleFactor, 0.01)
        let center = pdf.convert(point, to: page)
        let area = CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2)
        return page.selection(for: area)?.string?.contains { !$0.isWhitespace } == true
    }

    private func onSelectionHandle(_ point: CGPoint) -> Bool {
        guard let pdf, let selection = pdf.currentSelection,
              let first = selection.pages.first, let last = selection.pages.last,
              let head = selection.selectionsByLine().first?.bounds(for: first),
              let tail = selection.selectionsByLine().last?.bounds(for: last) else { return false }
        let handles = [pdf.convert(CGPoint(x: head.minX, y: head.midY), from: first),
                       pdf.convert(CGPoint(x: tail.maxX, y: tail.midY), from: last)]
        return handles.contains { hypot($0.x - point.x, $0.y - point.y) < 22 }
    }

    override func setScrollingSuspended(_ suspended: Bool) { pdf?.setScrollingSuspended(suspended) }

    override func navigationRecognizers() -> [UIGestureRecognizer] {
        [pdf?.pagesScroll?.panGestureRecognizer].compactMap { $0 }
    }

    override func navigationContext() -> PencilIntent.Context {
        pdf?.pagesScroll.map { ScribbleNavigation($0).context } ?? PencilIntent.Context()
    }

    override func traceWillBegin() {
        reader.annotationSelection = nil
        pdf?.dismissSelection()
        glyphBounds = [:]
    }

    /// The trace and its mark live under the dark-mode page filter. Selection blue passes through it
    /// as PDFKit's own selection does; the paw is compensated to keep the selection menu's colors.
    override func traceAppearance() -> ScribbleTraceView.Appearance {
        let dark = pdf?.traitCollection.userInterfaceStyle == .dark
        return ScribbleTraceView.Appearance(ink: UIColor.systemBlue.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)),
                                            paint: { $0.compensatingPDFPageFilter(dark: dark) }, dark: dark)
    }

    override func markSurface() -> (layer: CALayer, convert: (CGRect) -> CGRect, unit: CGFloat)? {
        guard let pdf, let surface = pdf.documentView else { return nil }
        // The page surface scales with zoom.
        let unit = surface.convert(CGRect(x: 0, y: 0, width: 1, height: 1), from: pdf).width
        return (surface.layer, { [weak pdf, weak surface] rect in
            guard let pdf, let surface else { return rect }
            return surface.convert(rect, from: pdf)
        }, unit)
    }

    override func capture(_ points: [CGPoint]) -> Capture? {
        guard let pdf, points.count >= 2, let page = dominantPage(points), let text = page.string else { return nil }
        let trace = points.map { pdf.convert($0, to: page) }
        let glyphs = glyphs(on: page, in: ScribbleGeometry.boundingBox(trace).insetBy(dx: -24, dy: -24))
        guard let hit = ScribbleGeometry.capture(text: text as NSString, glyphs: glyphs, trace: trace) else { return nil }
        let wrap = Self.wrappedWord(at: hit, in: text as NSString, language: reader.readingLanguage)
        let range = wrap?.range ?? hit
        guard let selection = page.selection(for: range) else { return nil }
        let rects = selection.selectionsByLine().flatMap { line in line.pages.map { pdf.convert(line.bounds(for: $0), from: $0) } }
        return Capture(range: range, rects: rects, payload: Hit(selection: selection, word: wrap?.word))
    }

    private struct Hit {
        let selection: PDFSelection
        let word: String?
    }

    /// Keep PDFKit's printed range for both marks. Only the lookup uses the joined spelling.
    static func wrappedWord(at hit: NSRange, in text: NSString, language: String) -> (range: NSRange, word: String)? {
        guard hit.length <= 128 else { return nil }
        let start = max(0, hit.location - 128)
        let end = min(text.length, NSMaxRange(hit) + 128)
        let nearby = text.substring(with: NSRange(location: start, length: end - start))
        for match in nearby.matches(of: #/(\p{L}[\p{L}\p{M}]*)[-\u{2010}\u{00AD}][ \t]*\R[ \t]*(\p{L}[\p{L}\p{M}]*)/#) {
            let local = NSRange(match.range, in: nearby)
            let range = NSRange(location: start + local.location, length: local.length)
            guard NSIntersectionRange(range, hit) == hit,
                  range.location == hit.location || NSMaxRange(range) == NSMaxRange(hit) else { continue }
            let word = PDFHighlightExcerpt.reflow(String(match.0), language: language, isWord: PDFWrapSpelling.isWord(language: language))
            if word == match.1 + match.2 { return (range, word) }
        }
        return nil
    }

    override func lookUp(_ capture: Capture, at point: CGPoint) -> Bool {
        guard let pdf, let hit = capture.payload as? Hit, var selection = EbookSelection.pdf(hit.selection, in: pdf) else { return false }
        if let word = hit.word {
            let range = NSRange(location: selection.offset, length: selection.quote.utf16.count)
            let context = (selection.context as NSString).replacingCharacters(in: range, with: word)
            selection = EbookSelection(quote: word, context: context, offset: selection.offset, location: selection.location, rect: selection.rect)
        }
        reader.lookUp(selection, from: pdf) { [weak self] in self?.endLookup() }
        return true
    }

    /// The page holding most of the trace; a lookup reads one page.
    private func dominantPage(_ points: [CGPoint]) -> PDFPage? {
        guard let pdf else { return nil }
        let stride = max(1, points.count / 24)
        var counts: [ObjectIdentifier: (page: PDFPage, count: Int)] = [:]
        for index in Swift.stride(from: 0, to: points.count, by: stride) {
            guard let page = pdf.page(for: points[index], nearest: true) else { continue }
            counts[ObjectIdentifier(page), default: (page, 0)].count += 1
        }
        return counts.values.max { $0.count < $1.count }?.page
    }

    private func glyphs(on page: PDFPage, in rect: CGRect) -> [ScribbleGeometry.Glyph] {
        guard let candidates = page.selection(for: rect) else { return [] }
        let key = ObjectIdentifier(page)
        var cache = glyphBounds[key] ?? [:]
        var glyphs: [ScribbleGeometry.Glyph] = []
        for item in 0..<candidates.numberOfTextRanges(on: page) {
            let range = candidates.range(at: item, on: page)
            guard range.location != NSNotFound else { continue }
            for index in range.location..<NSMaxRange(range) {
                // Measured the way the final selection draws. characterBounds(at:) can disagree with it
                // by a character after the line breaks PDFKit inserts into the page text.
                let bounds = cache[index] ?? page.selection(for: NSRange(location: index, length: 1))?.bounds(for: page) ?? .null
                cache[index] = bounds
                guard !bounds.isNull, !bounds.isEmpty, bounds.width.isFinite, bounds.height.isFinite else { continue }
                glyphs.append(.init(index: index, bounds: bounds))
            }
        }
        glyphBounds[key] = cache
        return glyphs
    }
}

extension EbookReaderState {
    /// Traced words in an ebook, looked up as if they had been selected and 猫忆查 chosen. While
    /// offline the selection menu opens instead, so 辞典, 荧光笔 and 复制 still answer.
    func lookUp(_ selection: EbookSelection, from source: UIView, onMenuDismiss: @escaping () -> Void) {
        guard readOnly else {
            selectionAction = EbookSelectionAction(kind: .define, selection: selection)
            return
        }
        self.selection = selection
        menuSelection = selection
        let anchor = source.convert(selection.rect, from: nil).insetBy(dx: 0, dy: -12)
        ReadingGlassMenu.present(from: source, rect: anchor,
            elements: EbookLearningMenu.composedActions(reader: self, selection: selection, source: source)) { [weak self] in
            if let self {
                if self.selection == selection { self.selection = nil }
                if self.menuSelection == selection { self.menuSelection = nil }
            }
            onMenuDismiss()
        }
    }
}

// MARK: - Dark page filter

extension UIColor {
    /// The color to paint inside a PDF view so that it reads as this color once the dark-mode page
    /// filter (an inversion and a 180-degree hue rotation) has run. Light appearance paints it as is.
    /// Translucent colors blend into white and raise their opacity as needed to stay in gamut.
    func compensatingPDFPageFilter(dark: Bool) -> UIColor {
        guard dark else { return self }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let twiceLuminance = 2 * (0.213 * red + 0.715 * green + 0.072 * blue)
        let opacityScale = max(1, twiceLuminance - min(red, green, blue))
        return UIColor(red: 1 - (twiceLuminance - red) / opacityScale,
                       green: 1 - (twiceLuminance - green) / opacityScale,
                       blue: 1 - (twiceLuminance - blue) / opacityScale,
                       alpha: min(1, alpha * opacityScale))
    }
}

// MARK: - Selection

extension EbookSelection {
    /// A PDF selection as 猫忆查 reads it: the quote with up to 1,400 characters of its page on each side.
    @MainActor static func pdf(_ selection: PDFSelection, in view: PDFView) -> EbookSelection? {
        guard let quote = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !quote.isEmpty, quote.count <= 1024,
              let page = selection.pages.first, let pageText = page.string,
              selection.numberOfTextRanges(on: page) > 0 else { return nil }
        let selectedRange = selection.range(at: 0, on: page)
        let text = pageText as NSString
        guard selectedRange.location != NSNotFound, NSMaxRange(selectedRange) <= text.length else { return nil }
        let start = max(0, selectedRange.location - 1400)
        let end = min(text.length, NSMaxRange(selectedRange) + 1400)
        let context = text.substring(with: NSRange(location: start, length: end - start)) as NSString
        let offset = selectedRange.location - start
        let length = (quote as NSString).length
        let location = String((view.document?.index(for: page) ?? 0) + 1)
        let rect = view.convert(view.convert(selection.bounds(for: page), from: page), to: nil)
        if offset + length <= context.length, context.substring(with: NSRange(location: offset, length: length)) == quote {
            return EbookSelection(quote: quote, context: context as String, offset: offset, location: location, rect: rect)
        }
        return EbookSelection(quote: quote, context: quote, offset: 0, location: location, rect: rect)
    }
}
