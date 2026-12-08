import SwiftUI
import LeximoryCore

struct TextBrowserScreen: View {
    @ScaledMetric(relativeTo: .subheadline) private var addressTextSize = LeximoryTypography.addressSize
    let client: MobileClient
    var bookmarkID: String? = nil
    var initialURL: String? = nil
    var sessionKey: String? = nil
    var homeURL: String? = nil
    var sharedBrowser: TextBrowserModel? = nil
    var showsControls = true
    var restoresSession = true
    var close: (() -> Void)? = nil
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.browserActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var chrome
    @State private var opened = false
    @State private var addressEditor = BrowserAddressEditor()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var localBrowser = BrowserModelStorage()
    private var browser: TextBrowserModel { sharedBrowser ?? localBrowser.model }
    @State private var address = ""
    @AppStorage("browser.searchEngine") private var searchEngine = BrowserSearchEngine.bing
    @State private var editingAddress = false
    @State private var settings = false
    @State private var adBlockingSettings = false
    @State private var settingsFromDefinition = false
    @State private var savingBookmark = false
    @State private var definition: DefinitionPresentation?
    @State private var selectedLibraryID: String?
    @State private var selectedDomain = ""
    @State private var openingAttempt = 0
    @State private var lastSelection: BrowserSelection?
    @State private var confirmingClear = false
    @State private var clearingData = false

