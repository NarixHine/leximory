import Testing
import UIKit
import SwiftUI
import WebKit
import LeximoryCore
@testable import Leximory

@Suite struct ScribbleGeometryTests {
    typealias Geometry = ScribbleGeometry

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

    @Test func wordsTheTraceTouchesAreTakenWhole() {
        let text = "The quick brown fox jumps"
        let glyphs = Self.line(text)
        // A hurried loop round "brown" whose right side runs through the "f" of "fox".
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 100, y: 100, width: 62, height: 14), margin: 2)) == "brown fox")
        // Its left side clips the "k" of "quick".
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 88, y: 100, width: 62, height: 14), margin: 2)) == "quick brown")
        // A strike through the first two letters, or one that runs on into the next word.
        #expect(Self.quote(text, glyphs, (0...4).map { CGPoint(x: 101 + CGFloat($0) * 3.5, y: 107) }) == "brown")
        #expect(Self.quote(text, glyphs, (0...13).map { CGPoint(x: 102 + CGFloat($0) * 5, y: 107) }) == "brown fox")
    }

    @Test func aLoopBrushingTheNextLineLeavesItOut() {
        let text = "first line here\nsecond line here"
        let first = Self.line("first line here", y: 100)
        let second = Self.line("second line here", y: 82).map { Geometry.Glyph(index: $0.index + 16, bounds: $0.bounds) }
        // Round "line" on the first line, sagging through the middle of the second line beneath it.
        let loop = Self.ellipse(around: CGRect(x: 60, y: 92, width: 40, height: 24), margin: 2)
        #expect(Self.quote(text, first + second, loop) == "line")
        // Vertical writing: round two characters of one column, bulging into the next column's ink.
        let japanese = "東京の庭で本を読む"
        let column = (0..<5).map { Geometry.Glyph(index: $0, bounds: CGRect(x: 200, y: 200 - CGFloat($0) * 20, width: 20, height: 20)) }
        let next = (0..<4).map { Geometry.Glyph(index: $0 + 5, bounds: CGRect(x: 175, y: 200 - CGFloat($0) * 20, width: 20, height: 20)) }
        let around = Self.ellipse(around: CGRect(x: 192, y: 140, width: 28, height: 40), margin: 2)
        #expect(Self.quote(japanese, column + next, around) == "の庭")
    }

    @Test func theLineAboveStaysOutOfTheTrace() {
        // Lines set solid, as TextKit and WebKit measure them: each box runs from ascender to descender.
        let text = "alpha beta gamma\nquick brown fox"
        let above = Self.line("alpha beta gamma", y: 114)
        let target = Self.line("quick brown fox", y: 100).map { Geometry.Glyph(index: $0.index + 17, bounds: $0.bounds) }
        let glyphs = above + target
        // A roomy loop round "brown" that rises halfway up the line above.
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 60, y: 100, width: 50, height: 14), margin: 7)) == "brown")
        // Two lines taken on purpose, and a loop round the line above alone.
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 60, y: 100, width: 50, height: 28), margin: 4)) == "beta gamma\nquick brown")
        #expect(Self.quote(text, glyphs, Self.ellipse(around: CGRect(x: 60, y: 114, width: 40, height: 14), margin: 7)) == "beta")
        // A strike across the top of "brown", which is also just beneath "beta".
        #expect(Self.quote(text, glyphs, (0...8).map { CGPoint(x: 62 + CGFloat($0) * 5, y: 110) }) == "brown")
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

    @Test func uiKitSpaceReadsTheSameAsPageSpace() {
        // The same line drawn with y growing downward: underlining sits below, at a larger y.
        let text = "The quick brown fox jumps"
        let glyphs = Self.line(text, y: 100)
        let underline = (0...20).map { CGPoint(x: 40 + CGFloat($0) * 5.5, y: 117) }
        let range = Geometry.capture(text: text as NSString, glyphs: glyphs, trace: underline, yDown: true)
        #expect(range.map { (text as NSString).substring(with: $0) } == "quick brown")
        // Above the line instead reads nothing: underlining is never confused with overlining.
        let above = (0...20).map { CGPoint(x: 40 + CGFloat($0) * 5.5, y: 95) }
        #expect(Geometry.capture(text: text as NSString, glyphs: glyphs, trace: above, yDown: true) == nil)
    }

    @Test func markLinesFollowTheTextAcrossAndDown() {
        // Two wrapped lines of horizontal text become two boxes.
        let first = Self.line("quick brown", y: 100), second = Self.line("fox", y: 120).map {
            Geometry.Glyph(index: $0.index + 12, bounds: $0.bounds)
        }
        let rects = Geometry.lineRects(first + second, in: NSRange(location: 6, length: 9))
        #expect(rects == [CGRect(x: 60, y: 100, width: 50, height: 14), CGRect(x: 0, y: 120, width: 30, height: 14)])
        // Vertical writing: two columns, read top to bottom, then right to left.
        let column = (0..<3).map { Geometry.Glyph(index: $0, bounds: CGRect(x: 200, y: CGFloat($0) * 20, width: 20, height: 20)) }
        let next = (0..<2).map { Geometry.Glyph(index: $0 + 3, bounds: CGRect(x: 170, y: CGFloat($0) * 20, width: 20, height: 20)) }
        #expect(Geometry.lineRects(column + next, in: NSRange(location: 0, length: 5))
                == [CGRect(x: 200, y: 0, width: 20, height: 60), CGRect(x: 170, y: 0, width: 20, height: 40)])
        // A narrow letter that starts the next line is not a column.
        let wide = Self.line("brown", y: 100), narrow = [Geometry.Glyph(index: 6, bounds: CGRect(x: 0, y: 120, width: 4, height: 14))]
        #expect(Geometry.lineRects(wide + narrow, in: NSRange(location: 0, length: 7)).count == 2)
    }
}

