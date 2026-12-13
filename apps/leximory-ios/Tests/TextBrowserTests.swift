import CoreText
import Foundation
import Testing
import WebKit
import SwiftUI
import Network
@testable import Leximory

@MainActor @Suite(.serialized) struct TextBrowserTests {
    @Test func crossSiteRedirectsFinishInTheBrowserAndPreserveBackHistory() async throws {
        let server = try await BrowserLinkRedirectServer()
        defer { server.listener.cancel() }
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        defer { model.web.stopLoading() }
        model.load(server.origin.appending(path: "search"))
        for _ in 0..<200 {
            if model.hasCommittedPage, !model.loading { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.hasCommittedPage)
        _ = try await model.web.evaluateJavaScript("document.querySelector('a').click()")
        for _ in 0..<300 {
            if model.url?.path == "/story", !model.loading { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.url?.path == "/story")
        #expect(model.error == nil)
        #expect(model.externalURL == nil)
        #expect(try await model.web.evaluateJavaScript("document.body.textContent") as? String == "The story opened inside Leximory.")
        #expect(model.web.backForwardList.backList.map(\.url.path) == ["/search"])
    }
    @Test(arguments: [
        "document.getElementById('result').click()",
        "document.getElementById('result').target = '_blank'; document.getElementById('result').click()",
        "location.href = document.getElementById('result').href"
    ])
    func crossSiteLinksAreCancelledAndLoadedByTheApp(script: String) async throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        let target = try #require(URL(string: "https://www.nytimes.com/section/world"))
        let probe = BrowserLinkNavigation(model: model, destination: target)
        model.web.navigationDelegate = probe
        defer { model.web.stopLoading() }
        model.web.loadHTMLString("<html><body><a id='result' href='\(target.absoluteString)'>NYTimes result</a></body></html>",
            baseURL: URL(string: "https://www.google.com/search?q=news"))
        for _ in 0..<200 {
            if probe.loaded { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(probe.loaded)
        _ = try await model.web.evaluateJavaScript(script)
        for _ in 0..<200 {
            if probe.decisions.count >= 2 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(probe.decisions.count == 2)
        let first = try #require(probe.decisions.first)
        let last = try #require(probe.decisions.last)
        #expect(first.policy == .cancel)
        #expect(last.type == .other)
        #expect(last.policy == .allow)
        #expect(model.externalURL == nil)
    }
    @Test(arguments: [
        (NSURLErrorNotConnectedToInternet, "请检查网络连接后重试。"),
        (NSURLErrorTimedOut, "网站响应时间过长，请稍后重试。"),
        (NSURLErrorCannotFindHost, "未能找到这个网站，请检查网址是否正确。"),
        (NSURLErrorServerCertificateUntrusted, "无法与这个网站建立安全连接。"),
        (NSURLErrorCannotConnectToHost, "暂时无法加载，请稍后重试。")
    ])
    func loadFailureExplainsTheProblemWithoutTechnicalDetails(code: Int, message: String) throws {
        let destination = try #require(URL(string: "https://unavailable.example/article"))
        let error = NSError(domain: NSURLErrorDomain, code: code, userInfo: [NSURLErrorFailingURLErrorKey: destination])
        let failure = BrowserLoadFailure(error, fallbackURL: URL(string: "https://previous.example"))
        #expect(failure.url == destination)
        #expect(failure.message == message)
    }

    @Test func retryOpensTheFailedAddressAndRetainsThePreviousDocument() async throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        defer { model.web.stopLoading() }
        let navigation = BrowserTestNavigation()
        model.web.navigationDelegate = navigation
        try await navigation.load(model.web, html: "<html><body>A page worth keeping</body></html>")
        let destination = try #require(URL(string: "https://unavailable.example/article"))
        model.webView(model.web, didFailProvisionalNavigation: nil, withError:
            NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost,
                    userInfo: [NSURLErrorFailingURLErrorKey: destination]))
        #expect(model.recoveryURL == destination)
        #expect(try await model.web.evaluateJavaScript("document.body.textContent") as? String == "A page worth keeping")

        let retry = BrowserRecoveryNavigation()
        model.web.navigationDelegate = retry
        model.reload()
        for _ in 0..<100 {
            if retry.requestedURL != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(retry.requestedURL == destination)
        #expect(model.error == nil)

        model.webView(model.web, didFailProvisionalNavigation: nil, withError:
            NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                    userInfo: [NSURLErrorFailingURLErrorKey: destination]))
        model.restoreScrollPosition(0)
        #expect(model.error == nil)
        #expect(model.recoveryURL == model.web.url)

        let currentURL = try #require(model.web.url)
        model.webView(model.web, didFailProvisionalNavigation: nil, withError:
            NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                    userInfo: [NSURLErrorFailingURLErrorKey: currentURL]))
        model.restoreScrollPosition(0)
        #expect(model.error?.url == currentURL)
    }

    /// 网页深色模式 inverts light pages while the app is dark, leaves pages that are already dark as
    /// they are, and follows the switch and the appearance live.
    @Test func darkModeInvertsOnlyLightPagesWhileTheAppIsDark() async throws {
        let stored = UserDefaults.standard.object(forKey: BrowserDarkMode.key)
        defer { UserDefaults.standard.set(stored, forKey: BrowserDarkMode.key) }
        UserDefaults.standard.removeObject(forKey: BrowserDarkMode.key)
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        #expect(model.darkMode)
        model.web.frame = CGRect(x: 0, y: 0, width: 600, height: 800)
        model.web.overrideUserInterfaceStyle = .dark
        let host = try WebViewTestHost(model.web)
        defer { model.web.stopLoading(); host.close() }
        func open(_ html: String) async throws {
            model.web.loadHTMLString(html, baseURL: URL(string: "https://example.com/page"))
            try await WebViewTestHost.waitUntil { model.url != nil && !model.web.isLoading }
            try await Task.sleep(for: .milliseconds(300))
        }
        func filtered() async throws -> Bool {
            let value = try await model.web.callAsyncJavaScript("return getComputedStyle(document.documentElement).filter",
                arguments: [:], in: nil, contentWorld: .page) as? String
            return value?.contains("invert") == true
        }
        let photo = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGM4oaGhUXGCQWOBzZ0tcgAi8AUz8/bpZAAAAABJRU5ErkJggg=="
        let logo = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
        try await open("<body style='background:#fdfdfd'><p>A light page</p><img id='photo' src='\(photo)'><img id='logo' src='\(logo)'></body>")
        try await WebViewTestHost.waitUntil { model.pageInverted }
        #expect(model.pageInverted)
        #expect(try await filtered())
        // Photos are shown as they are; line art, such as a logo on transparency, inverts with the page.
        func imageFilter(_ id: String) async throws -> String? {
            try await model.web.callAsyncJavaScript("return getComputedStyle(document.getElementById(id)).filter",
                arguments: ["id": id], in: nil, contentWorld: .page) as? String
        }
        for _ in 0..<40 where try await imageFilter("logo") != "none" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await imageFilter("photo")?.contains("invert(1)") == true)
        #expect(try await imageFilter("logo") == "none")
        var white: CGFloat = 1, alpha: CGFloat = 0
        _ = model.pageColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&white, alpha: &alpha)
        #expect(white < 0.3, "page color \(model.pageColor), under page \(String(describing: model.web.underPageBackgroundColor)), theme \(String(describing: model.web.themeColor))")
        // The switch takes effect on the page now showing, and holds for the next.
        model.setDarkMode(false)
        try await WebViewTestHost.waitUntil { !model.pageInverted }
        #expect(!(try await filtered()))
        #expect(UserDefaults.standard.bool(forKey: BrowserDarkMode.key) == false)
        model.setDarkMode(true)
        try await WebViewTestHost.waitUntil { model.pageInverted }
        #expect(try await filtered())
        // A light appearance shows pages as they are.
        model.web.overrideUserInterfaceStyle = .light
        try await WebViewTestHost.waitUntil { !model.pageInverted }
        #expect(!model.pageInverted)
        model.web.overrideUserInterfaceStyle = .dark
        try await WebViewTestHost.waitUntil { model.pageInverted }
        // Pages that draw themselves dark, by design or by following the appearance, stay as they are.
        for html in ["<body style='background:#111;color:#eee'><p>A dark page</p></body>",
                     "<meta name='color-scheme' content='light dark'><body><p>A page that follows the appearance</p></body>"] {
            try await open(html)
            try await WebViewTestHost.waitUntil { !model.pageInverted }
            #expect(!model.pageInverted)
            #expect(!(try await filtered()))
        }
    }

    @Test func cancelledAndSupersededNavigationsDoNotShowFailure() throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        defer { model.web.stopLoading() }
        let first = try #require(model.web.loadHTMLString("<html>First</html>", baseURL: nil))
        let second = try #require(model.web.loadHTMLString("<html>Second</html>", baseURL: nil))
        model.webView(model.web, didStartProvisionalNavigation: second)
        model.webView(model.web, didFailProvisionalNavigation: first, withError: URLError(.timedOut))
        #expect(model.error == nil)
        model.webView(model.web, didFailProvisionalNavigation: second, withError: URLError(.cancelled))
        #expect(model.error == nil)
    }

    @Test func extractedArticleCountsReadableLinkTextRatherThanHiddenAddresses() async throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        defer { model.web.stopLoading() }
        let address = "https://example.com/read?tracking=" + String(repeating: "x", count: 2000)
        let paragraph = "A quiet river runs through the garden. Take time to notice the words in their context."
        let html = "<html><head><title>A river journey</title></head><body><article><h1>A river journey</h1>" +
            (0..<10).map { _ in "<p>\(paragraph) <a href='\(address)'>Read more</a>.</p>" }.joined() + "</article></body></html>"
        model.web.loadHTMLString(html, baseURL: URL(string: "https://example.com/article"))
        for _ in 0..<200 {
            if model.url != nil, !model.web.isLoading { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let draft = try await model.extractArticle()
        #expect(draft.content.contains(paragraph))
        #expect(draft.content.contains("Read more"))
        #expect(!draft.content.contains("tracking="))
        #expect(draft.content.utf16.count < 10000)
    }
    @Test func webpageImportRemovesImagesWithoutChangingTheOpenPage() async throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        defer { model.web.stopLoading() }
        let paragraph = "The morning light fell across the winding river. We walked slowly beneath the trees."
        let html = "<html><head><title>A river journey</title></head><body><article><h1>A river journey</h1>" +
            String(repeating: "<p>\(paragraph)</p>", count: 10) +
            "<figure><picture><source srcset='large.jpg'><img src='data:image/png;base64,\(String(repeating: "A", count: 40000))' alt='A landscape' width='600' height='400'></picture></figure>" +
            "<p>After the photograph.</p></article></body></html>"
        model.web.loadHTMLString(html, baseURL: URL(string: "https://example.com/article"))
        for _ in 0..<200 {
            if model.url != nil, !model.web.isLoading { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        for _ in 0..<2 {
            let draft = try await model.extractArticle()
            #expect(!draft.extractionFailed)
            #expect(draft.content.contains(paragraph))
            #expect(draft.content.contains("After the photograph."))
            #expect(!draft.content.contains("!["))
            #expect(!draft.content.contains("data:image"))
            #expect(!draft.content.contains("A landscape"))
            #expect(draft.content.utf16.count < 5000)
        }
        #expect(try await model.web.evaluateJavaScript("document.querySelectorAll('img').length") as? Int == 1)
    }
    @Test func addressEditingKeepsTheDraftAndCompositionAcrossViewUpdates() async throws {
        let editor = BrowserAddressEditor()
        var submitted: String?
        var drafts: [String] = []
        let fieldView = BrowserAddressField(address: "https://example.com", editor: editor) {
            submitted = editor.field?.text
        } draftChanged: { drafts.append($0) }
        let controller = UIHostingController(rootView: fieldView)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { editor.field?.wantsFocus = false; editor.field?.resignFirstResponder(); window.isHidden = true }
        controller.view.layoutIfNeeded()
        for _ in 0..<100 {
            if editor.field?.isFirstResponder == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let field = try #require(editor.field)
        #expect(field.isFirstResponder)
        field.text = ""
        field.insertText("r")
        let keyboardDelegate = field.inputDelegate
        let inputChanges = BrowserInputChanges()
        field.inputDelegate = inputChanges
        field.sendActions(for: .editingChanged)
        controller.rootView = fieldView
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(30))
        #expect(inputChanges.textChanges == 0)
        #expect(inputChanges.selectionChanges == 0)
        field.inputDelegate = keyboardDelegate
        #expect(field.text == "r")
        #expect(drafts.last == "r")
        let caret = try #require(field.selectedTextRange)
        #expect(caret.isEmpty)
        #expect(field.offset(from: field.beginningOfDocument, to: caret.start) == 1)
        field.insertText("iver")
        field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
        field.setMarkedText("猫忆", selectedRange: NSRange(location: 2, length: 0))
        let composing = field.text
        controller.rootView = fieldView
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(30))
        #expect(field.markedTextRange != nil)
        #expect(field.text == composing)
        field.unmarkText()
        field.sendActions(for: .editingChanged)
        try await Task.sleep(for: .milliseconds(30))
        #expect(field.font?.pointSize == LeximoryTypography.addressUI.pointSize)
        #expect(field.font?.fontName == "EBGaramond-Regular")
        #expect(drafts.last == "river猫忆")
        let committed = try #require(field.attributedText)
        let chineseFont = try #require(committed.attribute(.font, at: 5, effectiveRange: nil) as? UIFont)
        #expect(abs(chineseFont.pointSize - LeximoryTypography.addressUI.pointSize * 0.85) < 0.001)
        let committedCaret = try #require(field.selectedTextRange)
        #expect(committedCaret.isEmpty)
        #expect(field.offset(from: field.beginningOfDocument, to: committedCaret.start) == 7)
        _ = field.delegate?.textFieldShouldReturn?(field)
        #expect(submitted == "river猫忆")
    }

    @Test(arguments: ["", "日本語の", "A", "中文", "🙂", "https://example.com"], ["ほん", "中国"])
    func addressTextKeepsItsGeometryWhenMarkedTextCommits(prefix: String, draft: String) throws {
        let field = BrowserURLTextField(frame: CGRect(x: 0, y: 0, width: 360, height: 48))
        field.font = LeximoryTypography.addressUI
        field.text = prefix
        let controller = UIViewController()
        controller.view.addSubview(field)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { field.wantsFocus = false; field.resignFirstResponder(); window.isHidden = true }
        try #require(field.becomeFirstResponder())
        let replacingURL = prefix.hasPrefix("https://")
        let retained = replacingURL ? "" : prefix
        let insertion = replacingURL ? field.beginningOfDocument : field.endOfDocument
        field.selectedTextRange = field.textRange(from: insertion, to: field.endOfDocument)

        func textRect(at offset: Int) throws -> CGRect {
            field.layoutIfNeeded()
            let start = try #require(field.position(from: field.beginningOfDocument, offset: offset))
            let end = try #require(field.position(from: start, offset: 1))
            let range = try #require(field.textRange(from: start, to: end))
            let rect = field.firstRect(for: range)
            try #require(rect.height > 0)
            return rect
        }

        for marked in [draft == "ほん" ? "ほn" : "zhong", draft] {
            field.setMarkedText(marked, selectedRange: NSRange(location: marked.utf16.count, length: 0))
            try #require(field.markedTextRange != nil)
            #expect(field.text == retained + marked)
        }
        let offsets = draft.indices.map { retained.utf16.count + draft[..<$0].utf16.count }
        let composing = try offsets.map(textRect)
        field.unmarkText()
        #expect(field.markedTextRange == nil)
        #expect(field.text == retained + draft)
        for (before, after) in zip(composing, try offsets.map(textRect)) {
            #expect(abs(before.minY - after.minY) <= 0.5)
            #expect(abs(before.height - after.height) <= 0.5)
            #expect(abs(before.width - after.width) <= 0.5)
        }
    }

    @Test func addressInputSizesCJKDuringEditingAndDynamicTypeChanges() throws {
        let field = BrowserURLTextField(frame: CGRect(x: 0, y: 0, width: 360, height: 48))
        field.wantsFocus = false
        field.placeholder = "输入网址或搜索"
        field.text = "A猫，。𠀀🙂"

        func checkSizes(kana: String = "") throws {
            let text = try #require(field.attributedText)
            let base = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont).pointSize
            if field.traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                #expect(base > 18)
            } else {
                #expect(base == 18)
            }
            var offset = 0
            for (glyph, scale): (String, CGFloat) in [
                ("A", 1), ("猫", 0.85), ("，", 0.85), ("。", 0.85), ("𠀀", 0.85), ("🙂", 1)
            ] + kana.map({ (String($0), 0.85) }) {
                let font = try #require(text.attribute(.font, at: offset, effectiveRange: nil) as? UIFont)
                #expect(abs(font.pointSize - base * scale) < 0.001, "Incorrect input size for \(glyph)")
                offset += glyph.utf16.count
            }
            let kanji = text.attributedSubstring(from: NSRange(location: 1, length: 1))
            let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(kanji)) as! [CTRun]
            let run = try #require(runs.first)
            let font = try #require((CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as? UIFont)
            #expect(font.fontName == (kana.isEmpty ? "ChillDuanHeiSongRegular" : "LeximorySongJP-Regular"))
            let placeholder = try #require(field.attributedPlaceholder)
            let placeholderFont = try #require(placeholder.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
            #expect(abs(placeholderFont.pointSize - base * 0.85) < 0.001)
        }

        try checkSizes()
        field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
        field.insertText("猫")
        field.sendActions(for: .editingChanged)
        let edited = try #require(field.attributedText)
        let lastFont = try #require(edited.attribute(.font, at: edited.length - 1, effectiveRange: nil) as? UIFont)
        #expect(abs(lastFont.pointSize - 18 * 0.85) < 0.001)
        let caret = try #require(field.selectedTextRange)
        #expect(field.offset(from: field.beginningOfDocument, to: caret.start) == edited.length)
        field.deleteBackward()
        field.sendActions(for: .editingChanged)
        try checkSizes()

        field.insertText("かな")
        field.sendActions(for: .editingChanged)
        try checkSizes(kana: "かな")

        field.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        field.updateTraitsIfNeeded()
        try checkSizes(kana: "かな")

        field.deleteBackward()
        field.deleteBackward()
        field.sendActions(for: .editingChanged)
        try checkSizes()
    }

    @Test func selectionReadsOnlyBoundedContextWithoutCloningLargeParagraphs() async throws {
        let web = BrowserWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let navigation = BrowserTestNavigation(); web.navigationDelegate = navigation
        try await navigation.load(web, html: "<html><body><p id='block'></p></body></html>")
        _ = try await web.callAsyncJavaScript("""
            const block = document.getElementById('block');
            block.append('x'.repeat(1000000));
            const word = document.createElement('ruby'); word.id = 'word';
            word.innerHTML = '日本語<rt>にほんご</rt>'; block.append(word);
            block.append('y'.repeat(1000000));
            const range = document.createRange(); range.selectNode(word);
            const selection = window.getSelection(); selection.removeAllRanges(); selection.addRange(range);
            """, arguments: [:], in: nil, contentWorld: .page)
        let value = try await web.callAsyncJavaScript("""
            Range.prototype.cloneContents = () => { throw new Error('Selection must not clone DOM'); };
            """ + BrowserWebView.selectionScript, arguments: [:], in: nil,
            contentWorld: .world(name: "LeximoryBrowserSelection"))
        let data = try JSONSerialization.data(withJSONObject: #require(value))
        let selection = try JSONDecoder().decode(BrowserSelection.self, from: data)
        #expect(selection.quote == "日本語")
        #expect(selection.context == String(repeating: "x", count: 1200) + "日本語" + String(repeating: "y", count: 1200))
        #expect(selection.offset == 1200)
    }

    @Test(arguments: ["text", "element", "nested", "oversized", "crossBlock"])
    func selectionHandlesDOMBoundariesAndRejectsInvalidRanges(kind: String) async throws {
        let web = BrowserWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let navigation = BrowserTestNavigation(); web.navigationDelegate = navigation
        try await navigation.load(web, html: """
            <html><body><p id="block">🌍 Before <b id="word">quiet <i>forest</i></b><script>private script</script> after.</p><p id="other">another paragraph</p></body></html>
            """)
        _ = try await web.callAsyncJavaScript("""
            const word = document.getElementById('word');
            const range = document.createRange();
            if (kind === 'text') { range.setStart(word.firstChild, 0); range.setEnd(word.lastChild.firstChild, 6); }
            else if (kind === 'nested') { range.selectNodeContents(word); }
            else if (kind === 'oversized') { word.textContent = 'a'.repeat(1025); range.selectNodeContents(word); }
            else if (kind === 'crossBlock') { range.setStart(word.firstChild, 0); range.setEnd(document.getElementById('other').firstChild, 7); }
            else { range.selectNode(word); }
            const selection = window.getSelection(); selection.removeAllRanges(); selection.addRange(range);
            """, arguments: ["kind": kind], in: nil, contentWorld: .page)
        let value = try await web.callAsyncJavaScript(BrowserWebView.selectionScript, arguments: [:], in: nil,
            contentWorld: .world(name: "LeximoryBrowserSelection"))
        if kind == "oversized" || kind == "crossBlock" {
            #expect(value == nil || value is NSNull)
        } else {
            let data = try JSONSerialization.data(withJSONObject: #require(value))
            let selection = try JSONDecoder().decode(BrowserSelection.self, from: data)
            #expect(selection.quote == "quiet forest")
            #expect(selection.context == "🌍 Before quiet forest after.")
            #expect(selection.offset == "🌍 Before ".utf16.count)
        }
    }

    @Test func clearingBrowsingDataRemovesCookiesAndAllRememberedPagesOnly() async throws {
        let suite = "browser-purge-test." + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set("old page", forKey: "browser.last-page.account-a")
        preferences.set("another page", forKey: "browser.last-page.account-b")
        preferences.set("keep", forKey: "browser.domain-rules")
        preferences.set("keep", forKey: "account.session")
        let store = WKWebsiteDataStore.nonPersistent()
        let cookie = try #require(HTTPCookie(properties: [
            .domain: "example.com", .path: "/", .name: "session", .value: "test",
            .expires: Date().addingTimeInterval(3600)
        ]))
        await store.httpCookieStore.setCookie(cookie)
        #expect(await store.httpCookieStore.allCookies().count == 1)

        await TextBrowserModel.clearBrowsingData(in: store, preferences: preferences)

        #expect(await store.httpCookieStore.allCookies().isEmpty)
        #expect(preferences.object(forKey: "browser.last-page.account-a") == nil)
        #expect(preferences.object(forKey: "browser.last-page.account-b") == nil)
        #expect(preferences.string(forKey: "browser.domain-rules") == "keep")
        #expect(preferences.string(forKey: "account.session") == "keep")
    }
    @Test func embeddedVerificationFramesCanRunTheirOwnScripts() async throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(model.web)
        model.web.frame = window.bounds
        window.makeKeyAndVisible()
        defer { model.web.stopLoading(); window.isHidden = true }
        model.web.loadHTMLString("""
            <html><body><script>window.frameReady=false;addEventListener('message',e=>{if(e.data==='frame-ready')window.frameReady=true})</script>
            <iframe srcdoc="<script>parent.postMessage('frame-ready','*')</script>"></iframe></body></html>
            """, baseURL: URL(string: "https://example.com"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(20))
            if (try? await model.web.evaluateJavaScript("window.frameReady") as? Bool) == true { return }
        }
        Issue.record("Embedded verification content was prevented from loading")
    }

    @Test func safariIdentityMatchesTheActualBrowserAndDeviceMode() async throws {
        let version = OperatingSystemVersion(majorVersion: 27, minorVersion: 1, patchVersion: 0)
        let phone = TextBrowserModel.safariUserAgent(idiom: .phone, version: version)
        let tablet = TextBrowserModel.safariUserAgent(idiom: .pad, version: version)
        #expect(phone.contains("Version/27.1 Mobile/15E148 Safari/604.1"))
        #expect(phone.contains("iPhone OS 18_6"))
        #expect(tablet.contains("Macintosh; Intel Mac OS X 10_15_7"))
        #expect(tablet.hasSuffix("Version/27.1 Safari/605.1.15"))
        let model = TextBrowserModel()
        let navigation = BrowserTestNavigation(); model.web.navigationDelegate = navigation
        try await navigation.load(model.web, html: "<html><body>Browser identity</body></html>")
        let agent = try #require(try await model.web.evaluateJavaScript("navigator.userAgent") as? String)
        #expect(agent == model.web.customUserAgent)
        #expect(agent.contains("Version/") && agent.contains("Safari/"))
        #expect(try await model.web.evaluateJavaScript("navigator.cookieEnabled") as? Bool == true)
        #expect(model.web.configuration.defaultWebpagePreferences.preferredContentMode == (UIDevice.current.userInterfaceIdiom == .phone ? .mobile : .desktop))
    }
    @Test func keywordsSearchBingWithoutChangingURLNavigation() throws {
        for query in ["occidental", "occidental countries", "文言文词汇 & phrases", "site:nytimes.com books"] {
            let url = try #require(TextBrowserModel.destination(query))
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(components.host == "www.bing.com")
            #expect(components.path == "/search")
            #expect(components.queryItems == [URLQueryItem(name: "q", value: query)])
        }
        #expect(TextBrowserModel.destination("example.com/article")?.absoluteString == "https://example.com/article")
        #expect(TextBrowserModel.destination("https://www.nytimes.com/")?.host == "www.nytimes.com")
        #expect(TextBrowserModel.destination(" ") == nil)
        #expect(TextBrowserModel.destination("javascript:alert(1)") == nil)
        #expect(TextBrowserModel.destination("file:///private/article") == nil)
    }
    @Test func embeddedWebContentCanNavigateWithoutOpeningNativeSchemes() {
        for raw in ["about:srcdoc", "blob:https://example.com/id", "data:text/html,frame"] {
            let url = URL(string: raw)!
            #expect(TextBrowserModel.allowsNavigation(url, mainFrame: false))
            #expect(!TextBrowserModel.allowsNavigation(url, mainFrame: true))
        }
        #expect(!TextBrowserModel.allowsNavigation(URL(string: "file:///private/article")!, mainFrame: false))
        #expect(TextBrowserModel.allowsNavigation(URL(string: "https://example.com/challenge")!, mainFrame: false))
    }

    @Test func browserChromeTracksPageThemeAndBackground() async throws {
        let model = TextBrowserModel(websiteDataStore: .nonPersistent())
        let navigation = BrowserTestNavigation()
        model.web.navigationDelegate = navigation
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        // In dark appearance 网页深色模式 inverts the light page; its colors are covered on their own.
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(model.web)
        model.web.frame = window.bounds
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await navigation.load(model.web, html: """
            <html><head><meta name="theme-color" content="#d4ddc9"></head>
            <body style="background:#fffdf7">A quiet forest</body></html>
            """)
        try await expectPageColor(model, red: 212, green: 221, blue: 201)
        _ = try await model.web.evaluateJavaScript("document.querySelector('meta[name=theme-color]').content = '#c8d6bd'")
        try await expectPageColor(model, red: 200, green: 214, blue: 189)
        _ = try await model.web.evaluateJavaScript("document.querySelector('meta[name=theme-color]').remove()")
        try await expectPageColor(model, red: 255, green: 253, blue: 247)
        try await navigation.load(model.web, html: """
            <html><head><meta name="viewport" content="width=device-width,initial-scale=1">
            <meta name="theme-color" content="#18202a"></head>
            <body style="background:#101820;min-height:1600px">A dark forest</body></html>
            """)
        try await expectPageColor(model, red: 24, green: 32, blue: 42)
        let scrollView = model.web.scrollView
        #expect(scrollView.contentSize.height > scrollView.bounds.height)
        scrollView.setContentOffset(CGPoint(x: 0, y: scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom), animated: false)
        try await expectPageColor(model, red: 24, green: 32, blue: 42)
        #expect(scrollView.contentInset.bottom == 80)
        _ = try await model.web.evaluateJavaScript("document.querySelector('meta[name=theme-color]').remove()")
        try await expectPageColor(model, red: 16, green: 24, blue: 32)
    }

    private func expectPageColor(_ model: TextBrowserModel, red: CGFloat, green: CGFloat, blue: CGFloat) async throws {
        for _ in 0..<100 {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if model.pageColor.getRed(&r, green: &g, blue: &b, alpha: &a),
               abs(r - red / 255) < 0.001, abs(g - green / 255) < 0.001, abs(b - blue / 255) < 0.001 {
                for background in [model.web.backgroundColor, model.web.scrollView.backgroundColor] {
                    let color = try #require(background)
                    #expect(color.getRed(&r, green: &g, blue: &b, alpha: &a))
                    #expect(abs(r - red / 255) < 0.001)
                    #expect(abs(g - green / 255) < 0.001)
                    #expect(abs(b - blue / 255) < 0.001)
                    #expect(abs(a - 1) < 0.001)
                }
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("Browser chrome did not follow the webpage color")
    }

    @Test func addressesOnlyAllowWebPages() {
        #expect(TextBrowserModel.address("example.com/article")?.absoluteString == "https://example.com/article")
        #expect(TextBrowserModel.address("javascript:alert(1)") == nil)
        #expect(TextBrowserModel.address("file:///private/article") == nil)
        #expect(TextBrowserModel.address("https://name:password@example.com") == nil)
        #expect(TextBrowserModel.address("a search query") == nil)
    }

    @Test func selectionPreservesRubyAndUTF16OffsetsWithoutReadingEditableFields() async throws {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        let web = BrowserWebView(frame: .zero, configuration: config)
        let navigation = BrowserTestNavigation(); web.navigationDelegate = navigation
        try await navigation.load(web, html: """
            <html><body><p>🌍 Before <ruby id="word">日本語<rt>にほんご</rt></ruby> after.</p>
            <p contenteditable="true" id="private">private note</p></body></html>
            """)
        _ = try await web.callAsyncJavaScript("""
            const range = document.createRange(); range.selectNode(document.getElementById('word'));
            const selection = window.getSelection(); selection.removeAllRanges(); selection.addRange(range);
            """, arguments: [:], in: nil, contentWorld: .page)
        let value = try await web.callAsyncJavaScript(BrowserWebView.selectionScript, arguments: [:], in: nil,
            contentWorld: .world(name: "LeximoryBrowserSelection"))
        let data = try JSONSerialization.data(withJSONObject: #require(value))
        let selection = try JSONDecoder().decode(BrowserSelection.self, from: data)
        #expect(selection.quote == "日本語")
        #expect(selection.context == "🌍 Before 日本語 after.")
        #expect(selection.offset == "🌍 Before ".utf16.count)
        _ = try await web.callAsyncJavaScript("""
            const range = document.createRange(); range.selectNodeContents(document.getElementById('private'));
            const selection = window.getSelection(); selection.removeAllRanges(); selection.addRange(range);
            """, arguments: [:], in: nil, contentWorld: .page)
        let privateSelection = try await web.callAsyncJavaScript(BrowserWebView.selectionScript, arguments: [:], in: nil,
            contentWorld: .world(name: "LeximoryBrowserSelection"))
        #expect(privateSelection == nil || privateSelection is NSNull)
        #expect(config.userContentController.userScripts.isEmpty)
    }
}

private final class BrowserLinkRedirectServer: Sendable {
    let listener: NWListener
    let origin: URL
    init() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { request, _, _, _ in
                let path = request.map { String(decoding: $0, as: UTF8.self).components(separatedBy: " ").dropFirst().first ?? "" } ?? ""
                let port = listener.port?.rawValue ?? 0
                let response: String
                if path == "/redirect" {
                    response = "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(port)/story\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                } else {
                    let body = path == "/search" ? "<a href='http://localhost:\(port)/redirect'>NYTimes result</a>" : "The story opened inside Leximory."
                    let html = "<html><body>\(body)</body></html>"
                    response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n" + html
                }
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: listener.stateUpdateHandler = nil; continuation.resume()
                case .failed(let error): listener.stateUpdateHandler = nil; continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        let port = try #require(listener.port)
        origin = try #require(URL(string: "http://127.0.0.1:\(port.rawValue)"))
    }
}

@MainActor private final class BrowserLinkNavigation: NSObject, WKNavigationDelegate {
    struct Decision { let type: WKNavigationType; let policy: WKNavigationActionPolicy }
    let model: TextBrowserModel
    let destination: URL
    var loaded = false
    var decisions: [Decision] = []
    init(model: TextBrowserModel, destination: URL) { self.model = model; self.destination = destination }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let policy = await model.webView(webView, decidePolicyFor: action)
        if action.request.url == destination {
            decisions.append(Decision(type: action.navigationType, policy: policy))
            return .cancel
        }
        return policy
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        model.webView(webView, didStartProvisionalNavigation: navigation)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        model.webView(webView, didFinish: navigation); loaded = true
    }
}

@MainActor private final class BrowserRecoveryNavigation: NSObject, WKNavigationDelegate {
    var requestedURL: URL?
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        requestedURL = navigationAction.request.url
        return .cancel
    }
}

