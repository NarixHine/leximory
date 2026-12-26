import SwiftUI
import LeximoryCore

/// The webpage in the browser workspace: the page itself, its load failure, and the 猫忆查 tray for
/// text selected on it. The workspace owns the address bar and the page menu.
struct TextBrowserScreen: View {
    let client: MobileClient
    var bookmarkID: String? = nil
    let browser: TextBrowserModel
    @State private var definition: DefinitionPresentation?

    private var showsFailurePage: Bool { browser.error != nil && (!browser.hasCommittedPage || browser.concealsPreviousPage) }

    var body: some View {
        ZStack(alignment: .top) {
            BrowserWebContent(model: browser, reservesBottomControls: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard)
                .opacity(browser.concealsPreviousPage ? 0 : 1)
                .accessibilityHidden(showsFailurePage || browser.concealsPreviousPage)
                .allowsHitTesting(!showsFailurePage && !browser.concealsPreviousPage)
            if browser.concealsPreviousPage && browser.loading && browser.error == nil {
                ProgressView().padding(20).glassEffect(.regular, in: .circle)
                    .accessibilityLabel("正在打开")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let error = browser.error, showsFailurePage {
                BrowserLoadFailureView(failure: error, openExternally: { browser.externalURL = $0 }) {
                    if error.url == nil { browser.error = nil }
                    else { browser.reload() }
                }
            }
            if let definition {
                DefinitionTopTray(item: definition, client: client, language: "English") { self.definition = nil }
                    .id(definition.id)
            }
        }
        .background(Color(uiColor: showsFailurePage || browser.concealsPreviousPage ? .systemBackground : browser.pageColor).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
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
        .task { browser.web.lookup = { selection in define(selection) } }
        .onChange(of: browser.navigationID) { _, _ in
            definition = nil
            browser.web.lookup = { selection in define(selection) }
        }
        .onChange(of: bookmarkID) { _, _ in
            definition = nil
            browser.web.lookup = { selection in define(selection) }
        }
        // Words traced with Apple Pencil stay marked while 猫忆查 explains them.
        .onChange(of: definition?.id) { _, id in
            guard id == nil else { return }
            browser.web.scribble?.endLookup()
            browser.web.expressionMark.clear()
        }
        .onDisappear { browser.web.stopLoading() }
    }

    private func define(_ selection: BrowserSelection) -> Bool {
        guard !browser.loading, browser.error == nil else { return false }
        definition = DefinitionPresentation(source: .webpage(id: UUID(), selection: selection,
            bookmarkID: bookmarkID, libraryID: nil), definition: nil, sourceTitle: RecentWebpage.normalizedTitle(browser.title))
        return true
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
        field.placeholder = String(localized: "输入网址或搜索")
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

struct BrowserLoadFailureView: View {
    let failure: BrowserLoadFailure
    let openExternally: (URL) -> Void
    let retry: () -> Void

    var body: some View {
        let host = failure.url.flatMap(BrowserAddressDisplay.host)
        LeximoryLoadFailureView(
            title: host.map { String(localized: "未能打开 \($0)") } ?? String(localized: "网页未能打开"),
            message: failure.message,
            retry: .init(title: String(localized: "重新载入"), systemImage: "arrow.clockwise", identifier: "browser-load-retry", perform: retry),
            secondary: failure.url.map { url in
                .init(title: String(localized: "在 Safari 中打开"), systemImage: "safari", identifier: "browser-load-safari") { openExternally(url) }
            })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-load-error")
        .background(LeximoryPalette.paper.ignoresSafeArea())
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
