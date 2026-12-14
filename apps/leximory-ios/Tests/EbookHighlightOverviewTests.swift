import Testing
import PDFKit
import UIKit
import WebKit
@testable import LeximoryCore
@testable import Leximory

@MainActor struct EbookHighlightOverviewTests {
    private static func pdf(_ pages: [String]) throws -> PDFDocument {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 600)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for page in pages {
                context.beginPage()
                (page as NSString).draw(in: bounds.insetBy(dx: 20, dy: 20), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
            }
        }
        return try #require(PDFDocument(data: data))
    }

    @Test func pdfHighlightsDropHyphensThatOnlyWrapAWord() {
        let reader = EbookReaderState(); reader.format = "pdf"
        reader.bookmarks = [EbookBookmark(id: 1, quote: "a well-\nknown exam-\nple", chapter: nil, location: "1")]
        #expect(reader.highlightGroups(language: "en").map(\.passage.text) == ["a well-known example"])
        #expect(reader.highlightGroups(language: "English").map(\.passage.text) == ["a well-known example"])
    }

    @Test func pdfHighlightsJoinWithinASentenceAcrossAPageTurn() throws {
        let document = try Self.pdf(["The river we walked beside every morning was calm.12 Then the garden",
                                     "was quiet at dusk. Night fell."])
        let reader = EbookReaderState(); reader.format = "pdf"
        // Saved out of reading order, the way a reader often highlights.
        reader.bookmarks = [
            EbookBookmark(id: 3, quote: "Then the garden", chapter: nil, location: "1"),
            EbookBookmark(id: 1, quote: "The river", chapter: nil, location: "1"),
            EbookBookmark(id: 4, quote: "was quiet", chapter: nil, location: "2"),
            EbookBookmark(id: 2, quote: "was calm.12", chapter: nil, location: "1"),
            EbookBookmark(id: 5, quote: "Night fell.", chapter: nil, location: "2", color: .pink),
        ]
        reader.highlightOrder = PDFHighlightOrder.entries(reader.bookmarks, in: document)
        #expect(reader.highlightOrder.map(\.id) == [1, 2, 3, 4, 5])
        let groups = reader.highlightGroups(language: "en")
        #expect(groups.map { $0.bookmarks.map(\.id) } == [[1, 2], [3, 4], [5]])
        #expect(groups.map(\.passage.text) == ["The river … was calm.", "Then the garden was quiet", "Night fell."])
    }

    @Test func overviewKeepsHighlightsTheRendererHasNotPlaced() {
        let reader = EbookReaderState(); reader.format = "epub"
        reader.bookmarks = [EbookBookmark(id: 1, quote: "The river", chapter: nil, location: "a"),
                            EbookBookmark(id: 2, quote: "was calm.", chapter: nil, location: "a"),
                            EbookBookmark(id: 3, quote: "The garden", chapter: nil, location: "a")]
        // Highlight 9 was removed after the order was reported: its gap no longer ends at 2.
        reader.highlightOrder = [.init(id: 1, gapBefore: nil), .init(id: 9, gapBefore: " "), .init(id: 2, gapBefore: " ")]
        #expect(reader.highlightGroups(language: "en").map { $0.bookmarks.map(\.id) } == [[1], [2], [3]])
    }

    @Test func epubReaderReportsReadingOrderAndTheTextBetween() async throws {
        let page = try #require(Bundle.main.url(forResource: "ebook-reader", withExtension: "html"))
        let book = try #require(Bundle.main.url(forResource: "reader-fixture", withExtension: "epub"))
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        let probe = HighlightOrderProbe(); config.userContentController.add(probe, name: "reader")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1180), configuration: config)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene); window.frame = web.frame
        window.rootViewController = UIViewController(); window.rootViewController?.view.addSubview(web); window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey(); config.userContentController.removeScriptMessageHandler(forName: "reader") }
        web.navigationDelegate = probe; try await probe.load(web, url: page)
        let rows = try #require(try await web.callAsyncJavaScript("""
            const archive = await JSZip.loadAsync(bytes, {base64:true});
            for (const entry of Object.values(archive.files).filter(e => /one.xhtml$/.test(e.name))) {
              const doc = new DOMParser().parseFromString(await entry.async('string'), 'application/xhtml+xml');
              doc.body.innerHTML = '<p id="a">The river we walked beside <em>every</em> morning was calm.<sup>1</sup></p><p id="b">The garden was quiet.</p>';
              archive.file(entry.name, new XMLSerializer().serializeToString(doc));
            }
            await window.openBook(await archive.generateAsync({type:'base64'}), '', {}, theme, []);
            await painted(); await navigationIdle(); await chapterPainted();
            const contents = rendition.getContents()[0], doc = contents.document;
            const cfi = (id, quote) => {
              const node = doc.getElementById(id).firstChild, start = node.data.indexOf(quote);
              const range = doc.createRange(); range.setStart(node, start); range.setEnd(node, start + quote.length);
              return contents.cfiFromRange(range, bookmarkIgnoreClass);
            };
            const calm = (() => {
              const p = doc.getElementById('a'), last = p.childNodes[2];
              const range = doc.createRange(); range.setStart(last, last.data.indexOf('was')); range.setEnd(last, last.data.length);
              return contents.cfiFromRange(range, bookmarkIgnoreClass);
            })();
            return await window.readerHighlightOrder([
              {id:'4', location:'two.xhtml', quote:'Elsewhere'},
              {id:'3', location:cfi('b', 'The garden'), quote:'The garden'},
              {id:'2', location:calm, quote:'was calm.'},
              {id:'1', location:cfi('a', 'The river'), quote:'The river'},
            ]);
            """, arguments: ["bytes": try Data(contentsOf: book).base64EncodedString(),
                             "theme": ["paper":"#ffffff", "ink":"#192024", "size":"20", "leading":"1.6", "weight":"400", "writing":"horizontal-tb"]],
            in: nil, contentWorld: .page) as? [[String: Any]])
        #expect(rows.map { $0["id"] as? String } == ["1", "2", "3"])
        #expect(rows.map { $0["gap"] as? String } == [nil, " we walked beside every morning ", "1\n\n"])
    }
}

@MainActor private final class HighlightOrderProbe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private var loaded: CheckedContinuation<Void, any Error>?
    func load(_ web: WKWebView, url: URL) async throws {
        try await withCheckedThrowingContinuation { loaded = $0; web.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded?.resume(); loaded = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { loaded?.resume(throwing: error); loaded = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { loaded?.resume(throwing: error); loaded = nil }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {}
}
