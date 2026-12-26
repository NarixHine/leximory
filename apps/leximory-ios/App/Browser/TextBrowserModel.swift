import SwiftUI
import WebKit
import QuartzCore
import LeximoryCore
import LeximorySemantics

@MainActor struct BrowserLoadFailure {
    let message: String
    let url: URL?

    init(message: String, url: URL? = nil) {
        self.message = message
        self.url = url
    }

    init(_ error: Error, fallbackURL: URL?) {
        let failure = error as NSError
        let failedURL = failure.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        url = (failedURL ?? fallbackURL).flatMap { TextBrowserModel.address($0.absoluteString) }
        switch (failure.domain, failure.code) {
        case (NSURLErrorDomain, NSURLErrorNotConnectedToInternet),
             (NSURLErrorDomain, NSURLErrorNetworkConnectionLost):
            message = String(localized: "请检查网络连接后重试。")
        case (NSURLErrorDomain, NSURLErrorTimedOut):
            message = String(localized: "网站响应时间过长，请稍后重试。")
        case (NSURLErrorDomain, NSURLErrorCannotFindHost),
             (NSURLErrorDomain, NSURLErrorDNSLookupFailed):
            message = String(localized: "未能找到这个网站，请检查网址是否正确。")
        case (NSURLErrorDomain, NSURLErrorSecureConnectionFailed),
             (NSURLErrorDomain, NSURLErrorServerCertificateHasBadDate),
             (NSURLErrorDomain, NSURLErrorServerCertificateUntrusted),
             (NSURLErrorDomain, NSURLErrorServerCertificateHasUnknownRoot),
             (NSURLErrorDomain, NSURLErrorServerCertificateNotYetValid):
            message = String(localized: "无法与这个网站建立安全连接。")
        default:
            message = String(localized: "暂时无法加载，请稍后重试。")
        }
    }
}

enum BrowserSearchEngine: String, CaseIterable, Identifiable {
    case bing, google, duckDuckGo, baidu
    static func selected(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: "browser.searchEngine").flatMap(Self.init(rawValue:)) ?? regionalDefault
    }
    /// Bing for the Simplified Chinese app and mainland China, as before; Google elsewhere, as Safari does.
    static var regionalDefault: Self {
        ReaderLocale.interfaceLanguage == "zh-Hans" || Locale.current.region?.identifier == "CN" ? .bing : .google
    }
    /// 百度 is offered in the Simplified Chinese app, or to anyone who already chose it.
    static func offered(keeping selected: Self) -> [Self] {
        allCases.filter { $0 != .baidu || selected == .baidu || ReaderLocale.interfaceLanguage == "zh-Hans" }
    }
    var id: String { rawValue }
    var name: String {
        switch self { case .bing: "Bing"; case .google: "Google"; case .duckDuckGo: "DuckDuckGo"; case .baidu: String(localized: "百度") }
    }
    var endpoint: String {
        switch self {
        case .bing: "https://www.bing.com/search"
        case .google: "https://www.google.com/search"
        case .duckDuckGo: "https://duckduckgo.com/"
        case .baidu: "https://www.baidu.com/s"
        }
    }
    var queryParameter: String { self == .baidu ? "wd" : "q" }
}
import os

struct BrowserSelection: Decodable {
    let quote: String
    let context: String
    let offset: Int
    let url: String
    /// How the words were chosen, and the expression they belong to when 猫忆查 reads them together.
    var modality: SelectionModality = .finger
    var semantic: SemanticSelection?

    private enum CodingKeys: String, CodingKey { case quote, context, offset, url }
}

final class BrowserWebView: WKWebView {
    /// Opens 猫忆查 for selected or traced words; false when the page cannot take a lookup now.
    var lookup: ((BrowserSelection) -> Bool)?
    var search: ((String) -> Void)?
    /// 圈选查词, when Apple Pencil traces words on the page.
    var scribble: WebScribbleLookup?
    private var selectionRequest = UUID()
    /// The inferred parts of the expression 猫忆查 is explaining.
    private(set) lazy var expressionMark = BrowserExpressionMark(scroll: scrollView)
    func invalidateSelection() {
        selectionRequest = UUID()
        ReadingGlassMenu.dismiss(from: self)
        scribble?.cancel()
        expressionMark.clear()
    }