    var body: some View {
        Group {
            if active { page }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { rememberPage() } }
        .onChange(of: active) { _, active in
            if !active { finishEditing() }
        }
        .onReceive(NotificationCenter.default.publisher(for: TextBrowserModel.browsingDataWillClear)) { _ in
            guard sharedBrowser == nil else { return }
            finishEditing()
            browser.web.stopLoading()
            browser.web.lookup = nil
            localBrowser = BrowserModelStorage()
            browser.web.lookup = { selection in define(selection) }
            opened = true
            address = ""
            definition = nil
            lastSelection = nil
        }
    }
    private var controlsAtTop: Bool { false }
    private var showsFailurePage: Bool { browser.error != nil && (!browser.hasCommittedPage || browser.concealsPreviousPage) }
    private var page: some View {
        ZStack(alignment: .top) {
            BrowserWebContent(model: browser, reservesBottomControls: !controlsAtTop).frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard)
                .backgroundExtensionEffect(isEnabled: controlsAtTop)
                .opacity(browser.concealsPreviousPage ? 0 : 1)
                .accessibilityHidden(showsFailurePage || browser.concealsPreviousPage)
                .allowsHitTesting(!showsFailurePage && !browser.concealsPreviousPage)
            if browser.concealsPreviousPage && browser.loading && browser.error == nil {
                ProgressView().padding(20).glassEffect(.regular, in: .circle)
                    .accessibilityLabel("正在打开")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if sharedBrowser == nil && browser.url == nil && browser.error == nil && !browser.loading && !editingAddress {
                LeximoryUnavailableView("浏览网页", systemImage: "globe", message: "输入网址或关键词，阅读时选中文字即可猫忆查。")
                    .frame(maxHeight: .infinity)
            }
            if let error = browser.error, showsFailurePage {
                BrowserLoadFailureView(failure: error, openExternally: { browser.externalURL = $0 }) {
                    if error.url == nil { browser.error = nil; opened = false; openingAttempt += 1 }
                    else { browser.reload() }
                }
            }
            if editingAddress {
                Color.black.opacity(0.12).ignoresSafeArea()
                    .onTapGesture { finishEditing() }
                    .transition(.opacity)
            }
            if let definition {
                DefinitionTopTray(item: definition, client: client, language: "English") {
                    self.definition = nil
                    lastSelection = nil
                }
                    .id(definition.id)
            }
        }
        .background(Color(uiColor: showsFailurePage || browser.concealsPreviousPage ? .systemBackground : browser.pageColor).ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            if showsControls && controlsAtTop {
                controls.padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .overlay(alignment: .bottom) {
            if showsControls && !controlsAtTop {
                controls.padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(bookmarkID == nil ? .visible : .hidden, for: .tabBar)
        .alert("未能打开网页", isPresented: Binding(
            get: { browser.error != nil && !showsFailurePage },
            set: { if !$0 { browser.error = nil } }
        ), presenting: browser.error) { failure in
            Button("重试") {
                if let url = failure.url { browser.load(url) }
                else { browser.reload() }
            }
            Button("取消", role: .cancel) { }
        } message: { failure in Text(failure.message) }
        .modifier(ExternalLinkConfirmation(url: Binding(get: { browser.externalURL }, set: { browser.externalURL = $0 })))
        .sheet(isPresented: $settings) {
            BrowserPreferencesView(client: client, domain: browser.domain, bookmarkMode: bookmarkID != nil,
                selectedLibraryID: selectedLibraryID) { libraryID in
                    selectedLibraryID = libraryID; selectedDomain = browser.domain
                    if settingsFromDefinition, definition != nil, let lastSelection { define(lastSelection) }
                }
        }
        .sheet(isPresented: $savingBookmark) {
            BrowserBookmarkSheet(client: client, url: browser.url?.absoluteString ?? "")
        }
        .sheet(isPresented: $adBlockingSettings) {
            BrowserAdBlockingSettings(blocker: browser.adBlocker, browser: browser)
        }
        .confirmationDialog("清除所有浏览数据？", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("清除浏览数据", role: .destructive) {
                Task {
                    clearingData = true
                    await TextBrowserModel.clearBrowsingData()
                    clearingData = false
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除浏览记录、Cookie 和网站数据，并退出网站登录。书签和词汇会保留。")
        }
        .task(id: openingAttempt) {
            browser.web.lookup = { selection in define(selection) }
            guard !opened else { return }
            opened = true
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--browser-chrome-fixture") {
                let paragraphs = String(repeating: "<p>We followed the river through the forest, watching the light change beneath the trees.</p>", count: 25)
                browser.web.loadHTMLString("<html><head><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"></head><body style=\"font:20px/1.7 Georgia;margin:24px\"><header style=\"position:fixed;top:0;left:0;right:0;background:white;height:40px\">Important page controls</header><h1 style=\"margin-top:64px\">A quiet forest</h1>\(paragraphs)</body></html>", baseURL: URL(string: "https://browser-fixture.invalid"))
                return
            }
            #endif
            guard sharedBrowser == nil else { return }
            if let initialURL, let url = TextBrowserModel.address(initialURL) { browser.load(url) }
            else if let bookmarkID {
                do {
                    let details = try await client.documentDetails(textID: bookmarkID)
                    guard !Task.isCancelled else { return }
                    guard let url = details.text.bookmarkURL.flatMap(TextBrowserModel.address) else {
                        browser.error = BrowserLoadFailure(message: "书签网址无法打开，请检查书签地址。"); return
                    }
                    browser.load(url)
                } catch { browser.error = BrowserLoadFailure(message: "书签暂时无法打开，请稍后再试。") }
            } else if restoresSession, let saved = savedPage, let url = TextBrowserModel.address(saved.url) {
                browser.load(url, offset: saved.offset)
            } else if let homeURL, let url = TextBrowserModel.address(homeURL) {
                browser.load(url)
            }
        }
        .onChange(of: browser.url) { _, _ in rememberPage() }
        .onChange(of: browser.navigationID) { _, _ in
            definition = nil; lastSelection = nil
            browser.web.lookup = { selection in define(selection) }
        }
        .onChange(of: bookmarkID) { _, _ in
            definition = nil; lastSelection = nil
            browser.web.lookup = { selection in define(selection) }
        }
        .onChange(of: browser.domain) { _, domain in
            if domain != selectedDomain { selectedLibraryID = nil }
        }
        .onDisappear { rememberPage(); browser.web.stopLoading() }
    }
    private var motion: Animation? {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.86)
    }
    private var controls: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if !editingAddress {
                    if bookmarkID != nil {
                        Button { if let close { close() } else { dismiss() } } label: { chromeIcon("xmark") }
                            .buttonStyle(.plain).accessibilityLabel("关闭")
                            .glassEffectID("close", in: chrome)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                    if browser.canGoBack {
                        Button { browser.web.goBack() } label: { chromeIcon("chevron.left") }
                            .buttonStyle(.plain).accessibilityLabel("后退")
                            .glassEffectID("back", in: chrome)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                addressControl
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("address", in: chrome)
                if editingAddress {
                    Button("取消") { finishEditing() }
                        .interfaceFont(.subheadline).frame(minWidth: 44, minHeight: 48)
                        .padding(.horizontal, 8).buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID("options", in: chrome)
                } else {
                    Menu {
                        if let url = browser.recoveryURL {
                            Section {
                                ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
                                Button("存为书签", systemImage: "bookmark") { savingBookmark = true }
                                Button("在 Safari 中打开", systemImage: "safari") { browser.externalURL = url }
                            }
                        }
                        if bookmarkID == nil {
                            Section {
                                Button("词汇收藏设置", systemImage: "book.closed") {
                                    settingsFromDefinition = false
                                    settings = true
                                }
                                    .disabled(browser.url == nil)
                            }
                        }
                        Section {
                            Button(browser.loading ? "停止" : "重新加载", systemImage: browser.loading ? "xmark" : "arrow.clockwise") {
                                if browser.loading { browser.web.stopLoading() } else { browser.reload() }
                            }.disabled(browser.recoveryURL == nil)
                            if browser.canGoForward {
                                Button("前进", systemImage: "chevron.right") { browser.web.goForward() }
                            }
                        }
                        Section {
                            Button("广告拦截", systemImage: "hand.raised") { adBlockingSettings = true }
                                .accessibilityIdentifier("browser-ad-blocking")
                        }
                        Section {
                            Button(role: .destructive) { confirmingClear = true } label: {
                                Label {
                                    Text("清除浏览数据")
                                } icon: {
                                    Image(uiImage: UIImage(systemName: "trash")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal) ?? UIImage())
                                }
                            }
                        }
                    } label: { chromeIcon("ellipsis") }
                        .buttonStyle(.plain).accessibilityLabel("网页选项")
                        .glassEffectID("options", in: chrome)
                }
            }
        }.frame(maxWidth: 640).tint(.primary).disabled(clearingData)
            .animation(motion, value: editingAddress)
            .animation(motion, value: browser.canGoBack)
    }
    private var addressControl: some View {
        HStack(spacing: 8) {
            if editingAddress {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                BrowserAddressField(address: address, editor: addressEditor, submit: openAddress, search: { query in
                    finishEditing()
                    browser.web.search?(query)
                })
                    .frame(maxWidth: .infinity).frame(height: 48)
            } else {
                Button {
                    address = browser.url.map(BrowserAddressDisplay.editable) ?? ""
                    withAnimation(motion) { editingAddress = true }
                } label: {
                    HStack(spacing: 8) {
                        if browser.loading { ProgressView().controlSize(.small) }
                        else { Image(systemName: "globe").foregroundStyle(.secondary) }
                        Text(LeximoryTypography.addressText(browser.url.flatMap(BrowserAddressDisplay.host) ?? "输入网址或搜索", size: addressTextSize)).lineLimit(1)
                    }.frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityLabel("地址").accessibilityIdentifier("browser-address")
            }
        }.addressFont().frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 14)
            .foregroundStyle(.primary)
    }
    private func chromeIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .medium))
            .foregroundStyle(.primary).frame(width: 48, height: 48)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(Circle())
    }
    private func finishEditing() {
        addressEditor.field?.wantsFocus = false
        addressEditor.field?.resignFirstResponder()
        withAnimation(motion) { editingAddress = false }
    }
    private func openAddress() {
        guard let url = TextBrowserModel.destination(addressEditor.field?.text ?? address, engine: searchEngine) else { return }
        finishEditing()
        browser.load(url)
    }
    private var savedPage: BrowserSession? {
        guard let sessionKey, let data = UserDefaults.standard.data(forKey: "browser.last-page." + sessionKey) else { return nil }
        return try? JSONDecoder().decode(BrowserSession.self, from: data)
    }
    private func rememberPage() {
        guard bookmarkID == nil, let sessionKey, let url = browser.url else { return }
        let page = BrowserSession(url: url.absoluteString, offset: browser.web.scrollView.contentOffset.y)
        if let data = try? JSONEncoder().encode(page) {
            UserDefaults.standard.set(data, forKey: "browser.last-page." + sessionKey)
        }
    }
    private func define(_ selection: BrowserSelection) {
        guard !browser.loading, browser.error == nil else { return }
        lastSelection = selection
        definition = DefinitionPresentation(source: .webpage(id: UUID(), selection: selection,
            bookmarkID: bookmarkID, libraryID: nil), definition: nil, sourceTitle: RecentWebpage.normalizedTitle(browser.title))
    }

}