@MainActor private final class BrowserInputChanges: NSObject, UITextInputDelegate {
    var textChanges = 0
    var selectionChanges = 0
    func textWillChange(_ textInput: (any UITextInput)?) { textChanges += 1 }
    func textDidChange(_ textInput: (any UITextInput)?) { textChanges += 1 }
    func selectionWillChange(_ textInput: (any UITextInput)?) { selectionChanges += 1 }
    func selectionDidChange(_ textInput: (any UITextInput)?) { selectionChanges += 1 }
    #if !targetEnvironment(macCatalyst)
    func conversationContext(_ context: UIConversationContext?, didChange textInput: (any UITextInput)?) {}
    #endif
}

@MainActor private final class BrowserTestNavigation: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, any Error>?
    func load(_ web: WKWebView, html: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            web.loadHTMLString(html, baseURL: URL(string: "https://example.com"))
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { continuation?.resume(); continuation = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
}

@MainActor @Suite struct BrowserAddressDisplayTests {
    private func editable(_ string: String) throws -> String {
        BrowserAddressDisplay.editable(try #require(URL(string: string)))
    }

    @Test(arguments: [
        ("https://www.google.com/search?q=%E4%B8%AD%E6%96%87&hl=zh-CN", "https://www.google.com/search?q=中文&hl=zh-CN"),
        ("https://www.bing.com/search?q=%e6%97%a5%e6%9c%ac%e8%aa%9e", "https://www.bing.com/search?q=日本語"),
        ("https://zh.wikipedia.org/wiki/%E7%8C%AB#%E5%8E%86%E5%8F%B2", "https://zh.wikipedia.org/wiki/猫#历史"),
        ("https://fr.wikipedia.org/wiki/Caf%C3%A9", "https://fr.wikipedia.org/wiki/Café"),
        ("https://example.com/%F0%9F%90%88", "https://example.com/🐈"),
    ])
    func encodedTextReadsAsItsCharacters(encoded: String, readable: String) throws {
        #expect(try editable(encoded) == readable)
    }

    /// Escapes whose decoding would change the URL's structure or hide what it says stay encoded.
    @Test(arguments: [
        "https://a.com/a%2Fb?x=1%26y%3D2&z=%23%25%2B%3F",           // ASCII delimiters
        "https://a.com/?q=a%20b%E3%80%80c",                         // spaces, ideographic space
        "https://a.com/%E2%80%AEtxt.exe%E2%80%8B%EF%BB%BF",         // bidi override, zero-width characters
        "https://a.com/%D8%B9%D8%B1%D8%A8%D9%8A?q=%D7%A9%D7%9C%D7%95%D7%9D", // right-to-left scripts
        "https://a.com/%E2%88%95google.com%EF%BC%8F%E3%80%82%EF%BC%8E", // slash and full-stop look-alikes
        "https://a.com/%F0%9F%94%92secure",                         // lock
        "https://a.com/%CC%B8%2F%CC%81",                            // combining marks on delimiters
        "https://a.com/%E4%B8?x=%C0%AF&y=%ED%A0%80&z=%FF",          // invalid UTF-8
        "https://a.com/%EE%80%80%F3%A0%80%81",                      // private use, tag characters
    ])
    func unsafeOrAmbiguousEscapesStayEncoded(url: String) throws {
        #expect(try editable(url) == url)
    }

    @Test func mixedEscapesDecodeOnlyTheSafeCharacters() throws {
        #expect(try editable("https://a.com/s?q=%E4%B8%AD%20%E6%96%87%2B1&x=%E2%80%8B%E7%8C%AB")
                == "https://a.com/s?q=中%20文%2B1&x=%E2%80%8B猫")
    }

    @Test(arguments: [("https://例子.中国/路径", "https://例子.中国/路径", "例子.中国"),
                      ("https://日本語.jp/", "https://日本語.jp/", "日本語.jp"),
                      ("https://bücher.de/", "https://bücher.de/", "bücher.de"),
                      ("https://한국.kr/", "https://한국.kr/", "한국.kr")])
    func internationalDomainsReadInUnicode(input: String, readable: String, host: String) throws {
        let url = try #require(URL(string: input))
        #expect(url.host?.hasPrefix("xn--") == true)
        #expect(BrowserAddressDisplay.editable(url) == readable)
        #expect(BrowserAddressDisplay.host(url) == host)
    }

    /// Spoofs stay in punycode: whole-script Cyrillic look-alikes, Latin mixed with Cyrillic or Greek, IPA letters.
    @Test(arguments: ["https://аррӏе.com/", "https://раураӏ.com/", "https://аpple.com/", "https://gοοgle.com/",
                      "https://ɡoogle.com/", "https://عربي.example/"])
    func spoofableDomainsStayInPunycode(input: String) throws {
        let url = try #require(URL(string: input))
        let host = try #require(url.host)
        #expect(host.contains("xn--"))
        #expect(BrowserAddressDisplay.host(url) == host)
        #expect(BrowserAddressDisplay.editable(url).contains(host))
    }

    @Test(arguments: [
        "https://www.google.com/search?q=%E4%B8%AD%E6%96%87&hl=zh-CN", "https://xn--fsqu00a.xn--fiqs8s/%E8%B7%AF?q=%e4%b8%ad#%E7%89%87",
        "https://a.com:8443/%F0%9F%90%88?q=%E2%80%8B%E7%8C%AB%20", "https://a.com/a%2Fb?x=1%26y%3D2", "http://[::1]:8080/%E7%8C%AB",
        "https://user@a.com/%E7%8C%AB",
    ])
    func readableAddressSubmitsTheSameURL(url: String) throws {
        let original = try #require(URL(string: url))
        let shown = BrowserAddressDisplay.editable(original)
        if let submitted = TextBrowserModel.destination(shown) {
            #expect(submitted.absoluteString.uppercased() == original.absoluteString.uppercased())
        } else {
            // Addresses the browser does not accept are shown exactly as they are.
            #expect(shown == original.absoluteString)
        }
    }

    /// Typed or edited addresses keep their escapes when other characters need encoding.
    @Test(arguments: [
        ("https://a.com/s?q=中%20文%2B1", "https://a.com/s?q=%E4%B8%AD%20%E6%96%87%2B1"),
        ("a.com/100%?x=%zz&y=猫", "https://a.com/100%25?x=%25zz&y=%E7%8C%AB"),
        ("https://a.com/a|b?q=%E7%8C%AB", "https://a.com/a%7Cb?q=%E7%8C%AB"),
        ("https://例子.中国/a%20b#猫", "https://xn--fsqu00a.xn--fiqs8s/a%20b#%E7%8C%AB"),
        ("https://www.google.com/search?q=hello%20world", "https://www.google.com/search?q=hello%20world"),
    ])
    func addressesEncodeOnlyWhatNeedsEncoding(input: String, expected: String) {
        #expect(TextBrowserModel.address(input)?.absoluteString == expected)
    }

    @Test func punycodeMatchesRFC3492Samples() {
        #expect(Punycode.decode("fsqu00a") == "例子")
        #expect(Punycode.decode("bcher-kva") == "bücher")
        #expect(Punycode.decode("ihqwcrb4cv8a8dqg056pqjye") == "他们为什么不说中文")
        #expect(Punycode.decode("not valid!") == nil)
        #expect(Punycode.decode("99999999999999999999") == nil)
    }
}
