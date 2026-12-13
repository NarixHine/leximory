import UIKit
import WebKit
import os

/// 圈选查词 on web text: EPUB pages and webpages. When a trace begins, the page measures the characters
/// it draws once (`reading-scribble.js`); the trace is then read natively, as on a PDF or an article,
/// and only the final words go back to the page to become a selection with its context.
@MainActor final class WebScribbleLookup: ScribbleLookup {
    private struct Snapshot {
        let text: NSString
        let glyphs: [ScribbleGeometry.Glyph]
    }

    private weak var web: WKWebView?
    private let navigation: ScribbleNavigation
    private let ready: () -> Bool
    private let measure: (WKWebView) async -> Any?
    private let open: (WebScribbleLookup, WKWebView, NSRange) async -> Bool
    /// Clears what the page had selected or open when a trace begins.
    var prepare: (() -> Void)?
    private var snapshot: Snapshot?
    private var generation = 0
    /// Measuring for the stroke now down started when it touched down.
    private var speculated = false
    private var zoom: NSKeyValueObservation?

    private init(web: WKWebView, ready: @escaping () -> Bool, measure: @escaping (WKWebView) async -> Any?,
                 open: @escaping (WebScribbleLookup, WKWebView, NSRange) async -> Bool) {
        self.web = web
        self.ready = ready
        self.measure = measure
        self.open = open
        navigation = ScribbleNavigation(web.scrollView)
        super.init(host: web)
        // The mark is drawn at the zoom it was measured at.
        zoom = web.scrollView.observe(\.zoomScale, options: [.old, .new]) { [weak self] _, change in
            // WebKit sets the zoom again during layout; only a real change moves the words.
            guard let old = change.oldValue, let new = change.newValue, abs(old - new) > 0.001 else { return }
            Task { @MainActor in self?.endLookup() }
        }
    }

    override func armed(at point: CGPoint?) -> Bool { ScribbleLookupPreference.isEnabled && ready() }

    /// Turns an EPUB's pages, which run sideways whichever way its lines do. Without one the page scrolls.
    weak var pageTurn: UIGestureRecognizer?
    /// Whether the book's lines run down the page, as Japanese books are set.
    var verticalWriting: () -> Bool = { false }

    override func navigationRecognizers() -> [UIGestureRecognizer] {
        navigation.recognizers + [pageTurn].compactMap { $0 }
    }

    override func navigationContext() -> PencilIntent.Context {
        guard pageTurn != nil else { return navigation.context }
        return PencilIntent.Context(across: verticalWriting() ? CGVector(dx: 1, dy: 0) : CGVector(dx: 0, dy: 1),
                                    movesVertically: false, movesHorizontally: true)
    }

    /// The page moved on under the mark, as when an EPUB turns its page.
    func pageMoved() { endLookup() }

    override func setScrollingSuspended(_ suspended: Bool) {
        navigation.suspend(suspended)
        pageTurn?.isEnabled = !suspended
    }

    override func tearDown() {
        generation += 1
        zoom = nil
        super.tearDown()
    }

    /// Measuring starts as the Pencil touches down, while its intent is still being read, so the
    /// words are known by the time the stroke reads as a trace. Nothing moves meanwhile: the page's
    /// scrolling waits on the verdict.
    override func traceMayBegin() {
        // A trace lifted before its words were measured is still waiting on that measurement.
        guard !isTracing else { return }
        startMeasuring()
        speculated = true
    }

    override func traceWontBegin() {
        guard speculated else { return }
        generation += 1
        snapshot = nil
        speculated = false
    }

    override func traceWillBegin() {
        prepare?()
        if !speculated { startMeasuring() }
        speculated = false
    }

    private func startMeasuring() {
        snapshot = nil
        generation += 1
        let current = generation
        Task { [weak self] in
            guard let self, let web = self.web else { return }
            let value = await self.measure(web)
            guard current == self.generation, let web = self.web else { return }
            self.snapshot = Self.snapshot(from: value, in: web)
            self.captureBecameReady()
        }
    }