struct BrowserAddressField: UIViewRepresentable {
    let address: String
    let editor: BrowserAddressEditor
    let submit: () -> Void
    var search: ((String) -> Void)? = nil
    var draftChanged: ((String) -> Void)? = nil
    var editingEnded: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> BrowserURLTextField {
        let field = BrowserURLTextField()
        field.tintColor = .systemBlue
        editor.field = field
        field.delegate = context.coordinator
        field.placeholder = "输入网址或搜索"
        field.font = LeximoryTypography.addressUI
        field.text = address
        field.adjustsFontForContentSizeCategory = true
        field.keyboardType = .default
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = .search
        field.enablesReturnKeyAutomatically = true
        field.clearButtonMode = .whileEditing
        field.accessibilityIdentifier = "browser-address-input"
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }
    func updateUIView(_ field: BrowserURLTextField, context: Context) {
        context.coordinator.parent = self
        // UIKit owns text, selection, and composition until editing ends.
        if !field.isFirstResponder, field.markedTextRange == nil, field.text != address {
            field.text = address
        }
    }
    static func dismantleUIView(_ field: BrowserURLTextField, coordinator: Coordinator) {
        field.wantsFocus = false
        field.resignFirstResponder()
    }
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: BrowserAddressField
        init(_ parent: BrowserAddressField) { self.parent = parent }
        @objc func changed(_ field: UITextField) {
            let draft = field.text
            // Publish suggestions after the edit transaction without writing back
            // into the keyboard's text storage or selection.
            DispatchQueue.main.async { [weak field] in
                guard let field, field.isFirstResponder, field.markedTextRange == nil, field.text == draft else { return }
                self.parent.draftChanged?(field.text ?? "")
            }
        }
        func textFieldDidBeginEditing(_ field: UITextField) {
            let initialText = field.text
            DispatchQueue.main.async { [weak field] in
                guard let field, field.isFirstResponder, field.markedTextRange == nil, field.text == initialText else { return }
                field.selectAll(nil)
            }
        }
        func textFieldDidEndEditing(_ textField: UITextField) {
            guard let field = textField as? BrowserURLTextField, field.wantsFocus else { return }
            parent.editingEnded?()
        }
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.submit()
            return false
        }
        func textField(_ textField: UITextField, editMenuForCharactersIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let text = (textField.text ?? "") as NSString
            let native = ReadingSelectionMenu.removingSystemSearchActions(suggestedActions)
            guard range.location <= text.length, range.length <= text.length - range.location else { return UIMenu(children: native) }
            return UIMenu(children: native + [ReadingSelectionMenu.searchAction(query: text.substring(with: range), perform: parent.search)])
        }
    }
}