/// Traces in a running surface: points go through the lookup as the Pencil gesture would send them.
@MainActor enum ScribbleDriver {
    static func trace(_ points: [CGPoint], with scribble: ScribbleLookup) -> Bool {
        scribble.begin(points)
        for count in stride(from: 4, through: points.count, by: 4) { scribble.extend(Array(points.prefix(count)), force: true) }
        return scribble.finish(points)
    }

    static func markCount(in layer: CALayer?) -> Int {
        layer?.sublayers?.filter { ($0 as? CAShapeLayer)?.zPosition == 1 && $0.opacity > 0 }.count ?? 0
    }

    static func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(30)) }
    }
}

@Suite(.serialized) @MainActor struct TextScribbleLookupTests {
    private final class Defines { var selections: [ReadingSelection] = [] }

    @MainActor private struct Harness {
        let view: RubyTextView
        let scribble: TextScribbleLookup
        let defines: Defines
        let close: () -> Void

        /// A visible Latin word of at least six letters, and a loop around it in content coordinates.
        func word() throws -> (text: String, loop: [CGPoint]) {
            let string = view.textStorage.string as NSString
            var words: [(String, NSRange)] = []
            string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byWords) { word, range, _, _ in
                guard let word, word.count >= 6, word.allSatisfy(\.isLetter), word.unicodeScalars.allSatisfy({ $0.isASCII }) else { return }
                words.append((word, range))
            }
            for (word, range) in words {
                let box = view.scribbleGlyphs(in: range).reduce(CGRect.null) { $0.union($1.bounds) }
                guard !box.isNull, view.bounds.insetBy(dx: 0, dy: 40).contains(box) else { continue }
                return (word, ScribbleGeometryTests.ellipse(around: box, margin: 5))
            }
            Issue.record("No visible word to trace"); throw CancellationError()
        }
    }

    private func harness(readOnly: Bool = false) async throws -> Harness {
        UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key)
        let document = try FixtureArticle.samples[0].document()
        let defines = Defines()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 820, height: 1000)
        let host = UIHostingControllerForTests(document: document, readOnly: readOnly) { defines.selections.append($0) }
        window.rootViewController = host.controller
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(300))
        host.controller.view.layoutIfNeeded()
        func reader(in view: UIView) -> RubyTextView? { (view as? RubyTextView) ?? view.subviews.lazy.compactMap { reader(in: $0) }.first }
        let view = try #require(reader(in: host.controller.view))
        let scribble = try #require(view.scribble)
        return Harness(view: view, scribble: scribble, defines: defines) {
            ReadingGlassMenu.dismiss(from: view)
            window.isHidden = true; window.rootViewController = nil; previous?.makeKey()
        }
    }

    @Test func circlingAWordLooksItUpInItsArticle() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        let harness = try await harness()
        defer { harness.close() }
        let word = try harness.word()
        #expect(ScribbleDriver.trace(word.loop, with: harness.scribble))
        let selection = try #require(harness.defines.selections.last)
        #expect(selection.text == word.text)
        #expect(harness.view.selectedRange.length == 0)
        // The word stays marked while 猫忆查 explains it, then lets go.
        #expect(ScribbleDriver.markCount(in: harness.view.layer) == 1)
        harness.scribble.endLookup()
        try await Task.sleep(for: .milliseconds(400))
        #expect(ScribbleDriver.markCount(in: harness.view.layer) == 0)
    }

    @Test func offlineTheTracedWordsGetTheSelectionMenu() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        let harness = try await harness(readOnly: true)
        defer { harness.close() }
        #expect(ScribbleDriver.trace(try harness.word().loop, with: harness.scribble))
        #expect(harness.defines.selections.isEmpty)
        let window = try #require(harness.view.window)
        func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
        try await ScribbleDriver.waitUntil { descendants(window).contains { $0 is ReadingGlassMenu } }
        let titles = descendants(window).compactMap { ($0 as? UIButton)?.accessibilityLabel }
        #expect(titles.contains("辞典") && titles.contains("复制"))
        #expect(!titles.contains(ReadingSelectionMenu.lookupTitle))
    }


    @Test func nativeSelectionOutranksTheTrace() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        let harness = try await harness()
        defer { harness.close(); UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key) }
        let scribble = harness.scribble
        let recognizers = harness.view.gestureRecognizers ?? []
        func kind(_ name: String) throws -> UIGestureRecognizer {
            try #require(recognizers.first { String(describing: type(of: $0)).contains(name) }, "\(name)")
        }
        // The loupe, drag-to-select and the selection's handles take the stroke from the trace.
        #expect(scribble.yields(to: try kind("Loupe")))
        #expect(scribble.yields(to: try kind("TextRefinementPan")))
        #expect(scribble.yields(to: try kind("TextRangeAdjustment")))
        // Scrolling waits on the trace instead, and touch-down highlights are no selection.
        #expect(!scribble.yields(to: harness.view.panGestureRecognizer))
        #expect(!scribble.yields(to: try kind("AnnotationTap")))
        let highlight = UILongPressGestureRecognizer(); highlight.minimumPressDuration = 0
        #expect(!scribble.yields(to: highlight))
        #expect(!scribble.yields(to: scribble.recognizer))
    }

    @Test func thePencilScrollsAndTraces() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        let harness = try await harness()
        defer { harness.close(); UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key) }
        // The Pencil keeps scrolling the article; its scroll waits to see whether a stroke traces.
        let pan = harness.view.panGestureRecognizer
        #expect(pan.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.pencil.rawValue)))
        #expect(harness.scribble.gestureRecognizer(harness.scribble.recognizer, shouldBeRequiredToFailBy: pan))
        #expect(!harness.scribble.gestureRecognizer(harness.scribble.recognizer, shouldBeRequiredToFailBy: UITapGestureRecognizer()))
        #expect(harness.scribble.navigationContext() == PencilIntent.Context())
        // A loop starts beside its words; past the end of the article there is nothing to trace.
        #expect(harness.scribble.allowsTrace(at: try #require(try harness.word().loop.first)))
        #expect(!harness.scribble.allowsTrace(at: CGPoint(x: 40, y: harness.view.contentSize.height + 200)))
        // A trace holds the article still, and a margin finds nothing and leaves it as it was.
        let margin = ScribbleGeometryTests.ellipse(around: CGRect(x: 2, y: harness.view.bounds.maxY - 30, width: 12, height: 12), margin: 2)
        harness.scribble.begin(margin)
        #expect(!harness.view.panGestureRecognizer.isEnabled)
        #expect(!harness.scribble.finish(margin))
        #expect(harness.view.panGestureRecognizer.isEnabled)
        #expect(harness.defines.selections.isEmpty)
    }
}

