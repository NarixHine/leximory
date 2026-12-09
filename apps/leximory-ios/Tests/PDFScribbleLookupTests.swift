import Testing
import UIKit
import PDFKit
@testable import Leximory

@Suite struct PDFScribbleGeometryTests {
    typealias Geometry = PDFScribbleGeometry

    /// One line of 10 × 14 pt cells starting at x = 0, baseline cell bottom at y = 100 (page space, y up).
    static func line(_ text: String, y: CGFloat = 100, width: CGFloat = 10, height: CGFloat = 14) -> [Geometry.Glyph] {
        (text as NSString).length == 0 ? [] : (0..<(text as NSString).length).map {
            Geometry.Glyph(index: $0, bounds: CGRect(x: CGFloat($0) * width, y: y, width: width, height: height))
        }
    }

    static func ellipse(around rect: CGRect, margin: CGFloat = 4, turns: Double = 1, start: Double = 0) -> [CGPoint] {
        let rx = rect.width / 2 + margin, ry = rect.height / 2 + margin
        return (0...Int(48 * turns)).map { step in
            let angle = start + Double(step) / 48 * 2 * .pi
            return CGPoint(x: rect.midX + rx * cos(angle), y: rect.midY + ry * sin(angle))
        }
    }

    static func quote(_ text: String, _ glyphs: [Geometry.Glyph], _ trace: [CGPoint]) -> String? {
        Geometry.capture(text: text as NSString, glyphs: glyphs, trace: trace).map { (text as NSString).substring(with: $0) }
    }

    @Test func circlesAndLoopsReadAsAreas() {
        #expect(Geometry.shape(of: Self.ellipse(around: CGRect(x: 0, y: 0, width: 60, height: 20))) == .loop)
        // A long, thin loop around a single line.
        #expect(Geometry.shape(of: Self.ellipse(around: CGRect(x: 0, y: 0, width: 600, height: 14), margin: 2)) == .loop)
        // A loop left open, like a C.
        #expect(Geometry.shape(of: Array(Self.ellipse(around: CGRect(x: 0, y: 0, width: 60, height: 30)).prefix(36))) == .loop)
        // Lines, including a wavering underline.
        #expect(Geometry.shape(of: (0...40).map { CGPoint(x: CGFloat($0) * 5, y: 0) }) == .stroke)
        #expect(Geometry.shape(of: (0...40).map { CGPoint(x: CGFloat($0) * 5, y: $0 % 2 == 0 ? 0 : 1.5) }) == .stroke)
    }

    @Test func aLoopTakesTheWholeWordsItSurrounds() {
        let text = "The quick brown fox jumps"
        let glyphs = Self.line(text)
        let brown = CGRect(x: 100, y: 100, width: 50, height: 14)
        #expect(Self.quote(text, glyphs, Self.ellipse(around: brown)) == "brown")
        // Sloppy: misses the last letter, grazes the space before.
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 96, y: 100, width: 42, height: 14), margin: 2)) == "brown")
        // Two words, starting the loop anywhere and going round twice.
        let phrase = CGRect(x: 100, y: 100, width: 90, height: 14)
        #expect(Self.quote(text, glyphs, Self.ellipse(around: phrase, turns: 2, start: 2)) == "brown fox")
        // A third of a long word is enough to mean the word.
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 40, y: 100, width: 20, height: 14), margin: 1)) == "quick")
    }

    @Test func aLineTakesTheWordsItStrikesOrUnderlines() {
        let text = "The quick brown fox jumps"
        let glyphs = Self.line(text)
        let underline = (0...20).map { CGPoint(x: 40 + CGFloat($0) * 5.5, y: 96) }
        #expect(Self.quote(text, glyphs, underline) == "quick brown")
        let strike = (0...10).map { CGPoint(x: 202 + CGFloat($0) * 4, y: 107) }
        #expect(Self.quote(text, glyphs, strike) == "jumps")
    }

    @Test func anUnderlineDoesNotReachTheNextLine() {
        let text = "first line\nsecond line"
        let first = Self.line("first line", y: 100)
        let second = Self.line("second line", y: 83).map { Geometry.Glyph(index: $0.index + 11, bounds: $0.bounds) }
        // Beneath "first", well above the second line's middle.
        let underline = (0...10).map { CGPoint(x: CGFloat($0) * 5, y: 97) }
        #expect(Self.quote(text, first + second, underline) == "first")
    }

    @Test func ideographsAreTakenAsDrawn() {
        let text = "我们今天学习语块的用法"
        let glyphs = Self.line(text, width: 14)
        // 学习语块 spans characters 4 through 7.
        let chunk = CGRect(x: 56, y: 100, width: 56, height: 14)
        #expect(Self.quote(text, glyphs, Self.ellipse(around: chunk, margin: 3)) == "学习语块")
    }

    @Test func aTraceAwayFromTextFindsNothing() {
        let text = "The quick brown fox"
        #expect(Self.quote(text, Self.line(text), Self.ellipse(around: CGRect(x: 40, y: 300, width: 40, height: 20))) == nil)
        #expect(Self.quote(text, [], Self.ellipse(around: CGRect(x: 40, y: 100, width: 40, height: 20))) == nil)
    }

    @Test func compensationRoundTripsThroughTheDarkPageFilter() {
        // What the trace paints in dark appearance: the 猫忆查 surface, its glyph, the dark annotation green and paper.
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let colors: [UIColor] = [UIColor(red: 67 / 255, green: 73 / 255, blue: 67 / 255, alpha: 1), .white,
                                 LeximoryPalette.annotationUnderlineUI.resolvedColor(with: dark).withAlphaComponent(1),
                                 LeximoryPalette.paperUI.resolvedColor(with: dark)]
        for color in colors {
            var source = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
            color.compensatingPDFPageFilter(dark: true).getRed(&source.r, green: &source.g, blue: &source.b, alpha: &source.a)
            // Composite over the white page, invert, then rotate the hue by 180 degrees.
            let over = [source.r, source.g, source.b].map { 1 - ($0 * source.a + (1 - source.a)) }
            let luminance = 0.213 * over[0] + 0.715 * over[1] + 0.072 * over[2]
            let shown = over.map { 2 * luminance - $0 }
            var target = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
            color.getRed(&target.r, green: &target.g, blue: &target.b, alpha: &target.a)
            for (value, expected) in zip(shown, [target.r, target.g, target.b]) { #expect(abs(value - expected) < 0.02) }
        }
        #expect(UIColor.red.compensatingPDFPageFilter(dark: false) == .red)
    }
}