    override var canCapture: Bool { snapshot != nil }

    override func capture(_ points: [CGPoint]) -> Capture? {
        guard let snapshot, points.count >= 2,
              let range = Self.capture(text: snapshot.text, glyphs: snapshot.glyphs, trace: points) else { return nil }
        return Capture(range: range, rects: ScribbleGeometry.lineRects(snapshot.glyphs, in: range))
    }

    /// Separates blocks in a page's measured text (`reading-scribble.js`).
    static let blockSeparator = "\u{2029}"

    /// The words a trace means, within one block. A page's text is measured in document order, which
    /// need not be the order it shows in: a caption, a sidebar or a neighboring column can sit right
    /// beside a paragraph and far from it in the document. A trace that strayed into one would
    /// otherwise take every character in between, so only the block the trace covers most counts.
    static func capture(text: NSString, glyphs: [ScribbleGeometry.Glyph], trace: [CGPoint]) -> NSRange? {
        guard let range = ScribbleGeometry.capture(text: text, glyphs: glyphs, trace: trace, yDown: true) else { return nil }
        let blocks = blocks(in: text, overlapping: range)
        guard blocks.count > 1 else { return range }
        let reach = ScribbleGeometry.boundingBox(trace)
        var best: (block: NSRange, score: Int)?
        for block in blocks {
            let taken = NSIntersectionRange(block, range)
            let score = glyphs.reduce(0) { $0 + (NSLocationInRange($1.index, taken) && $1.bounds.intersects(reach) ? 1 : 0) }
            if score > (best?.score ?? -1) { best = (block, score) }
        }
        guard let block = best?.block else { return range }
        let inside = glyphs.filter { NSLocationInRange($0.index, block) }
        let confined = ScribbleGeometry.capture(text: text, glyphs: inside, trace: trace, yDown: true).map { NSIntersectionRange($0, block) }
        if let confined, confined.length > 0 { return confined }
        let taken = NSIntersectionRange(block, range)
        return taken.length > 0 ? taken : nil
    }

    /// The whole blocks a range reaches into.
    static func blocks(in text: NSString, overlapping range: NSRange) -> [NSRange] {
        var blocks: [NSRange] = []
        let before = text.range(of: blockSeparator, options: .backwards, range: NSRange(location: 0, length: range.location))
        var start = before.location == NSNotFound ? 0 : NSMaxRange(before)
        while start <= NSMaxRange(range), start < text.length {
            let next = text.range(of: blockSeparator, range: NSRange(location: start, length: text.length - start))
            let end = next.location == NSNotFound ? text.length : next.location
            if end > start, NSIntersectionRange(NSRange(location: start, length: end - start), range).length > 0 {
                blocks.append(NSRange(location: start, length: end - start))
            }
            guard next.location != NSNotFound else { break }
            start = NSMaxRange(next)
        }
        return blocks
    }

    override func markSurface() -> (layer: CALayer, convert: (CGRect) -> CGRect, unit: CGFloat)? {
        // The scroll view's layer is in content coordinates, so the mark scrolls with the page.
        guard let web else { return nil }
        let scroll = web.scrollView
        return (scroll.layer, { [weak web, weak scroll] rect in
            guard let web, let scroll else { return rect }
            return web.convert(rect, to: scroll)
        }, 1)
    }

    override func lookUp(_ capture: Capture, at point: CGPoint) -> Bool {
        guard let web else { return false }
        let current = generation
        Task { [weak self] in
            guard let self else { return }
            let opened = await self.open(self, web, capture.range)
            if !opened, current == self.generation { self.endLookup() }
        }
        return true
    }