    /// Opens 猫忆查 for selected or traced words, read together with the expression they belong to.
    /// `range` returns the script expression for the words' DOM range, evaluated in the isolated world.
    func lookUp(_ selection: BrowserSelection, modality: SelectionModality, range: String) async -> Bool {
        let request = selectionRequest
        let token = expressionMark.begin()
        var selection = selection
        selection.modality = modality
        selection.semantic = await BrowserSemanticSelection.shared.resolve(selection, modality: modality)
        guard request == selectionRequest, let lookup, lookup(selection) else { return false }
        guard let semantic = selection.semantic else { return true }
        let inferred = semantic.inferredComponents
        guard !inferred.isEmpty else { return true }
        let context = selection.context as NSString
        let parts: [[String: Any]] = inferred.map {
            ["start": $0.location - selection.offset, "end": NSMaxRange($0) - selection.offset, "text": context.substring(with: $0)]
        }
        let script = Self.contextFunction + "\nconst range = \(range);\nreturn range ? leximoryRects(range, quoteLength, parts) : null;"
        guard let numbers = try? await callAsyncJavaScript(script, arguments: ["parts": parts, "quoteLength": (selection.quote as NSString).length],
                                                           in: nil, contentWorld: Self.world) as? [NSNumber],
              numbers.count % 4 == 0 else { return true }
        let rects = stride(from: 0, to: numbers.count, by: 4).map {
            CGRect(x: numbers[$0].doubleValue, y: numbers[$0 + 1].doubleValue, width: numbers[$0 + 2].doubleValue, height: numbers[$0 + 3].doubleValue)
        }
        expressionMark.show(rects, for: token)
        return true
    }
    static let world = WKContentWorld.world(name: "LeximoryBrowserSelection")
    /// Defines `leximoryContext(range)`: the quote and surrounding text of a range of readable
    /// webpage text, or null.
    static let contextFunction = """
        const leximoryExcluded = 'rt,rp,script,style,input,textarea,[contenteditable]:not([contenteditable="false"])';
        function leximoryBlock(range) {
        const element = range.startContainer.nodeType === 1 ? range.startContainer : range.startContainer.parentElement;
        if (!element || element.closest('input,textarea,[contenteditable]:not([contenteditable="false"]),script,style')) return null;
        const block = element.closest('p,li,blockquote,h1,h2,h3,h4,h5,h6,td,pre') || element;
        return block.contains(range.endContainer) ? block : null;
        }
        function leximoryOutside(node, forward, block) {
        while (node && node !== block) {
          const sibling = forward ? node.nextSibling : node.previousSibling;
          if (sibling) return sibling;
          node = node.parentNode;
        }
        return null;
        }
        // The page rects, in document coordinates, of parts of a lookup's context. Each part gives
        // its start and end relative to the selection's start, counted as leximoryContext counts,
        // and its text, which must match. Null when any part cannot be found.
        function leximoryRects(range, quoteLength, parts) {
        const block = leximoryBlock(range);
        if (!block) return null;
        const outside = (node, forward) => leximoryOutside(node, forward, block);
        const walk = (container, offset, forward, count) => {
          let node = container, visits = 0;
          if (node.nodeType !== Node.TEXT_NODE) {
            node = node.childNodes[forward ? offset : offset - 1] || outside(node, forward);
            offset = null;
          }
          while (node && visits++ < 4096) {
            if (node.nodeType === Node.TEXT_NODE) {
              const start = offset === null ? (forward ? 0 : node.length) : offset;
              const available = forward ? node.length - start : start;
              if (count <= available) return {node, offset: forward ? start + count : start - count};
              count -= available;
              node = outside(node, forward);
            } else if (node.nodeType === Node.ELEMENT_NODE && node.matches(leximoryExcluded)) {
              node = outside(node, forward);
            } else {
              node = (forward ? node.firstChild : node.lastChild) || outside(node, forward);
            }
            offset = null;
          }
          return null;
        };
        const point = (index) => index < 0 ? walk(range.startContainer, range.startOffset, false, -index)
          : index <= quoteLength ? walk(range.startContainer, range.startOffset, true, index)
          : walk(range.endContainer, range.endOffset, true, index - quoteLength);
        const numbers = [];
        for (const part of parts) {
          const start = point(part.start), end = point(part.end);
          if (!start || !end) return null;
          const found = document.createRange();
          found.setStart(start.node, start.offset); found.setEnd(end.node, end.offset);
          if (found.toString() !== part.text) return null;
          for (const rect of found.getClientRects()) {
            if (rect.width > 0 && rect.height > 0) numbers.push(rect.x + scrollX, rect.y + scrollY, rect.width, rect.height);
          }
        }
        return numbers;
        }
        function leximoryContext(range) {
        const block = leximoryBlock(range);
        if (!block) return null;
        const excluded = leximoryExcluded;
        const outside = (node, forward) => leximoryOutside(node, forward, block);
        // Walk from the selection boundaries. Never clone a paragraph or read its
        // complete text just to keep 1,200 characters of surrounding context.
        const read = (container, offset, forward, limit, selected = false) => {
          let node = container, result = '', visits = 0;
          if (node.nodeType !== Node.TEXT_NODE) {
            node = node.childNodes[forward ? offset : offset - 1] || outside(node, forward);
            offset = null;
          }
          while (node && result.length < limit && visits++ < 4096) {
            if (node.nodeType === Node.TEXT_NODE) {
              if (selected && range.comparePoint(node, 0) > 0) break;
              const start = offset === null ? (forward ? 0 : node.length) : offset;
              const end = selected && node === range.endContainer ? range.endOffset : node.length;
              const available = limit - result.length;
              const part = forward ? node.data.slice(start, Math.min(end, start + available))
                                   : node.data.slice(Math.max(0, start - available), start);
              result = forward ? result + part : part + result;
              if (selected && node === range.endContainer) break;
              node = outside(node, forward);
            } else if (node.nodeType === Node.ELEMENT_NODE && node.matches(excluded)) {
              node = outside(node, forward);
            } else {
              node = (forward ? node.firstChild : node.lastChild) || outside(node, forward);
            }
            offset = null;
          }
          return {text: result, exhausted: visits >= 4096};
        };
        const selected = read(range.startContainer, range.startOffset, true, 1025, true);
        const quote = selected.text;
        if (!quote.trim() || quote.length > 1024 || selected.exhausted) return null;
        const leading = read(range.startContainer, range.startOffset, false, 1200).text;
        const trailing = read(range.endContainer, range.endOffset, true, 1200).text;
        return {quote, context: leading + quote + trailing, offset: leading.length, url: location.href};
        }
        """
    /// The page's selected range, as a script expression.
    static let selectedRange = "(() => { const s = getSelection(); return s && !s.isCollapsed && s.rangeCount ? s.getRangeAt(0) : null; })()"
    static let selectionScript = contextFunction + """

        const selection = window.getSelection();
        if (!selection || selection.isCollapsed || !selection.rangeCount) return null;
        return leximoryContext(selection.getRangeAt(0));
        """

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context else { return }
        guard !super.canPerformAction(#selector(UIResponderStandardEditActions.cut(_:)), withSender: nil) else { return }
        ReadingSelectionMenu.removeUnrelatedActions(from: builder)
        // Each menu owns its snapshot. A late response from an older menu cannot
        // replace the selection used by a newer menu or a different document.
        let request = selectionRequest
        var capturedSelection: BrowserSelection?
        capture { [weak self] selection in
            guard self?.selectionRequest == request else { return }
            capturedSelection = selection
        }
        let action = UIAction(title: ReadingSelectionMenu.lookupTitle, image: ReadingSelectionMenu.lookupImage) { [weak self] _ in
            guard let self, selectionRequest == request else { return }
            let selected = Self.selectedRange
            if let capturedSelection { Task { _ = await self.lookUp(capturedSelection, modality: .finger, range: selected) } }
            else {
                capture { [weak self] selection in
                    guard let self, self.selectionRequest == request, let selection else { return }
                    Task { _ = await self.lookUp(selection, modality: .finger, range: selected) }
                }
            }
        }
        let searchAction = UIAction(title: BrowserSearchEngine.selected().name, image: UIImage(systemName: "magnifyingglass"), identifier: ReadingSelectionMenu.searchIdentifier, attributes: search == nil ? .disabled : []) { [weak self] _ in
            guard let self, selectionRequest == request else { return }
            if let capturedSelection { search?(capturedSelection.quote) }
            else {
                capture { [weak self] selection in
                    guard let self, self.selectionRequest == request, let selection else { return }
                    self.search?(selection.quote)
                }
            }
        }
        ReadingSelectionMenu.insertLearningActions([action], into: builder, trailingActions: [searchAction])
        let elements = builder.menu(for: .root)?.children ?? []
        builder.replaceChildren(ofMenu: .root) { _ in [] }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let script = "const s = getSelection(); if (!s || s.isCollapsed || !s.rangeCount) return null; const r = s.getRangeAt(0).getBoundingClientRect(); return {quote:s.toString(),rect:{x:r.x,y:r.y,width:r.width,height:r.height}};"
            guard let snapshot = try? await callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: Self.world) as? [String: Any],
                  let quote = snapshot["quote"] as? String, !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let value = snapshot["rect"] as? [String: Double], selectionRequest == request else { return }
            let scale = scrollView.zoomScale
            let rect = CGRect(x: value["x", default: 0] * scale, y: value["y", default: 0] * scale,
                              width: value["width", default: 0] * scale, height: value["height", default: 0] * scale)
            let nativeDictionary = ReadingSelectionMenu.nativeLookupActions(in: elements)
            let dictionary = UIAction(title: String(localized: "辞典"), image: ReadingSelectionMenu.dictionaryImage) { [weak self] _ in
                guard let self, self.selectionRequest == request else { return }
                self.presentDictionary(term: quote)
            }
            func replaceDictionary(_ element: UIMenuElement) -> UIMenuElement {
                if let menu = element as? UIMenu { return menu.replacingChildren(menu.children.map(replaceDictionary)) }
                return nativeDictionary.contains { $0 === element } ? dictionary : element
            }
            ReadingGlassMenu.present(from: self, rect: rect, elements: elements.map(replaceDictionary))
        }
    }
    private func presentDictionary(term: String) {
        guard window != nil else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController {
                guard controller.presentedViewController == nil else { return }
                let dictionary = UIReferenceLibraryViewController(term: term)
                dictionary.view.accessibilityIdentifier = "browser-dictionary"
                controller.present(dictionary, animated: true)
                return
            }
            responder = current.next
        }
    }
    private func capture(_ completion: @escaping (BrowserSelection?) -> Void) {
        Task { @MainActor in
            do {
                guard let value = try await callAsyncJavaScript(Self.selectionScript, arguments: [:], in: nil, contentWorld: Self.world),
                      JSONSerialization.isValidJSONObject(value) else {
                    Logger(subsystem: "com.leximory.reader", category: "browser").debug("Selection is outside readable webpage text")
                    completion(nil); return
                }
                let data = try JSONSerialization.data(withJSONObject: value)
                let selection = try JSONDecoder().decode(BrowserSelection.self, from: data)
                completion(selection)
            } catch {
                Logger(subsystem: "com.leximory.reader", category: "browser").error("Selection capture failed: code=\((error as NSError).code)")
                completion(nil)
            }
        }
    }
}