final class BrowserURLTextField: UITextField {
    var wantsFocus = true
    private var applyingTypography = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(applyTypography), for: .editingChanged)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (field: BrowserURLTextField, _: UITraitCollection) in
            field.applyTypography()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var text: String? {
        didSet { applyTypography() }
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        withCompositionFont(for: markedText) {
            super.setMarkedText(markedText, selectedRange: selectedRange)
        }
    }

    override func setAttributedMarkedText(_ markedText: NSAttributedString?, selectedRange: NSRange) {
        withCompositionFont(for: markedText?.string) {
            super.setAttributedMarkedText(markedText, selectedRange: selectedRange)
        }
    }

    private func withCompositionFont(for markedText: String?, update: () -> Void) {
        guard let markedText, !markedText.isEmpty,
              let replacement = markedTextRange ?? selectedTextRange else {
            update()
            return
        }
        let start = offset(from: beginningOfDocument, to: replacement.start)
        let length = offset(from: replacement.start, to: replacement.end)
        let pending = ((text ?? "") as NSString).replacingCharacters(in: NSRange(location: start, length: length), with: markedText)
        let styled = LeximoryTypography.addressInput(pending, size: addressPointSize)

        // UITextField lays out the marked edit using its typing font.
        let previousTypingAttributes = typingAttributes
        var composingAttributes = previousTypingAttributes ?? [:]
        composingAttributes[.font] = styled.attribute(.font, at: start, effectiveRange: nil)
        typingAttributes = composingAttributes
        update()
        typingAttributes = previousTypingAttributes
    }

    override func unmarkText() {
        super.unmarkText()
        applyTypography()
    }

    private var addressPointSize: CGFloat {
        UIFontMetrics(forTextStyle: .subheadline).scaledValue(for: LeximoryTypography.addressSize, compatibleWith: traitCollection)
    }

    @objc private func applyTypography() {
        // Never replace the keyboard's marked text during Chinese/Japanese composition.
        guard !applyingTypography, markedTextRange == nil else { return }
        applyingTypography = true
        defer { applyingTypography = false }
        let size = addressPointSize
        let styled = LeximoryTypography.addressInput(text ?? "", size: size)
        let current = attributedText ?? NSAttributedString(string: "")
        let formatted = NSMutableAttributedString(attributedString: current)
        var changed = false
        styled.enumerateAttribute(.font, in: NSRange(location: 0, length: styled.length)) { value, range, _ in
            let expected = value as! UIFont
            current.enumerateAttribute(.font, in: range) { value, run, _ in
                let existing = value as? UIFont
                if existing?.fontDescriptor != expected.fontDescriptor {
                    formatted.addAttribute(.font, value: expected, range: run)
                    changed = true
                }
            }
        }
        if changed {
            let selection = selectedTextRange
            attributedText = formatted
            if let selection { selectedTextRange = selection }
        }
        if let placeholder {
            let styledPlaceholder = NSMutableAttributedString(attributedString:
                LeximoryTypography.addressInput(placeholder, size: size))
            styledPlaceholder.addAttribute(.foregroundColor, value: UIColor.placeholderText,
                                           range: NSRange(location: 0, length: styledPlaceholder.length))
            attributedPlaceholder = styledPlaceholder
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wantsFocus, self.window != nil, !self.isFirstResponder else { return }
            self.becomeFirstResponder()
        }
    }
}