    /// The page's measurements in the web view's coordinates. Pages report document coordinates,
    /// which the scroll view's content scales by its zoom.
    private static func snapshot(from value: Any?, in web: WKWebView) -> Snapshot {
        guard let body = value as? [String: Any], let text = body["text"] as? String,
              let numbers = body["glyphs"] as? [NSNumber], numbers.count % 5 == 0 else {
            return Snapshot(text: "", glyphs: [])
        }
        let scroll = web.scrollView, zoom = scroll.zoomScale
        var glyphs: [ScribbleGeometry.Glyph] = []
        glyphs.reserveCapacity(numbers.count / 5)
        for start in stride(from: 0, to: numbers.count, by: 5) {
            let content = CGRect(x: numbers[start + 1].doubleValue * zoom, y: numbers[start + 2].doubleValue * zoom,
                                 width: numbers[start + 3].doubleValue * zoom, height: numbers[start + 4].doubleValue * zoom)
            glyphs.append(.init(index: numbers[start].intValue, bounds: scroll.convert(content, to: web)))
        }
        return Snapshot(text: text as NSString, glyphs: glyphs)
    }
}

// MARK: - Surfaces

extension WebScribbleLookup {
    /// An EPUB page. The reader's own selection report supplies the context and location.
    static func ebook(web: LearningWebView, reader: EbookReaderState) -> WebScribbleLookup {
        WebScribbleLookup(web: web, ready: { [weak reader] in reader?.ready == true }, measure: { web in
            try? await web.callAsyncJavaScript("return window.readerScribbleSnapshot()", arguments: [:], in: nil, contentWorld: .page)
        }, open: { [weak reader] lookup, web, range in
            guard let reader, let body = try? await web.callAsyncJavaScript("return window.readerScribbleSelection(start, end)",
                    arguments: ["start": range.location, "end": NSMaxRange(range)], in: nil, contentWorld: .page) as? [String: Any],
                  let quote = body["quote"] as? String, let context = body["context"] as? String,
                  let offset = body["offset"] as? Int, let anchor = body["rect"] as? [String: Double] else { return false }
            let rect = web.convert(CGRect(x: anchor["x"] ?? 0, y: anchor["y"] ?? 0,
                width: anchor["width"] ?? 0, height: anchor["height"] ?? 0), to: nil)
            let selection = EbookSelection(quote: quote, context: context, offset: offset, location: body["location"] as? String, rect: rect)
            reader.lookUp(selection, from: web) { [weak lookup] in lookup?.endLookup() }
            return true
        })
    }

    /// A webpage, read in the browser's isolated world so the page cannot see or alter it.
    static func webpage(_ web: BrowserWebView) -> WebScribbleLookup {
        WebScribbleLookup(web: web, ready: { [weak web] in web?.url != nil && web?.lookup != nil }, measure: { web in
            guard let source = scribbleSource else { return nil }
            return try? await web.callAsyncJavaScript("if (!globalThis.leximoryScribble) { \(source) }\nreturn leximoryScribble.webpageSnapshot();",
                arguments: [:], in: nil, contentWorld: BrowserWebView.world)
        }, open: { _, web, range in
            guard let web = web as? BrowserWebView else { return false }
            let traced = "globalThis.leximoryScribble?.range(\(range.location), \(NSMaxRange(range)))"
            let script = BrowserWebView.contextFunction + "\nconst range = \(traced);\nreturn range ? leximoryContext(range) : null;"
            do {
                guard let value = try await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: BrowserWebView.world),
                      JSONSerialization.isValidJSONObject(value) else { return false }
                let selection = try JSONDecoder().decode(BrowserSelection.self, from: JSONSerialization.data(withJSONObject: value))
                return await web.lookUp(selection, modality: .pencil, range: traced)
            } catch {
                Logger(subsystem: "com.leximory.reader", category: "browser").error("Traced words could not be read: code=\((error as NSError).code)")
                return false
            }
        })
    }

    static let scribbleSource: String? = Bundle.main.url(forResource: "reading-scribble", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
}