@MainActor @Observable final class TextBrowserModel: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let browsingDataWillClear = Notification.Name("Leximory.browsingDataWillClear")
    @ObservationIgnored let web: BrowserWebView
    @ObservationIgnored let adBlocker: BrowserAdBlocker
    private(set) var canReloadForBlocking = false
    @ObservationIgnored private var blockingLists: [WKContentRuleList] = []
    @ObservationIgnored private var policyRequest = UUID()
    @ObservationIgnored private var pendingReloadSafety = false
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var loading = false
    private(set) var isPDF = false
    private(set) var hasCommittedPage = false
    /// The web view still holds a page the person left from another context.
    /// Keep it hidden until the requested page replaces it.
    private(set) var concealsPreviousPage = false
    @ObservationIgnored private var concealedItem: WKBackForwardListItem?
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var navigationID = UUID()
    private(set) var pageColor: UIColor = .systemBackground
    /// 网页深色模式, as the switch in the address bar sets it.
    private(set) var darkMode = BrowserDarkMode.isEnabled
    /// The page now showing is inverted by 网页深色模式.
    private(set) var pageInverted = false
    var error: BrowserLoadFailure?
    var externalURL: URL?
    @ObservationIgnored private var requestedURL: URL?
    var recoveryURL: URL? {
        if let error { return error.url }
        return url
    }
    @ObservationIgnored var committed: ((WKBackForwardListItem) -> Void)?
    @ObservationIgnored var historyChanged: (() -> Void)?
    @ObservationIgnored var historyGesture: ((URL) -> Bool)?
    @ObservationIgnored var navigationBegan: (() -> Void)?
    @ObservationIgnored private var pendingScroll: (navigation: WKNavigation, offset: CGFloat, waitsForPageLoad: Bool)?
    @ObservationIgnored private var currentNavigation: WKNavigation?
    @ObservationIgnored private var inAppRequest: URLRequest?
    @ObservationIgnored private var searchNavigation: WKNavigation?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var pdfDownload: BrowserPDFDownload?

    override convenience init() { self.init(websiteDataStore: .default()) }

    init(websiteDataStore: WKWebsiteDataStore, adBlocker: BrowserAdBlocker = .shared) {
        self.adBlocker = adBlocker
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore
        configuration.defaultWebpagePreferences.preferredContentMode = UIDevice.current.userInterfaceIdiom == .phone ? .mobile : .desktop
        // No app credentials or native message handlers are exposed to websites. 网页深色模式
        // reports from its own content world, which pages cannot reach.
        configuration.userContentController.addUserScript(BrowserDarkMode.script(enabled: BrowserDarkMode.isEnabled))
        web = BrowserWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(BrowserDarkModeMessages(self), contentWorld: BrowserDarkMode.world, name: BrowserDarkMode.messageName)
        BrowserSemanticSelection.shared.preload()
        if ScribbleLookupPreference.isSupported {
            let scribble = WebScribbleLookup.webpage(web)
            scribble.prepare = { [weak web] in
                guard let web else { return }
                ReadingGlassMenu.dismiss(from: web)
                web.expressionMark.clear()
                Task { _ = try? await web.callAsyncJavaScript("getSelection()?.removeAllRanges()", arguments: [:], in: nil, contentWorld: BrowserWebView.world) }
            }
            web.scribble = scribble
        }
        web.search = { [weak self] query in self?.search(query) }
        web.customUserAgent = Self.safariUserAgent(idiom: UIDevice.current.userInterfaceIdiom)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isFindInteractionEnabled = true
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.contentInset.bottom = 80
        Task { try? await adBlocker.currentPolicy() }
        observations = [
            web.observe(\.url, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.updateHistory() } },
            web.observe(\.title, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            web.observe(\.isLoading, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            web.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.updateHistory() } },
            web.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.updateHistory() } },
            web.observe(\.themeColor, options: [.initial, .new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            web.observe(\.underPageBackgroundColor, options: [.initial, .new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
        ]
    }
    static func address(_ input: String) -> URL? {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !input.contains(where: \.isWhitespace),
              let url = URL(string: encodingInvalidCharacters(input.contains("://") ? input : "https://" + input)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    /// Percent-encodes what a URL cannot contain after its authority while keeping existing escapes,
    /// as browsers do. Foundation would otherwise re-encode every `%` once any character needs
    /// encoding, so a readable `?q=中%20文` would become `%E4%B8%AD%2520…`. The host is left to
    /// Foundation, which applies IDNA.
    private static func encodingInvalidCharacters(_ address: String) -> String {
        guard let separator = address.range(of: "://") else { return address }
        let afterScheme = address[separator.upperBound...]
        let restStart = afterScheme.firstIndex(where: { "/?#".contains($0) }) ?? afterScheme.endIndex
        let rest = Array(afterScheme[restStart...].unicodeScalars)
        var encoded = String(address[..<restStart])
        for (index, scalar) in rest.enumerated() {
            if scalar == "%" {
                let escape = index + 2 < rest.count && rest[index + 1].properties.isASCIIHexDigit && rest[index + 2].properties.isASCIIHexDigit
                encoded += escape ? "%" : "%25"
            } else if scalar.isASCII && scalar.value > 0x20 && scalar.value < 0x7F && !"\"<>[\\]^`{|}".unicodeScalars.contains(scalar) {
                encoded.unicodeScalars.append(scalar)
            } else {
                encoded += String(scalar).utf8.map { String(format: "%%%02X", $0) }.joined()
            }
        }
        return encoded
    }
    static func destination(_ input: String, engine: BrowserSearchEngine = .bing) -> URL? {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }
        if input.contains("://") { return address(input) }
        if ["javascript:", "data:", "file:", "about:", "http:", "https:"].contains(where: { input.lowercased().hasPrefix($0) }) { return nil }
        if let url = address(input), let host = url.host,
           host.contains(".") || host == "localhost" || host.contains(":") { return url }
        return searchURL(input, engine: engine)
    }
    static func searchURL(_ query: String, engine: BrowserSearchEngine? = nil) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let engine = engine ?? BrowserSearchEngine.selected()
        var search = URLComponents(string: engine.endpoint)!
        search.queryItems = [URLQueryItem(name: engine.queryParameter, value: query)]
        return search.url
    }
    func search(_ query: String) {
        guard let url = Self.searchURL(query) else { return }
        load(url, animateSearch: true)
    }
    static func safariUserAgent(idiom: UIUserInterfaceIdiom, version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> String {
        let safari = "\(version.majorVersion).\(version.minorVersion)"
        let engine = "AppleWebKit/605.1.15 (KHTML, like Gecko)"
        if idiom == .phone {
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) \(engine) Version/\(safari) Mobile/15E148 Safari/604.1"
        }
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) \(engine) Version/\(safari) Safari/605.1.15"
    }
    static func allowsNavigation(_ url: URL, mainFrame: Bool) -> Bool {
        if address(url.absoluteString) != nil { return true }
        if url.absoluteString == "about:blank" { return true }
        return !mainFrame && ["about", "blob", "data"].contains(url.scheme?.lowercased() ?? "")
    }
    var domain: String {
        let host = url?.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
    func load(_ url: URL, offset: CGFloat? = nil, animateSearch: Bool = false) {
        error = nil
        requestedURL = url
        let navigation = loadInBrowser(URLRequest(url: url))
        currentNavigation = navigation
        if let navigation, let offset { pendingScroll = (navigation, offset, false) }
        else { pendingScroll = nil }
        searchNavigation = animateSearch ? navigation : nil
    }
    @discardableResult private func loadInBrowser(_ request: URLRequest) -> WKNavigation? {
        policyRequest = UUID()
        inAppRequest = request
        return web.load(request)
    }
    func reload() {
        if let failedURL = error?.url {
            load(failedURL)
        } else {
            error = nil
            currentNavigation = web.reload()
        }
    }
    var scrollPosition: CGFloat {
        if let pendingScroll, !pendingScroll.waitsForPageLoad { return pendingScroll.offset }
        return web.scrollView.contentOffset.y
    }
    func go(to item: WKBackForwardListItem, offset: CGFloat?) -> WKNavigation? {
        error = nil
        requestedURL = item.url
        let navigation = web.go(to: item)
        currentNavigation = navigation
        // In-page traversals leave scroll restoration to WebKit and the site.
        if let navigation, let offset { pendingScroll = (navigation, offset, true) }
        else { pendingScroll = nil }
        return navigation
    }
    func restoreScrollPosition(_ offset: CGFloat) {
        if error?.url != web.url { error = nil }
        if web.isLoading, let currentNavigation { pendingScroll = (currentNavigation, offset, false) }
        else {
            requestedURL = web.url
            pendingScroll = nil
            web.scrollView.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        }
    }
    /// Call before a navigation that enters the browser from a non-webpage context.
    func concealPreviousPage() {
        guard let item = web.backForwardList.currentItem else { return }
        concealedItem = item
        concealsPreviousPage = true
    }
    private func revealPage() {
        concealedItem = nil
        concealsPreviousPage = false
    }
    static func clearBrowsingData(in store: WKWebsiteDataStore = .default(), preferences: UserDefaults = .standard) async {
        if preferences === UserDefaults.standard { BrowserAdBlocker.shared.clearExceptions() }
        else { BrowserAdBlocker.clearExceptions(in: preferences) }
        // Drop every browser's page and back/forward list before clearing shared website storage.
        NotificationCenter.default.post(name: browsingDataWillClear, object: nil)
        for key in preferences.dictionaryRepresentation().keys where key.hasPrefix("browser.last-page.") {
            preferences.removeObject(forKey: key)
        }
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
    private func update() {
        // Same-document traversals never commit; reveal once the history moves on.
        if concealsPreviousPage, web.backForwardList.currentItem !== concealedItem { revealPage() }
        url = web.url; title = web.title ?? ""; loading = web.isLoading
        canGoBack = web.canGoBack; canGoForward = web.canGoForward
        // While inverted, the area past the page is set to match it, and the page's theme color
        // is inverted with it.
        pageColor = pageInverted ? web.themeColor.map(BrowserDarkMode.inverted) ?? web.underPageBackgroundColor
                                 : web.themeColor ?? web.underPageBackgroundColor
        web.backgroundColor = pageColor
        web.scrollView.backgroundColor = pageColor
    }
    private func updateHistory() {
        update()
        historyChanged?()
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        currentNavigation = navigation
        externalURL = nil
        if pendingScroll?.navigation === navigation { pendingScroll?.waitsForPageLoad = false }
        else { pendingScroll = nil }
        pdfDownload?.cancel()
        isPDF = false
        web.invalidateSelection()
        webView.findInteraction?.dismissFindNavigator()
        navigationBegan?()
        navigationID = UUID(); error = nil; update()
    }
    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        update()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        update()
        if let item = webView.backForwardList.currentItem { committed?(item) }
        if let pendingScroll, pendingScroll.navigation === navigation, !pendingScroll.waitsForPageLoad {
            Task { @MainActor [weak self] in
                guard let self, self.pendingScroll?.navigation === navigation else { return }
                let top = (pendingScroll.offset + webView.scrollView.adjustedContentInset.top) / webView.scrollView.zoomScale
                _ = try? await webView.callAsyncJavaScript("""
                    await new Promise(requestAnimationFrame);
                    window.scrollTo({left: 0, top, behavior: 'instant'});
                    """, arguments: ["top": top], in: nil, contentWorld: .world(name: "LeximoryBrowserPosition"))
                guard self.pendingScroll?.navigation === navigation else { return }
                webView.scrollView.setContentOffset(CGPoint(x: 0, y: pendingScroll.offset), animated: false)
                self.pendingScroll = nil
            }
        }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasCommittedPage = true
        revealPage()
        canReloadForBlocking = pendingReloadSafety
        update()
        if let item = webView.backForwardList.currentItem { committed?(item) }
        if let searchNavigation, navigation === searchNavigation {
            self.searchNavigation = nil
            guard webView.window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
            let transition = CATransition()
            transition.type = .push
            transition.subtype = webView.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .fromLeft : .fromRight
            transition.duration = 0.3
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            webView.layer.add(transition, forKey: "searchNavigation")
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { failed(error, navigation: navigation) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { failed(error, navigation: navigation) }
    private func failed(_ error: any Error, navigation: WKNavigation?) {
        if let currentNavigation, let navigation, currentNavigation !== navigation { return }
        if pendingScroll?.navigation === navigation { pendingScroll = nil }
        let failure = error as NSError
        guard failure.domain != NSURLErrorDomain || failure.code != NSURLErrorCancelled else { return }
        Logger(subsystem: "com.leximory.reader", category: "browser").error("Navigation failed: host=\(self.web.url?.host ?? "unknown", privacy: .private) domain=\(failure.domain, privacy: .public) code=\(failure.code)")
        self.error = BrowserLoadFailure(error, fallbackURL: requestedURL ?? web.url); update()
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageInverted(false, background: .white, from: webView)
        webView.reload()
    }
    func setDarkMode(_ enabled: Bool) {
        guard darkMode != enabled else { return }
        darkMode = enabled
        UserDefaults.standard.set(enabled, forKey: BrowserDarkMode.key)
        let controller = web.configuration.userContentController
        // 网页深色模式 is the browser's only user script.
        controller.removeAllUserScripts()
        controller.addUserScript(BrowserDarkMode.script(enabled: enabled))
        Task { _ = try? await web.callAsyncJavaScript(BrowserDarkMode.update, arguments: ["enabled": enabled], in: nil, contentWorld: BrowserDarkMode.world) }
    }
    /// The page reports whether it is inverted, with its own background, which the area past the
    /// page matches while it is.
    func pageInverted(_ inverted: Bool, background: UIColor, from webView: WKWebView?) {
        guard webView === web else { return }
        web.underPageBackgroundColor = inverted ? BrowserDarkMode.inverted(background) : nil
        pageInverted = inverted
        update()
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let destination = navigationAction.request.url else { return .cancel }
        let mainFrame = navigationAction.targetFrame?.isMainFrame != false
        guard Self.allowsNavigation(destination, mainFrame: mainFrame) else {
            if mainFrame, navigationAction.navigationType == .linkActivated,
               let scheme = destination.scheme?.lowercased(),
               !["javascript", "file", "data", "blob", "about"].contains(scheme) {
                externalURL = destination
            }
            return .cancel
        }
        let method = navigationAction.request.httpMethod ?? "GET"
        let requestedByApp = navigationAction.navigationType == .other
            && inAppRequest?.url == destination && (inAppRequest?.httpMethod ?? "GET") == method
        if requestedByApp { inAppRequest = nil }
        let pageDirected = navigationAction.navigationType == .linkActivated
            || navigationAction.navigationType == .other && navigationAction.sourceFrame.request.url?.host != nil
        if mainFrame, Self.address(destination.absoluteString) != nil,
           navigationAction.targetFrame == nil || navigationAction.sourceFrame.request.url?.host != destination.host,
           pageDirected,
           ["GET", "HEAD"].contains(method), !requestedByApp {
            // A native load keeps HTTPS universal links in WebKit. Allowing the
            // original webpage navigation lets WebKit launch an associated app.
            pendingScroll = nil; error = nil
            currentNavigation = loadInBrowser(navigationAction.request)
            return .cancel
        }
        if navigationAction.navigationType == .backForward, navigationAction.targetFrame?.isMainFrame != false,
           historyGesture?(destination) == true { return .cancel }
        if navigationAction.targetFrame?.isMainFrame == true {
            let request = UUID()
            policyRequest = request
            for attempt in 0..<2 {
                do {
                    let policy = try await adBlocker.currentPolicy()
                    guard policyRequest == request else { return .cancel }
                    installBlocking(policy)
                    break
                } catch {
                    guard policyRequest == request else { return .cancel }
                    if attempt == 1 {
                        Logger(subsystem: "com.leximory.reader", category: "browser").error("Ad rules could not be prepared; preserving available browser rules")
                    }
                }
            }
            pendingReloadSafety = navigationAction.request.httpMethod == "GET"
                && navigationAction.navigationType != .formSubmitted && navigationAction.navigationType != .formResubmitted
            requestedURL = destination
        }
        return .allow
    }
    func installBlocking(_ policy: BrowserBlockingPolicy) {
        let controller = web.configuration.userContentController
        for list in blockingLists { controller.remove(list) }
        for list in policy.lists { controller.add(list) }
        blockingLists = policy.lists
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame {
            isPDF = navigationResponse.response.mimeType?.lowercased() == "application/pdf"
        }
        if navigationResponse.isForMainFrame, let response = navigationResponse.response as? HTTPURLResponse {
            Logger(subsystem: "com.leximory.reader", category: "browser").info("Page response: host=\(response.url?.host ?? "unknown", privacy: .private) status=\(response.statusCode)")
        }
        return .allow
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, Self.address(url.absoluteString) != nil {
            pendingScroll = nil; error = nil
            currentNavigation = loadInBrowser(navigationAction.request)
        }
        return nil
    }
}

struct BrowserArticleDraft: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let content: String
    var sourceFolderID: String? = nil
    var extractionFailed = false
}

extension TextBrowserModel {
    func pdfFile() async throws -> BrowserEbookFile {
        guard isPDF, let url else { throw URLError(.cancelled) }
        let navigation = navigationID
        return try await MutationRetry.run { @MainActor in
            guard navigation == self.navigationID else { throw URLError(.cancelled) }
            let download = BrowserPDFDownload()
            self.pdfDownload?.cancel()
            self.pdfDownload = download
            defer { if self.pdfDownload === download { self.pdfDownload = nil } }
            let file = try await download.file(from: self.web, url: url)
            guard navigation == self.navigationID else { throw URLError(.cancelled) }
            return file
        }
    }

    func extractArticle() async throws -> BrowserArticleDraft {
        guard let url, let resource = Bundle.main.url(forResource: "defuddle", withExtension: "js") else { throw URLError(.cannotParseResponse) }
        let source = try String(contentsOf: resource, encoding: .utf8)
        let navigation = navigationID
        let script = source + """
        \nconst result = new globalThis.Defuddle(document.cloneNode(true), {url: location.href, removeImages: true}).parse();
        const article = new DOMParser().parseFromString(result.content || '', 'text/html');
        article.querySelectorAll('img,picture,source,svg,image').forEach(image => image.remove());
        return {title: result.title || document.title, content: globalThis.Defuddle.createMarkdownContent(article.body.innerHTML, location.href)};
        """
        let value = try await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .world(name: "LeximoryArticleExtraction"))
        guard navigation == navigationID else { throw URLError(.cancelled) }
        guard let payload = value as? [String: String], let content = payload["content"] else { throw URLError(.cannotParseResponse) }
        let extractedTitle = (payload["title"] ?? title).trimmingCharacters(in: .whitespacesAndNewlines)
        return BrowserArticleDraft(url: url, title: extractedTitle.isEmpty ? url.host ?? String(localized: "网页") : extractedTitle,
            content: ArticleMarkdownDocument.strippingLinks(content), extractionFailed: content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

struct BrowserWebContent: UIViewRepresentable {
    let model: TextBrowserModel
    var reservesBottomControls = true
    func makeUIView(context: Context) -> BrowserWebView { model.web }
    func updateUIView(_ uiView: BrowserWebView, context: Context) {
        uiView.accessibilityElementsHidden = model.error != nil && !model.hasCommittedPage
        let bottomInset: CGFloat = reservesBottomControls ? 80 : 0
        if uiView.scrollView.contentInset.bottom != bottomInset {
            uiView.scrollView.contentInset.bottom = bottomInset
        }
    }
    static func dismantleUIView(_ uiView: BrowserWebView, coordinator: ()) {
        uiView.stopLoading(); uiView.lookup = nil
    }
}