/// The article reader hosted as the app hosts it.
@MainActor private struct UIHostingControllerForTests {
    let controller: UIViewController
    init(document: ReadingDocument, readOnly: Bool, onDefine: @escaping (ReadingSelection) -> Void) {
        controller = UIHostingController(rootView: ReadingTextView(document: document, textID: TextID(rawValue: "scribble"),
            jumpToEnd: false, readOnly: readOnly, onDefine: { selection, _, _ in onDefine(selection) }))
    }
}

@Suite(.serialized) @MainActor struct WebScribbleLookupTests {
    private final class Navigation: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var finished = false
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {}
    }

    /// Where the page draws `word`, in the web view's coordinates. `script` returns the word's
    /// document rect.
    private func loop(in web: WKWebView, script: String, word: String, world: WKContentWorld) async throws -> [CGPoint] {
        var box = CGRect.null
        // Words may sit in different elements, as "<em>river</em> winds" does.
        for part in word.split(separator: " ").map(String.init) {
            // A loaded page may not have laid out yet on a busy simulator.
            var found: [String: Double]?
            for _ in 0..<40 where found == nil {
                found = try await web.callAsyncJavaScript(script, arguments: ["word": part], in: nil, contentWorld: world) as? [String: Double]
                if found == nil { try await Task.sleep(for: .milliseconds(100)) }
            }
            let value = try #require(found)
            let zoom = web.scrollView.zoomScale
            let content = CGRect(x: value["x", default: 0] * zoom, y: value["y", default: 0] * zoom,
                                 width: value["width", default: 0] * zoom, height: value["height", default: 0] * zoom)
            box = box.union(web.scrollView.convert(content, to: web))
        }
        return ScribbleGeometryTests.ellipse(around: box, margin: 5)
    }

    private static let findInPage = """
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          const at = node.data.indexOf(word);
          if (at < 0) continue;
          const range = document.createRange(); range.setStart(node, at); range.setEnd(node, at + word.length);
          const r = range.getBoundingClientRect();
          if (r.bottom < 0 || r.top > innerHeight) continue;
          return {x: r.x + scrollX, y: r.y + scrollY, width: r.width, height: r.height};
        }
        return null;
        """

    @Test func aWebpagesOwnSelectionOutranksTheTrace() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        let configuration = WKWebViewConfiguration(); configuration.websiteDataStore = .nonPersistent()
        let web = BrowserWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000), configuration: configuration)
        let navigation = Navigation(); web.navigationDelegate = navigation
        let scribble = WebScribbleLookup.webpage(web)
        web.scribble = scribble
        let host = try WebViewTestHost(web)
        defer { scribble.tearDown(); host.close() }
        web.loadHTMLString("<p>The quiet river winds.</p>", baseURL: URL(string: "https://example.com/notes"))
        try await WebViewTestHost.waitUntil { navigation.finished }
        func all(_ view: UIView) -> [UIGestureRecognizer] { (view.gestureRecognizers ?? []) + view.subviews.flatMap(all) }
        let recognizers = all(web)
        func kind(_ name: String) throws -> UIGestureRecognizer {
            try #require(recognizers.first { String(describing: type(of: $0)) == name }, "\(name)")
        }
        #expect(scribble.yields(to: try kind("UIVariableDelayLoupeGesture")))
        #expect(scribble.yields(to: try kind("UITextRefinementPanGestureRecognizer")))
        // WebKit tracks every touch for the page's scripts; that is no selection.
        #expect(!scribble.yields(to: try kind("WKTouchEventsGestureRecognizer")))
        #expect(!scribble.yields(to: web.scrollView.panGestureRecognizer))
    }

    @Test(arguments: [false, true])
    func circlingWordsOnAWebpageLooksThemUp(scrolled: Bool) async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key)
        let configuration = WKWebViewConfiguration(); configuration.websiteDataStore = .nonPersistent()
        let web = BrowserWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000), configuration: configuration)
        let navigation = Navigation(); web.navigationDelegate = navigation
        let scribble = WebScribbleLookup.webpage(web)
        web.scribble = scribble
        var looked: [BrowserSelection] = []
        web.lookup = { looked.append($0); return true }
        let host = try WebViewTestHost(web)
        defer { scribble.tearDown(); host.close() }
        let filler = String(repeating: "<p>Filler paragraph to scroll past.</p>", count: scrolled ? 80 : 0)
        web.loadHTMLString("""
            <meta name="viewport" content="width=device-width"><body style="font:20px Georgia;margin:24px">\(filler)
            <p>The quiet <em>river</em> winds through the old garden.</p><p>我们今天学习语块的用法。</p></body>
            """, baseURL: URL(string: "https://example.com/notes"))
        try await WebViewTestHost.waitUntil { navigation.finished }
        // Let the page settle on its initial zoom, which would rightly release a mark drawn before it.
        try await Task.sleep(for: .milliseconds(500))
        if scrolled {
            _ = try await web.callAsyncJavaScript("document.querySelector('em').scrollIntoView({block:'center'}); await new Promise(r => requestAnimationFrame(r));", arguments: [:], in: nil, contentWorld: .page)
            try await Task.sleep(for: .milliseconds(200))
        }
        for (word, expected) in [("river winds", "river winds"), ("语块", "语块")] {
            let count = looked.count
            ScribbleDriver.trace(try await loop(in: web, script: Self.findInPage, word: word, world: BrowserWebView.world), with: scribble)
            try await ScribbleDriver.waitUntil { looked.count > count }
            let selection = try #require(looked.last)
            #expect(selection.quote == expected)
            #expect(selection.context.contains(expected))
            #expect(selection.url == "https://example.com/notes")
            #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 1, "zoom \(web.scrollView.zoomScale)")
            scribble.endLookup()
        }
        // Navigating away takes the mark with it.
        ScribbleDriver.trace(try await loop(in: web, script: Self.findInPage, word: "garden", world: BrowserWebView.world), with: scribble)
        try await ScribbleDriver.waitUntil { looked.last?.quote == "garden" }
        web.invalidateSelection()
        try await Task.sleep(for: .milliseconds(400))
        #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 0)
    }

    /// A trace that strays from a paragraph into a block beside it, such as a sidebar that is far
    /// away in the document, keeps to the paragraph instead of taking everything in between.
    @Test func aTraceKeepsToTheBlockItCoversMost() {
        let text = "alpha beta" + WebScribbleLookup.blockSeparator + "gamma" as NSString
        var glyphs: [ScribbleGeometry.Glyph] = []
        for index in 0..<text.length where ![" ", WebScribbleLookup.blockSeparator].contains(text.substring(with: NSRange(location: index, length: 1))) {
            glyphs.append(.init(index: index, bounds: CGRect(x: CGFloat(index) * 10, y: 0, width: 10, height: 20)))
        }
        // Round "beta", reaching into the "g" of "gamma" drawn right after it.
        let trace = [CGPoint(x: 55, y: -5), CGPoint(x: 116, y: -5), CGPoint(x: 116, y: 25), CGPoint(x: 55, y: 25), CGPoint(x: 55, y: -4)]
        let unconfined = ScribbleGeometry.capture(text: text, glyphs: glyphs, trace: trace, yDown: true)
        #expect(unconfined.map(text.substring(with:))?.contains("g") == true)
        let range = WebScribbleLookup.capture(text: text, glyphs: glyphs, trace: trace)
        #expect(range.map(text.substring(with:)) == "beta")
        #expect(WebScribbleLookup.blocks(in: text, overlapping: NSRange(location: 6, length: 7)) == [NSRange(location: 0, length: 10), NSRange(location: 11, length: 5)])
    }

    /// Text that takes up room but is never drawn, or that lies beneath something opaque, is not
    /// there to trace: closed menus, faded tooltips, clipped screen-reader labels, covered text.
    @Test func onlyTheTextAPageDrawsCanBeTraced() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key)
        let configuration = WKWebViewConfiguration(); configuration.websiteDataStore = .nonPersistent()
        let web = BrowserWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000), configuration: configuration)
        let navigation = Navigation(); web.navigationDelegate = navigation
        let scribble = WebScribbleLookup.webpage(web)
        web.scribble = scribble
        var looked: [BrowserSelection] = []
        web.lookup = { looked.append($0); return true }
        let host = try WebViewTestHost(web)
        defer { scribble.tearDown(); host.close() }
        let over = "position:absolute;top:150px;left:24px;margin:0;padding:0;font:20px Georgia;z-index:2"
        web.loadHTMLString("""
            <meta name="viewport" content="width=device-width"><body style="font:20px Georgia;margin:24px">
            <nav><ul style="\(over);visibility:hidden;list-style:none"><li>Hidden menu entry</li></ul>
            <div style="\(over);opacity:0">Faded tooltip words</div>
            <span style="\(over);width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)">Screen reader label here</span>
            <div style="\(over);z-index:0">Covered sentence lies beneath</div></nav>
            <div style="height:126px"></div>
            <p style="position:relative;z-index:1;margin:0;background:#fff">The quiet river winds through the old garden.<a href="#" style="position:absolute;inset:0"></a></p>
            </body>
            """, baseURL: URL(string: "https://example.com/menu"))
        try await WebViewTestHost.waitUntil { navigation.finished }
        try await Task.sleep(for: .milliseconds(500))
        let source = try #require(WebScribbleLookup.scribbleSource)
        let measured = try await web.callAsyncJavaScript("if (!globalThis.leximoryScribble) { \(source) }\nreturn leximoryScribble.webpageSnapshot().text;",
            arguments: [:], in: nil, contentWorld: BrowserWebView.world) as? String
        let text = try #require(measured)
        #expect(text.contains("The quiet river winds"))
        for hidden in ["Hidden", "Faded", "Screen", "Covered"] { #expect(!text.contains(hidden), "\(hidden) was measured") }
        ScribbleDriver.trace(try await loop(in: web, script: Self.findInPage, word: "quiet river", world: BrowserWebView.world), with: scribble)
        try await ScribbleDriver.waitUntil { !looked.isEmpty }
        #expect(looked.last?.quote == "quiet river")
        #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 1)
    }

    /// Circling one word of a separated expression looks up the whole expression and marks its
    /// other part beside the traced word; closing the lookup releases both.
    @Test func circlingPartOfASeparatedExpressionLooksUpTheExpression() async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key)
        BrowserSemanticSelection.shared.purge()
        let configuration = WKWebViewConfiguration(); configuration.websiteDataStore = .nonPersistent()
        let web = BrowserWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000), configuration: configuration)
        let navigation = Navigation(); web.navigationDelegate = navigation
        let scribble = WebScribbleLookup.webpage(web)
        web.scribble = scribble
        var looked: [BrowserSelection] = []
        web.lookup = { looked.append($0); return true }
        let host = try WebViewTestHost(web)
        defer { scribble.tearDown(); host.close() }
        web.loadHTMLString("""
            <meta name="viewport" content="width=device-width"><body style="font:20px Georgia;margin:24px">
            <p>The court ruled further intervention out on Monday.</p></body>
            """, baseURL: URL(string: "https://example.com/news"))
        try await WebViewTestHost.waitUntil { navigation.finished }
        try await Task.sleep(for: .milliseconds(500))
        ScribbleDriver.trace(try await loop(in: web, script: Self.findInPage, word: "ruled", world: BrowserWebView.world), with: scribble)
        try await ScribbleDriver.waitUntil { !looked.isEmpty && web.expressionMark.isShowing }
        let selection = try #require(looked.last)
        #expect(selection.quote == "ruled")
        #expect(selection.modality == .pencil)
        #expect(selection.lookupText == "ruled … out")
        #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 2)
        scribble.endLookup(); web.expressionMark.clear()
        try await Task.sleep(for: .milliseconds(400))
        #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 0)
    }

    @Test(arguments: [false, true])
    func circlingWordsInAnEPUBLooksThemUp(japanese: Bool) async throws {
        try #require(ScribbleLookupPreference.isSupported, "Apple Pencil pairs only with iPad.")
        UserDefaults.standard.removeObject(forKey: ScribbleLookupPreference.key)
        let page = try #require(Bundle.main.url(forResource: "ebook-reader", withExtension: "html"))
        let fixture = try #require(Bundle.main.url(forResource: "reader-fixture", withExtension: "epub"))
        let configuration = WKWebViewConfiguration(); configuration.websiteDataStore = .nonPersistent()
        let navigation = Navigation(); configuration.userContentController.add(navigation, name: "reader")
        let web = LearningWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000), configuration: configuration)
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = navigation
        let reader = EbookReaderState()
        reader.format = "epub"; reader.ready = true
        web.reader = reader
        let scribble = WebScribbleLookup.ebook(web: web, reader: reader)
        web.scribble = scribble
        let host = try WebViewTestHost(web)
        defer { scribble.tearDown(); host.close(); configuration.userContentController.removeScriptMessageHandler(forName: "reader") }
        web.loadFileURL(page, allowingReadAccessTo: Bundle.main.bundleURL)
        try await WebViewTestHost.waitUntil { navigation.finished }
        let theme = ["paper": "#ffffff", "ink": "#192024", "size": "20", "leading": "1.6", "weight": "400", "writing": japanese ? "vertical-rl" : "horizontal-tb"]
        _ = try await web.callAsyncJavaScript("""
            const zip = await JSZip.loadAsync(fixture, {base64:true});
            const doc = new DOMParser().parseFromString(await zip.file('OEBPS/one.xhtml').async('string'), 'application/xhtml+xml');
            doc.body.innerHTML = '<p>' + (japanese ? '東京の庭で本を読み、長い物語の続きを楽しむ。' : 'The river winds through the garden while a reader enjoys a long story. ').repeat(40) + '</p>';
            zip.file('OEBPS/one.xhtml', new XMLSerializer().serializeToString(doc));
            await openBook(await zip.generateAsync({type:'base64'}), '', {}, theme, []); await painted(); await navigationIdle();
            """, arguments: ["fixture": try Data(contentsOf: fixture).base64EncodedString(), "japanese": japanese, "theme": theme], in: nil, contentWorld: .page)
        let word = japanese ? "物語" : "garden"
        let find = """
            const viewport = rendition.manager.container.getBoundingClientRect();
            for (const view of rendition.manager.visible()) {
              const doc = view.contents.document, frame = view.iframe.getBoundingClientRect();
              const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT);
              for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                for (let at = node.data.indexOf(word); at >= 0; at = node.data.indexOf(word, at + 1)) {
                  const range = doc.createRange(); range.setStart(node, at); range.setEnd(node, at + word.length);
                  const r = range.getBoundingClientRect(), x = r.x + frame.x, y = r.y + frame.y;
                  if (x < viewport.left + 20 || x + r.width > viewport.right - 20 || y < viewport.top + 20 || y + r.height > viewport.bottom - 20) continue;
                  return {x, y, width: r.width, height: r.height};
                }
              }
            }
            return null;
            """
        ScribbleDriver.trace(try await loop(in: web, script: find, word: word, world: .page), with: scribble)
        try await ScribbleDriver.waitUntil { reader.selectionAction != nil }
        let action = try #require(reader.selectionAction)
        guard case .define = action.kind else { Issue.record("Expected 猫忆查"); return }
        #expect(action.selection.quote == word)
        #expect(action.selection.location?.hasPrefix("epubcfi(") == true)
        let context = action.selection.context as NSString
        #expect(context.substring(with: NSRange(location: action.selection.offset, length: (word as NSString).length)) == word)
        #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 1)
        // Turning the page lets the mark go.
        scribble.pageMoved()
        try await Task.sleep(for: .milliseconds(400))
        #expect(ScribbleDriver.markCount(in: web.scrollView.layer) == 0)
    }
}
