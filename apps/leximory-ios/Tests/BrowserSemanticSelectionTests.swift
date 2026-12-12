import Foundation
import Testing
import WebKit
import Network
import LeximoryCore
import LeximorySemantics
@testable import Leximory

/// 猫忆查 reads a selected word together with the expression it belongs to, on real webpages.
@MainActor @Suite(.serialized) struct BrowserSemanticSelectionTests {
    private final class Loader: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, any Error>?
        func load(_ web: WKWebView, html: String) async throws {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                web.loadHTMLString(html, baseURL: URL(string: "https://news.example/story"))
            }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { continuation?.resume(); continuation = nil }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
    }

    /// A page shown in a window, ready for selections.
    private func page(_ body: String) async throws -> (BrowserWebView, WebViewTestHost, Loader) {
        BrowserSemanticSelection.shared.purge()
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        let web = BrowserWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
        let loader = Loader(); web.navigationDelegate = loader
        let host = try WebViewTestHost(web)
        try await loader.load(web, html: "<html><head><meta name='viewport' content='width=device-width'></head><body style='font: 18px sans-serif'>\(body)</body></html>")
        return (web, host, loader)
    }

    private func select(_ id: String, in web: BrowserWebView) async throws -> BrowserSelection {
        _ = try await web.callAsyncJavaScript("""
            const range = document.createRange(); range.selectNodeContents(document.getElementById(id));
            const selection = getSelection(); selection.removeAllRanges(); selection.addRange(range);
            """, arguments: ["id": id], in: nil, contentWorld: .page)
        let value = try await web.callAsyncJavaScript(BrowserWebView.selectionScript, arguments: [:], in: nil, contentWorld: BrowserWebView.world)
        return try JSONDecoder().decode(BrowserSelection.self, from: JSONSerialization.data(withJSONObject: #require(value)))
    }

    private func pageSelection(_ web: BrowserWebView) async throws -> String? {
        try await web.callAsyncJavaScript("return getSelection().toString()", arguments: [:], in: nil, contentWorld: .page) as? String
    }

    @Test func fingerSelectionOpensTheSeparatedExpressionAndMarksItsOtherPart() async throws {
        let (web, host, loader) = try await page("<p>🌍 They <b id='word'>ruled</b> further intervention <em>out</em> on Monday.</p>")
        defer { host.close(); _ = loader }
        var opened: [BrowserSelection] = []
        web.lookup = { opened.append($0); return true }
        let selection = try await select("word", in: web)
        #expect(await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange))
        let looked = try #require(opened.first)
        let semantic = try #require(looked.semantic)
        let context = looked.context as NSString
        #expect(semantic.components.map { context.substring(with: $0) } == ["ruled", "out"])
        #expect(semantic.canonicalForm == "rule out")
        #expect(looked.lookupText == "ruled … out")
        // Every other action keeps the learner's own selection.
        #expect(looked.quote == "ruled")
        #expect(looked.offset == selection.offset)
        #expect(try await pageSelection(web) == "ruled")
        // The dashed outline hugs "out", in the page's own coordinates at its zoom.
        let box = try #require(try await web.callAsyncJavaScript(
            "const r = document.querySelector('em').getBoundingClientRect(); return [r.x + scrollX, r.y + scrollY, r.width, r.height];",
            arguments: [:], in: nil, contentWorld: .page) as? [Double])
        let zoom = web.scrollView.zoomScale
        let word = CGRect(x: box[0] * zoom, y: box[1] * zoom, width: box[2] * zoom, height: box[3] * zoom)
        let mark = try #require(web.expressionMark.bounds)
        #expect(abs(mark.midX - word.midX) < 1 && abs(mark.midY - word.midY) < 1)
        #expect(mark.width > word.width && mark.width < word.width + 8)
        web.invalidateSelection()
        #expect(!web.expressionMark.isShowing)
    }

    @Test func lookingUpTheSameWordAgainSoonAfterReadsItLiterally() async throws {
        let (web, host, loader) = try await page("<p>They <b id='word'>ruled</b> further intervention out.</p>")
        defer { host.close(); _ = loader }
        var opened: [BrowserSelection] = []
        web.lookup = { opened.append($0); return true }
        let selection = try await select("word", in: web)
        _ = await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange)
        _ = await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange)
        _ = await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange)
        #expect(opened.map { $0.semantic != nil } == [true, false, true])
        #expect(opened[1].lookupText == "ruled")
    }

    @Test(arguments: [
        ("<p>They ruled <b id='word'>further</b> intervention out.</p>", "an intervening word"),
        ("<p>He looked <b id='word'>up</b> at the stars.</p>", "a particle alone"),
        ("<p>Ils <b id='word'>ruled</b> la question out du tout, disait le journal français ce matin.</p>", "a non-English page"),
        ("<p><b id='word'>They ruled further intervention out</b>.</p>", "a whole phrase"),
    ])
    func selectionsThatAreNotPartOfAnExpressionStayAsSelected(body: String, reason: String) async throws {
        let (web, host, loader) = try await page(body)
        defer { host.close(); _ = loader }
        var opened: [BrowserSelection] = []
        web.lookup = { opened.append($0); return true }
        let selection = try await select("word", in: web)
        #expect(await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange), "\(reason)")
        #expect(opened.first?.semantic == nil, "\(reason)")
        #expect(opened.first?.lookupText == selection.quote, "\(reason)")
        #expect(!web.expressionMark.isShowing, "\(reason)")
    }

    @Test func contiguousExpressionsNeedNoMarkBeyondTheSelection() async throws {
        let (web, host, loader) = try await page("<p>The meeting will <b id='word'>take place</b> tomorrow.</p>")
        defer { host.close(); _ = loader }
        var opened: [BrowserSelection] = []
        web.lookup = { opened.append($0); return true }
        let selection = try await select("word", in: web)
        _ = await web.lookUp(selection, modality: .pencil, range: BrowserWebView.selectedRange)
        // The selection already is the whole expression: nothing to infer, nothing to mark.
        #expect(opened.first.map { $0.semantic == nil || $0.semantic?.inferredComponents.isEmpty == true } == true)
        #expect(!web.expressionMark.isShowing)
    }

    @Test func aPageThatRefusesTheLookupGetsNoMark() async throws {
        let (web, host, loader) = try await page("<p>They <b id='word'>ruled</b> further intervention out.</p>")
        defer { host.close(); _ = loader }
        web.lookup = { _ in false }
        let selection = try await select("word", in: web)
        #expect(await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange) == false)
        #expect(!web.expressionMark.isShowing)
    }

    @Test func aChangedPageKeepsTheLookupButDrawsNoMark() async throws {
        let (web, host, loader) = try await page("<p>They <b id='word'>ruled</b> further intervention out.</p>")
        defer { host.close(); _ = loader }
        var opened: [BrowserSelection] = []
        web.lookup = { opened.append($0); return true }
        let selection = try await select("word", in: web)
        // The page rewrote the paragraph after the words were captured.
        _ = try await web.callAsyncJavaScript("document.getElementById('word').nextSibling.data = ' all further action off.'",
                                              arguments: [:], in: nil, contentWorld: .page)
        #expect(await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange))
        #expect(opened.first?.semantic != nil)
        #expect(!web.expressionMark.isShowing)
    }

    @Test func browsingDataClearForgetsTheLiteralRepeat() async throws {
        let (web, host, loader) = try await page("<p>They <b id='word'>ruled</b> further intervention out.</p>")
        defer { host.close(); _ = loader }
        var opened: [BrowserSelection] = []
        web.lookup = { opened.append($0); return true }
        let selection = try await select("word", in: web)
        _ = await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange)
        NotificationCenter.default.post(name: TextBrowserModel.browsingDataWillClear, object: nil)
        _ = await web.lookUp(selection, modality: .finger, range: BrowserWebView.selectedRange)
        #expect(opened.map { $0.semantic != nil } == [true, true])
    }

    // MARK: Requests

    private actor Requests {
        var bodies: [Data] = []
        func append(_ body: Data) { bodies.append(body) }
        func raw() -> [Data] { bodies }
        nonisolated func all() async -> [[String: Any]] {
            await raw().map { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] ?? [:] }
        }
    }

    /// A server on the loopback interface; `acceptsComponents` false answers as one released
    /// before expression parts existed.
    private func server(acceptsComponents: Bool, requests: Requests) async throws -> (NWListener, URL) {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            Self.respond(on: connection, acceptsComponents: acceptsComponents, requests: requests)
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { ready in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    if let port = listener.port { ready.resume(returning: port.rawValue) } else { ready.resume(throwing: URLError(.cannotConnectToHost)) }
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        return (listener, try #require(URL(string: "http://127.0.0.1:\(port)")))
    }

    nonisolated private static func respond(on connection: NWConnection, acceptsComponents: Bool, requests: Requests, buffered: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, complete, error in
            guard let data, error == nil else { connection.cancel(); return }
            let request = buffered + data
            let fields = String(decoding: request, as: UTF8.self).components(separatedBy: "\r\n\r\n")
            let headers = fields[0].lowercased().components(separatedBy: "\r\n")
            let length = headers.first { $0.hasPrefix("content-length: ") }.flatMap { Int($0.dropFirst(16)) }
            guard fields.count == 2, let length, fields[1].utf8.count >= length else {
                if complete { connection.cancel() } else { respond(on: connection, acceptsComponents: acceptsComponents, requests: requests, buffered: request) }
                return
            }
            let body = Data(fields[1].utf8)
            let rejected = !acceptsComponents && ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["components"] != nil
            Task {
                await requests.append(body)
                let response = rejected
                    ? #"{"error":{"code":"invalid_input","message":"Invalid input","retryable":false}}"#
                    : #"{"selectionId":"selection","language":"en","libraryId":null,"libraryName":"英语词汇仓库","shadow":true}"#
                let status = rejected ? "400 Bad Request" : "200 OK"
                connection.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(response.utf8.count)\r\nConnection: close\r\n\r\n\(response)".utf8),
                                completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    private func expression(_ context: String, quote: String, parts: [String]) throws -> BrowserSelection {
        let text = context as NSString
        var selection = try JSONDecoder().decode(BrowserSelection.self, from: JSONSerialization.data(withJSONObject: [
            "quote": quote, "context": context, "offset": text.range(of: quote).location, "url": "https://news.example/story",
        ]))
        var searchFrom = 0
        let components = parts.map { part -> NSRange in
            let range = text.range(of: part, range: NSRange(location: searchFrom, length: text.length - searchFrom))
            searchFrom = NSMaxRange(range)
            return range
        }
        selection.semantic = SemanticSelection(originalRange: NSRange(location: selection.offset, length: (quote as NSString).length),
                                               components: components, canonicalForm: "rule out", category: .phrasalVerb, entryID: "pv:rule out")
        return selection
    }

    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func separatedExpressionsSendTheirPartsAndOlderServersGetTheSelection(acceptsComponents: Bool) async throws {
        let requests = Requests()
        let (listener, url) = try await server(acceptsComponents: acceptsComponents, requests: requests)
        defer { listener.cancel() }
        let client = MobileClient(baseURL: url, token: { _ in "fixture" })
        let selection = try expression("They 👀 ruled further intervention out.", quote: "ruled", parts: ["ruled", "out"])
        let target = try await selection.target(client: client, bookmarkID: nil, libraryID: nil)
        #expect(target.selectionId == "selection")
        let bodies = await requests.all()
        #expect(bodies.count == (acceptsComponents ? 1 : 2))
        #expect(bodies.allSatisfy { $0["quote"] as? String == "ruled" && $0["offset"] as? Int == selection.offset })
        #expect((bodies.first?["components"] as? [[String: Int]]) == [["offset": 8, "length": 5], ["offset": 35, "length": 3]])
        if !acceptsComponents { #expect(bodies.last?["components"] == nil) }
    }

    @Test(.timeLimit(.minutes(1)))
    func contiguousExpressionsAreSentAsTheirOwnQuote() async throws {
        let requests = Requests()
        let (listener, url) = try await server(acceptsComponents: true, requests: requests)
        defer { listener.cancel() }
        let client = MobileClient(baseURL: url, token: { _ in "fixture" })
        let selection = try expression("The meeting will take place tomorrow.", quote: "place", parts: ["take place"])
        _ = try await selection.target(client: client, bookmarkID: nil, libraryID: nil)
        let body = try #require(await requests.all().first)
        #expect(body["quote"] as? String == "take place")
        #expect(body["offset"] as? Int == 17)
        #expect(body["components"] == nil)
    }
}