final class BrowserAddressEditor {
    weak var field: BrowserURLTextField?
}

struct BrowserSession: Codable {
    let url: String
    let offset: CGFloat
}

struct BrowserLoadFailureView: View {
    let failure: BrowserLoadFailure
    let openExternally: (URL) -> Void
    let retry: () -> Void

    private var heading: Text {
        if let host = failure.url?.host {
            Text("未能打开 \(Text(host).fontWeight(.regular))")
        } else {
            Text("网页未能打开")
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                ContentUnavailableView {
                    Label { heading } icon: { Image(systemName: "globe") }
                } description: {
                    Text(failure.message)
                } actions: {
                    VStack(spacing: 8) {
                        Button(action: retry) {
                            Label("重新载入", systemImage: "arrow.clockwise")
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 26)
                        }
                        .buttonStyle(.leximoryProminentText)
                        .accessibilityIdentifier("browser-load-retry")
                        if let url = failure.url {
                            Button { openExternally(url) } label: {
                                Label("在 Safari 中打开", systemImage: "safari")
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("browser-load-safari")
                        }
                    }
                    .frame(maxWidth: 320)
                }
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("browser-load-error")
        }
        .padding(.bottom, 88)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }
}

struct ExternalLinkConfirmation: ViewModifier {
    @Binding var url: URL?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert("在其他 App 中打开？", isPresented: Binding(
            get: { url != nil }, set: { if !$0 { url = nil } }
        ), presenting: url) { destination in
            Button("取消", role: .cancel) { url = nil }
            Button("打开") { url = nil; openURL(destination) }
        } message: { destination in
            Text(BrowserAddressDisplay.host(destination) ?? destination.absoluteString)
        }
    }
}

@MainActor private final class BrowserModelStorage {
    // SwiftUI recreates view values frequently. Only create WebKit when this screen
    // actually owns a browser, never for a screen using the workspace's browser.
    lazy var model = TextBrowserModel()
}