@Suite(.serialized) @MainActor struct PDFScribbleLookupTests {
    @MainActor private struct Harness {
        let pdf: LearningPDFView
        let reader: EbookReaderState
        let scribble: PDFScribbleLookup
        let page: PDFPage
        let close: () -> Void
        var markCount: Int { pdf.documentView?.layer.sublayers?.filter { ($0 as? CAShapeLayer)?.zPosition == 1 }.count ?? 0 }

        /// A loop around the given word, in view coordinates.
        func loop(around word: String, margin: CGFloat = 5) throws -> [CGPoint] {
            let text = try #require(page.string) as NSString
            let range = text.range(of: word)
            let selection = try #require(page.selection(for: range))
            let bounds = pdf.convert(selection.bounds(for: page), from: page)
            return PDFScribbleGeometryTests.ellipse(around: bounds, margin: margin)
        }
    }

    private func harness(readOnly: Bool = false) throws -> Harness {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { context in
            context.beginPage()
            ("A river flows past the old mill." as NSString).draw(at: CGPoint(x: 30, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            ("我们今天学习语块。" as NSString).draw(at: CGPoint(x: 30, y: 160), withAttributes: [.font: UIFont.systemFont(ofSize: 22)])
        }
        let reader = EbookReaderState()
        reader.format = "pdf"; reader.ready = true; reader.canBookmark = true
        reader.readOnly = readOnly; reader.offline = readOnly
        let pdf = LearningPDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        pdf.reader = reader
        pdf.document = PDFDocument(data: data)
        let scribble = PDFScribbleLookup(pdf: pdf, reader: reader)
        pdf.scribble = scribble
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        let host = UIViewController(); host.view = pdf
        window.rootViewController = host; window.makeKeyAndVisible()
        pdf.layoutIfNeeded()
        let page = try #require(pdf.document?.page(at: 0))
        return Harness(pdf: pdf, reader: reader, scribble: scribble, page: page) {
            ReadingGlassMenu.dismiss(from: pdf)
            scribble.tearDown()
            pdf.dismissSelection()
            window.isHidden = true; window.rootViewController = nil; previous?.makeKey()
        }
    }

    private func trace(_ points: [CGPoint], with scribble: PDFScribbleLookup) -> Bool {
        scribble.begin(points)
        for count in stride(from: 4, through: points.count, by: 4) { scribble.extend(Array(points.prefix(count)), force: true) }
        return scribble.finish(points)
    }

    @Test func liftingThePencilLooksUpTheCircledWordsInContext() async throws {
        let harness = try harness()
        defer { harness.close() }
        #expect(trace(try harness.loop(around: "river"), with: harness.scribble))
        let action = try #require(harness.reader.selectionAction)
        guard case .define = action.kind else { Issue.record("Expected 猫忆查"); return }
        #expect(action.selection.quote == "river")
        #expect(action.selection.location == "1")
        let context = action.selection.context as NSString
        #expect(context.substring(with: NSRange(location: action.selection.offset, length: 5)) == "river")
        #expect(context.length > 5)
        // The words keep their mark while 猫忆查 explains them, and let go when it closes. No hidden
        // selection is left behind to swallow the next tap.
        #expect(harness.pdf.currentSelection == nil)
        #expect(harness.reader.selection == nil)
        #expect(harness.markCount == 1)
        harness.scribble.endLookup()
        try await Task.sleep(for: .milliseconds(400))
        #expect(harness.markCount == 0)
    }

    @Test func chineseIsTracedCharacterByCharacter() throws {
        let harness = try harness()
        defer { harness.close() }
        // PDFKit's character bounds on this line run one character behind its selections; the trace
        // must take what the reader sees highlighted.
        #expect(trace(try harness.loop(around: "语块", margin: 4), with: harness.scribble))
        #expect(harness.reader.selectionAction?.selection.quote == "语块")
    }

    @Test func offlineSelectsTheWordsAndOffersTheMenuInstead() async throws {
        let harness = try harness(readOnly: true)
        defer { harness.close() }
        #expect(trace(try harness.loop(around: "mill"), with: harness.scribble))
        #expect(harness.reader.selectionAction == nil)
        #expect(harness.reader.menuSelection?.quote == "mill")
        #expect(harness.reader.selection?.quote == "mill")
        #expect(harness.markCount == 1)
        let actions = EbookLearningMenu.composedActions(reader: harness.reader, selection: try #require(harness.reader.menuSelection), source: harness.pdf)
        let titles = actions.compactMap { ($0 as? UIAction)?.title }
        #expect(!titles.contains(ReadingSelectionMenu.lookupTitle))
        #expect(titles.contains("辞典") && titles.contains("荧光笔") && titles.contains("复制"))
    }

    @Test func aTraceThatFindsNothingLeavesThePageAsItWas() async throws {
        let harness = try harness()
        defer { harness.close() }
        let margin = PDFScribbleGeometryTests.ellipse(around: CGRect(x: 120, y: 420, width: 80, height: 40))
        #expect(!trace(margin, with: harness.scribble))
        #expect(harness.reader.selectionAction == nil)
        #expect(harness.pdf.currentSelection == nil)
        try await Task.sleep(for: .milliseconds(400))
        #expect(harness.markCount == 0)
    }

    @Test func theTraceDoesNotLookLikeHandwritingAndLeavesThePage() async throws {
        let harness = try harness()
        defer { harness.close() }
        let points = try harness.loop(around: "flows")
        harness.scribble.begin(points)
        harness.scribble.extend(points, force: true)
        let trace = try #require(harness.pdf.subviews.compactMap { $0 as? PDFScribbleTraceView }.first)
        #expect(!trace.isUserInteractionEnabled)
        let lasso = try #require(trace.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first { $0.lineDashPattern != nil })
        #expect(lasso.lineDashPattern?.count == 2)
        #expect(lasso.lineCap == .round)
        harness.scribble.finish(points)
        for _ in 0..<40 where harness.pdf.subviews.contains(where: { $0 is PDFScribbleTraceView }) {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!harness.pdf.subviews.contains { $0 is PDFScribbleTraceView })
    }

    @Test func pencilScrollsOnlyWhereItCannotTrace() throws {
        let harness = try harness()
        defer { harness.close(); UserDefaults.standard.removeObject(forKey: PDFScribblePreference.key) }
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        func pan() throws -> UIPanGestureRecognizer {
            var view = harness.pdf.documentView?.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            return try #require((view as? UIScrollView)?.panGestureRecognizer)
        }
        let point = harness.pdf.convert(CGPoint(x: 60, y: 510), from: harness.page)
        UserDefaults.standard.set(true, forKey: PDFScribblePreference.key)
        harness.pdf.configureNavigation(at: point)
        let supported = UIDevice.current.userInterfaceIdiom == .pad
        #expect(try pan().allowedTouchTypes.contains(pencil) == !supported)
        harness.reader.drawingEnabled = true
        #expect(!harness.scribble.armed(at: point))
        harness.reader.drawingEnabled = false
        UserDefaults.standard.set(false, forKey: PDFScribblePreference.key)
        #expect(!harness.scribble.armed(at: point))
        harness.pdf.configureNavigation(at: point)
        #expect(try pan().allowedTouchTypes.contains(pencil))
        // A trace holds the page still and lets it go afterwards.
        harness.pdf.setScrollingSuspended(true)
        #expect(try !pan().isEnabled)
        harness.scribble.cancel()
        #expect(try pan().isEnabled)
    }
}
