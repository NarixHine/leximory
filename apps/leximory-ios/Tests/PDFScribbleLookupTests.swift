import Testing
import UIKit
import PDFKit
@testable import Leximory

@Suite struct PDFPageFilterTests {
    @Test func compensationRoundTripsThroughTheDarkPageFilter() {
        // What the trace's paw paints in dark appearance: the 猫忆查 surface, its glyph and paper.
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let colors: [UIColor] = [UIColor(red: 67 / 255, green: 73 / 255, blue: 67 / 255, alpha: 1), .white,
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
            return ScribbleGeometryTests.ellipse(around: bounds, margin: margin)
        }
    }

    private func harness(readOnly: Bool = false, wrapped: Bool = false) throws -> Harness {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { context in
            context.beginPage()
            for (y, line) in [(240, "This is an exam-"), (265, "ple of wrapping.")] where wrapped {
                (line as NSString).draw(at: CGPoint(x: 30, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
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

    @Test(arguments: ["exam", "ple"]) func eitherEndOfAWrappedWord(_ fragment: String) throws {
        let harness = try harness(wrapped: true)
        defer { harness.close() }
        let points = try harness.loop(around: fragment)
        let capture = try #require(harness.scribble.capture(points))
        #expect(capture.rects.count == 2)
        #expect(trace(points, with: harness.scribble))
        let selection = try #require(harness.reader.selectionAction?.selection)
        #expect(selection.quote == "example")
        #expect(selection.context.contains("an example of"))
        #expect((selection.context as NSString).substring(with: NSRange(location: selection.offset, length: 7)) == "example")
    }

    @Test(arguments: ["well-\nknown", "well-known", "well\nknown", "well-\n\nknown", "anti-\nAmerican"])
    func leavesSeparateWordsAlone(_ text: String) {
        #expect(PDFScribbleLookup.wrappedWord(at: NSRange(location: 0, length: 4), in: text as NSString, language: "English") == nil)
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
        // The mark fades out; under load that can run past its nominal duration.
        for _ in 0..<40 where harness.markCount != 0 { try await Task.sleep(for: .milliseconds(50)) }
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
        let margin = ScribbleGeometryTests.ellipse(around: CGRect(x: 120, y: 420, width: 80, height: 40))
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
        let trace = try #require(harness.pdf.subviews.compactMap { $0 as? ScribbleTraceView }.first)
        #expect(!trace.isUserInteractionEnabled)
        let lasso = try #require(trace.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first { $0.lineDashPattern != nil })
        #expect(lasso.lineDashPattern?.count == 2)
        #expect(lasso.lineCap == .round)
        harness.scribble.finish(points)
        for _ in 0..<40 where harness.pdf.subviews.contains(where: { $0 is ScribbleTraceView }) {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!harness.pdf.subviews.contains { $0 is ScribbleTraceView })
    }


    @Test func pencilScrollsWhereverItTraces() throws {
        let harness = try harness()
        defer { harness.close(); UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key) }
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        func pan() throws -> UIPanGestureRecognizer {
            var view = harness.pdf.documentView?.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            return try #require((view as? UIScrollView)?.panGestureRecognizer)
        }
        let point = harness.pdf.convert(CGPoint(x: 60, y: 510), from: harness.page)
        UserDefaults.standard.set(true, forKey: ScribbleLookupPreference.key)
        harness.pdf.configureNavigation(at: point)
        // The Pencil still scrolls the pages; their scroll waits to see whether a stroke traces.
        #expect(try pan().allowedTouchTypes.contains(pencil))
        #expect(harness.scribble.gestureRecognizer(harness.scribble.recognizer, shouldBeRequiredToFailBy: try pan()))
        // A stroke starting in the margin, or between pages, has nothing to trace and scrolls at once.
        #expect(harness.scribble.allowsTrace(at: point))
        #expect(!harness.scribble.allowsTrace(at: harness.pdf.convert(CGPoint(x: 200, y: 250), from: harness.page)))
        #expect(!harness.scribble.allowsTrace(at: harness.pdf.convert(CGPoint(x: 200, y: 900), from: harness.page)))
        harness.reader.drawingEnabled = true
        #expect(!harness.scribble.armed(at: point))
        harness.reader.drawingEnabled = false
        UserDefaults.standard.set(false, forKey: ScribbleLookupPreference.key)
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
