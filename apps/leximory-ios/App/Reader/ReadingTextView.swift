import SwiftUI
import UIKit
import CoreText
import ImageIO
import PDFKit
import LeximoryCore
import os

@MainActor enum ReadingSelectionMenu {
    static let lookupTitle = String(localized: "猫忆查")
    static let highlightTitle = String(localized: "荧光笔")
    static let copyTitle = String(localized: "复制")
    static let dictionaryTitle = String(localized: "辞典")
    static let searchIdentifier = UIAction.Identifier("com.leximory.selection.web-search")
    static var lookupImage: UIImage? { UIImage(systemName: "pawprint.fill") }
    static var dictionaryImage: UIImage? { UIImage(systemName: "character.book.closed") }

    static func menu(children: [UIMenuElement], options: UIMenu.Options = []) -> UIMenu {
        let menu = UIMenu(options: options, children: children)
        menu.preferredElementSize = .medium
        let preferences = UIMenuDisplayPreferences()
        preferences.maximumNumberOfTitleLines = 1
        menu.displayPreferences = preferences
        return menu
    }

    static func removeUnrelatedActions(from builder: UIMenuBuilder) {
        guard builder.system == .context else { return }
        let native = copyAndLookupActions(builder.menu(for: .root)?.children ?? [])
        builder.remove(menu: .lookup)
        builder.replaceChildren(ofMenu: .root) { _ in native }
    }

    static func insertLearningActions(_ actions: [UIMenuElement], into builder: UIMenuBuilder,
                                      nativeLookupBeforeCopy: Bool = false, trailingActions: [UIMenuElement] = []) {
        guard builder.system == .context else { return }
        builder.replaceChildren(ofMenu: .root) { elements in
            let native = copyAndLookupActions(elements)
            let ordered = nativeLookupBeforeCopy
                ? native.filter(isDictionary) + native.filter { !isDictionary($0) }
                : native
            return [menu(children: actions + ordered + trailingActions, options: .displayInline)]
        }
    }

    // UIKit gives Look Up, Translate, Search Web and Find Selection no public identifier, so they are
    // recognized by selector and, as a fallback, by the titles the system shows in each interface language.
    // Copy and Dictionary are also the titles Leximory gives these items once it has relabeled them.
    private static let systemDefineTitles: Set<String> = ["辞典", "查询", "查詢", "定义", "定義", "Look Up", "Define", "調べる", "辞書"]
    private static let systemCopyTitles: Set<String> = ["拷贝", "拷貝", "复制", "複製", "Copy", "コピー"]
    private static let systemSearchTitles: Set<String> = [
        "查找所选内容", "尋找所選內容", "翻译", "翻譯", "搜索网页", "搜尋網頁",
        "Search Web", "Translate", "Find Selection", "翻訳", "Webを検索", "Web検索",
    ]
    private static let defineSelectors: Set<String> = ["_define:", "_lookup:"]
    private static let searchSelectors: Set<String> = ["_translate:", "_searchWeb:", "_findSelected:"]
    private static var defineTitles: Set<String> { systemDefineTitles.union([dictionaryTitle]) }
    private static var copyTitles: Set<String> { systemCopyTitles.union([copyTitle]) }

    private static func selectorName(_ element: UIMenuElement) -> String? {
        (element as? UICommand).map { NSStringFromSelector($0.action) }
    }
    static func isDictionary(_ element: UIMenuElement) -> Bool {
        selectorName(element).map(defineSelectors.contains) == true || defineTitles.contains(nativeTitle(element))
    }

    static func removingSystemSearchActions(_ elements: [UIMenuElement]) -> [UIMenuElement] {
        elements.flatMap { element -> [UIMenuElement] in
            if let menu = element as? UIMenu {
                if menu.identifier == .lookup { return copyAndLookupActions(menu.children) }
                let children = removingSystemSearchActions(menu.children)
                return children.isEmpty ? [] : [menu.replacingChildren(children)]
            }
            if selectorName(element).map(searchSelectors.contains) == true || systemSearchTitles.contains(nativeTitle(element)) {
                return []
            }
            return [element]
        }
    }

    private static func nativeTitle(_ element: UIMenuElement) -> String {
        element.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".…"))
    }

    static func copyAndLookupActions(_ elements: [UIMenuElement]) -> [UIMenuElement] {
        elements.flatMap { element -> [UIMenuElement] in
            if let menu = element as? UIMenu { return copyAndLookupActions(menu.children) }
            if (element as? UICommand)?.action == #selector(UIResponderStandardEditActions.copy(_:)) || copyTitles.contains(nativeTitle(element)) {
                if let action = element as? UIAction { action.title = copyTitle }
                else if let command = element as? UICommand { command.title = copyTitle }
                element.accessibilityLabel = copyTitle
                return [element]
            }
            if isDictionary(element) {
                if let action = element as? UIAction {
                    action.title = dictionaryTitle
                    action.image = action.image ?? dictionaryImage
                } else if let command = element as? UICommand {
                    command.title = dictionaryTitle
                    command.image = command.image ?? dictionaryImage
                }
                element.accessibilityLabel = dictionaryTitle
                return [element]
            }
            return []
        }
    }

    static func nativeLookupActions(in elements: [UIMenuElement]) -> [UIMenuElement] {
        copyAndLookupActions(elements).filter(isDictionary)
    }

    static func searchAction(query: String?, engine: BrowserSearchEngine = .selected(), perform: ((String) -> Void)?) -> UIAction {
        let query = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return UIAction(title: engine.name, image: UIImage(systemName: "magnifyingglass"), identifier: searchIdentifier, attributes: query.isEmpty || perform == nil ? .disabled : []) { _ in
            guard !query.isEmpty else { return }
            perform?(query)
        }
    }

}

@MainActor
struct ReadingTextView: UIViewRepresentable {
    let document: ReadingDocument
    var article: FixtureArticle? = nil
    var language = "English"
    let textID: TextID
    let jumpToEnd: Bool
    var bottomObstruction: CGFloat = 0
    var localStore: LocalReadingStore? = nil
    var client: MobileClient? = nil
    var sync: NativeSync? = nil
    var readOnly = false
    var resourceActive = true
    /// Whether 猫忆查 is explaining words; traced words keep their mark until it closes.
    var lookupOpen = false
    var articleAudio: ArticleAudioButton? = nil
    @Environment(\.browserWorkspace) private var workspace
    @Environment(\.scenePhase) private var scenePhase
    var onTitleVisibilityChange: ((Bool) -> Void)? = nil
    let onDefine: (ReadingSelection, Definition?, CGRect) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> RubyTextView {
        let view = RubyTextView(frame: .zero, textContainer: nil)
        view.tintColor = .systemBlue
        view.isEditable = false
        view.isSelectable = true
        view.contentInsetAdjustmentBehavior = .automatic
        view.backgroundColor = LeximoryPalette.paperUI
        view.textContainerInset = UIEdgeInsets(top: 28, left: 22, bottom: 36, right: 22)
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        if let article {
            let header = UIHostingController(rootView: ArticleReadingHeader(article: article, language: language, audio: articleAudio, onTitleFrame: { [weak view, weak coordinator = context.coordinator] rect in
                view?.headerTitleFrame = rect
                if let view { coordinator?.updateTitleVisibility(view) }
            }, onHeightChange: { [weak view] in view?.invalidateHeaderSize() }))
            header.sizingOptions = .intrinsicContentSize
            header.view.backgroundColor = .clear
            header.safeAreaRegions = []
            context.coordinator.header = header
            view.headerView = header.view
            view.addSubview(header.view)
        }
        view.delegate = context.coordinator
        let tap = AnnotationTapRecognizer(target: context.coordinator, action: #selector(Coordinator.annotationTapped(_:)))
        tap.reader = view
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        view.openAnnotation = { [weak coordinator = context.coordinator, weak view] occurrence, rect in
            guard let coordinator, let view else { return }
            coordinator.present(occurrence, at: rect, in: view)
        }
        view.accessibilityIdentifier = "reading-document"
        view.isAccessibilityElement = false
        view.accessibleDefine = { [weak coordinator = context.coordinator, weak view] selection, definition, range in
            guard let coordinator, let view else { return }
            if let occurrence = view.annotations.first(where: { $0.range == range }), let rect = view.segments(for: range).first {
                coordinator.present(occurrence, at: rect, in: view)
            }
        }
        view.linkTextAttributes = [.foregroundColor: UIColor(LeximoryPalette.sage), .underlineStyle: NSUnderlineStyle.single.rawValue]
        if ScribbleLookupPreference.isSupported {
            let scribble = TextScribbleLookup(view: view)
            scribble.willBegin = { [weak coordinator = context.coordinator] in coordinator?.dismissAnnotation() }
            scribble.onCapture = { [weak coordinator = context.coordinator, weak view] range in
                guard let coordinator, let view else { return false }
                return coordinator.lookUp(range, in: view)
            }
            view.scribble = scribble
        }
        return view
    }
    func updateUIView(_ view: RubyTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if let article, let header = coordinator.header,
           header.rootView.article != article || header.rootView.language != language || header.rootView.audio?.online != articleAudio?.online {
            header.rootView = ArticleReadingHeader(article: article, language: language, audio: articleAudio,
                                                  onTitleFrame: header.rootView.onTitleFrame, onHeightChange: header.rootView.onHeightChange)
            header.view.invalidateIntrinsicContentSize()
            view.invalidateHeaderSize()
        }
        if !resourceActive { coordinator.dismissAnnotation(animated: false) }
        if coordinator.lookupWasOpen, !lookupOpen { view.scribble?.endLookup() }
        coordinator.lookupWasOpen = lookupOpen
        if view.learningReadOnly != readOnly {
            view.learningReadOnly = readOnly
            UIMenuSystem.context.setNeedsRebuild()
        }
        if view.contentInset.bottom != bottomObstruction { view.contentInset.bottom = bottomObstruction }
        view.fixtureScrollsToEnd = jumpToEnd
        let format = Coordinator.TextFormat(language: language, typeSize: context.environment.dynamicTypeSize,
            colorScheme: context.environment.colorScheme,
            wide: context.environment.horizontalSizeClass == .regular && context.environment.verticalSizeClass != .compact)
        let layoutInput = Coordinator.LayoutInput(document: document, textID: textID, title: article?.title)
        let layoutChanged = coordinator.layoutInput != layoutInput
        let firstRender = coordinator.format == nil
        let previous = coordinator.layout
        let layout = layoutChanged && !firstRender
            ? ReaderLayout(document: document, openingTitleInHeader: article?.title, showsNotices: false) : previous
        let proseChanged = layoutChanged && !previous.text.utf16.elementsEqual(layout.text.utf16)
        let changes = proseChanged ? ReaderTextChanges(previous: previous.text, current: layout.text) : nil
        let needsText = coordinator.format != format || proseChanged || (layoutChanged && !ReaderAttributes.hasSameFormatting(previous, layout))
        if needsText {
            let start = ContinuousClock.now
            let images = firstRender ? [:] : ReaderAttributes.retainedImages(in: view.textStorage, layout: previous, changes: changes)
            let text = ReaderAttributes.build(layout: layout, language: language, wide: format.wide,
                                              printInk: format.colorScheme == .light, retainedImages: images)
            if firstRender { view.attributedText = text }
            else { view.applyText(text, changes: changes) }
            view.invalidateReaderGeometry()
            view.rubySpans = layout.entries.flatMap { entry in
                entry.block.spans.compactMap { span in
                    guard case .ruby(let pronunciation) = span.style else { return nil }
                    return RubyTextView.Ruby(range: NSRange(location: entry.documentRange.location + span.range.location, length: span.range.length), pronunciation: pronunciation)
                }
            }
            coordinator.format = format
            Logger(subsystem: "com.leximory.reader", category: "render").info("Attributed reader update: \(document.blocks.count) blocks, \(String(describing: start.duration(to: .now)), privacy: .public)")
        }
        if layoutChanged {
            if coordinator.layoutInput?.document.revision != document.revision { coordinator.dismissAnnotation(animated: false) }
            let annotations = layout.annotations(textID: textID, revision: document.revision)
            if !firstRender, resourceActive, scenePhase == .active {
                let retainedRanges = Set(view.annotations.compactMap { annotation in
                    changes == nil ? annotation.range : changes?.retaining(annotation.range)
                })
                view.queueAnnotationReveal(Set(annotations.map(\.range)).subtracting(retainedRanges))
            }
            view.updateReadingLayout(layout, changes: changes)
            view.annotations = annotations
            coordinator.layout = layout
            coordinator.layoutInput = layoutInput
        }
        if needsText { coordinator.loadImages(in: view) }
        if coordinator.lastJump != jumpToEnd {
            coordinator.lastJump = jumpToEnd
            if jumpToEnd { view.pendingFinalScroll = true; view.setNeedsLayout() }
        }
    }

    static func dismantleUIView(_ view: RubyTextView, coordinator: Coordinator) {
        coordinator.imageTasks.values.forEach { $0.cancel() }
        coordinator.popover?.afterDismiss = nil
        coordinator.popover?.dismiss(animated: false)
        view.scribble?.tearDown()
        view.openAnnotation = nil
        view.delegate = nil
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        struct TextFormat: Equatable {
            let language: String
            let typeSize: DynamicTypeSize
            let colorScheme: ColorScheme
            let wide: Bool
        }
        struct LayoutInput: Equatable {
            let document: ReadingDocument
            let textID: TextID
            let title: String?
        }
        var parent: ReadingTextView
        var layout: ReaderLayout
        var format: TextFormat?
        var layoutInput: LayoutInput?
        var lastJump = false
        var imageTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
        var header: UIHostingController<ArticleReadingHeader>?
        weak var popover: AnnotationPopoverController?
        private var popoverOffset: CGPoint?
        var lookupWasOpen = false
        init(_ parent: ReadingTextView) {
            self.parent = parent
            layout = ReaderLayout(document: parent.document, openingTitleInHeader: parent.article?.title, showsNotices: false)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view as? RubyTextView else { return false }
            return popover != nil || view.annotation(at: touch.location(in: view)) != nil
        }
        @objc func annotationTapped(_ gesture: AnnotationTapRecognizer) {
            guard gesture.state == .ended, let view = gesture.reader else { return }
            guard view.annotation(at: gesture.location(in: view)) != nil else {
                dismissAnnotation()
                return
            }
            view.activateAnnotation(at: gesture.location(in: view))
        }
        func dismissAnnotation(animated: Bool = true) {
            guard let popover else { return }
            popover.afterDismiss = nil
            if !popover.isClosing { popover.dismiss(animated: animated && !UIAccessibility.isReduceMotionEnabled) }
        }
        func present(_ occurrence: ReaderLayout.Annotation, at rect: CGRect, in view: RubyTextView) {
            popoverOffset = view.contentOffset
            view.highlightAnnotation(occurrence.tag)
            if let closing = popover, closing.isClosing {
                closing.afterDismiss = { [weak self, weak view] in
                    if let view { self?.present(occurrence, at: rect, in: view) }
                }
                return
            }
            guard let presenter = view.window?.rootViewController else {
                view.highlightAnnotation(nil)
                return
            }
            let item = DefinitionPresentation(source: .article(occurrence.selection), definition: occurrence.definition, sourceTitle: parent.article?.title)
            let existing = popover
            let controller = existing ?? AnnotationPopoverController(rootView: AnyView(EmptyView()))
            let content = DefinitionView(item: item, client: parent.client, language: parent.language, isPopover: true,
                closeTray: { [weak controller] in controller?.dismiss(animated: true) })
                .id(item.id)
                .environment(\.nativeSync, parent.sync)
                .environment(\.browserWorkspace, parent.workspace)
            controller.setContent(AnyView(content), sourceView: view, sourceRect: rect)
            controller.onDismiss = { [weak self, weak controller, weak view] in
                guard self?.popover === controller else { return }
                self?.popover = nil
                self?.popoverOffset = nil
                view?.highlightAnnotation(nil)
            }
            controller.popoverPresentationController?.passthroughViews = [view]
            popover = controller
            if existing == nil { controller.show(from: presenter) }
        }
        func loadImages(in view: RubyTextView) {
            var current = Set<ObjectIdentifier>()
            for entry in layout.entries {
                for span in entry.block.spans {
                    guard case .image(let url, _) = span.style,
                          let attachment = view.textStorage.attribute(.attachment, at: entry.documentRange.location + span.range.location, effectiveRange: nil) as? NSTextAttachment else { continue }
                    let identity = ObjectIdentifier(attachment)
                    current.insert(identity)
                    guard imageTasks[identity] == nil else { continue }
                    imageTasks[identity] = Task { [weak self, weak view] in
                        guard let image = try? await ReaderImage.load(url, store: self?.parent.localStore), !Task.isCancelled,
                              let self, let view else { return }
                        attachment.image = image
                        if self.parent.jumpToEnd { view.pendingFinalScroll = true }
                        view.invalidateReaderGeometry()
                        view.setNeedsDisplay()
                    }
                }
            }
            for removed in Set(imageTasks.keys).subtracting(current) { imageTasks.removeValue(forKey: removed)?.cancel() }
        }
        var lastTitleVisible: Bool?
        func updateTitleVisibility(_ view: RubyTextView) {
            guard view.headerTitleFrame.height > 0 else { return }
            let visible = view.headerTitleFrame.maxY - view.contentOffset.y > view.adjustedContentInset.top + 4
            guard visible != lastTitleVisible else { return }
            lastTitleVisible = visible
            Task { @MainActor [parent] in parent.onTitleVisibilityChange?(visible) }
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if let view = scrollView as? RubyTextView { updateTitleVisibility(view) }
            if let popoverOffset, scrollView.contentOffset != popoverOffset { dismissAnnotation() }
        }
        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case .link(let url) = textItem.content, parent.workspace != nil,
                  TextBrowserModel.address(url.absoluteString) != nil else { return defaultAction }
            return UIAction(title: String(localized: "打开")) { [weak self] _ in self?.parent.workspace?.openURL(url) }
        }
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let native = ReadingSelectionMenu.copyAndLookupActions(suggestedActions)
            guard let selection = try? layout.selection(range, document: parent.document, textID: parent.textID) else {
                return ReadingSelectionMenu.menu(children: native)
            }
            let search = ReadingSelectionMenu.searchAction(query: selection.text, perform: parent.workspace.map { workspace in
                { [weak workspace] query in workspace?.search(query) }
            })
            guard !parent.readOnly else { return ReadingGlassMenu.present(from: textView, rect: (textView as? RubyTextView)?.boundingRect(for: range) ?? .zero, elements: native + [search]) }
            let action = UIAction(title: ReadingSelectionMenu.lookupTitle, image: ReadingSelectionMenu.lookupImage) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.parent.onDefine(selection, nil, self.rect(range, in: textView))
            }
            return ReadingGlassMenu.present(from: textView, rect: (textView as? RubyTextView)?.boundingRect(for: range) ?? .zero, elements: [action] + native + [search])
        }
        private func rect(_ range: NSRange, in view: UITextView) -> CGRect {
            view.presentationRect(for: range)
        }
        /// Words traced with Apple Pencil, looked up as if selected and 猫忆查 chosen. Offline, the
        /// selection menu's other actions answer instead.
        func lookUp(_ range: NSRange, in view: RubyTextView) -> Bool {
            guard let selection = try? layout.selection(range, document: parent.document, textID: parent.textID) else { return false }
            guard parent.readOnly else {
                parent.onDefine(selection, nil, rect(range, in: view))
                return true
            }
            let anchor = view.boundingRect(for: range)
            let search = parent.workspace.map { workspace in { [weak workspace] (query: String) -> Void in workspace?.search(query) } }
            ReadingGlassMenu.present(from: view, rect: anchor,
                elements: ReadingSelectionMenu.capturedActions(quote: selection.text, source: view, rect: anchor, search: search)) { [weak view] in
                view?.scribble?.endLookup()
            }
            return true
        }
    }
}

@MainActor enum ReaderAttributes {
    static func hasSameFormatting(_ previous: ReaderLayout, _ current: ReaderLayout) -> Bool {
        previous.entries.elementsEqual(current.entries) { first, second in
            first.documentRange == second.documentRange && first.block.kind == second.block.kind &&
                formattingSpans(first.block) == formattingSpans(second.block)
        }
    }

    private static func formattingSpans(_ block: RenderBlock) -> [RenderSpan] {
        block.spans.filter { span in
            if case .definition = span.style { return false }
            return true
        }
    }

    struct RetainedImage {
        let style: RenderSpan.Style
        let attachment: NSTextAttachment
    }

    static func retainedImages(in storage: NSTextStorage, layout: ReaderLayout, changes: ReaderTextChanges?) -> [Int: RetainedImage] {
        var images: [Int: RetainedImage] = [:]
        for entry in layout.entries {
            for span in entry.block.spans {
                guard case .image = span.style else { continue }
                let range = NSRange(location: entry.documentRange.location + span.range.location, length: span.range.length)
                let next = changes == nil ? range : changes?.retaining(range)
                guard let next, let image = storage.attribute(.attachment, at: range.location, effectiveRange: nil) as? NSTextAttachment else { continue }
                images[next.location] = RetainedImage(style: span.style, attachment: image)
            }
        }
        return images
    }

    /// Article prose mirrors EPUB: Garamond for Latin-script languages at the EPUB
    /// sizes and leading, 寒蝉端黑宋 for Chinese and Japanese. See DESIGN.md › Reading.
    struct ProseMetrics: Equatable {
        let size: CGFloat
        let leading: CGFloat
        let latin: Bool

        init(language: String, wide: Bool) {
            latin = language != "Chinese" && language != "Japanese"
            size = latin ? (wide ? 24 : 19) : (wide ? 20 : 18)
            leading = latin ? (wide ? 1.45 : 1.3) : 1.6
        }
    }

    private static let hyphenationLanguages = ["English": "en", "French": "fr"]

    /// Body prose: face, leading, ink and hyphenation language.
    static func bodyAttributes(language: String, metrics: ProseMetrics, printInk: Bool) -> [NSAttributedString.Key: Any] {
        let body = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: LeximoryTypography.proseUI(metrics.size, language: language, printInk: printInk && metrics.latin))
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = max(0, body.pointSize * metrics.leading - body.lineHeight)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: body, .paragraphStyle: paragraph,
            .foregroundColor: metrics.latin ? LeximoryPalette.latinReadingInkUI : LeximoryPalette.readingInkUI
        ]
        if let code = hyphenationLanguages[language] { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = code }
        return attributes
    }

    /// One body paragraph set as the reader sets it, for pages that preview reading. A lone excerpt
    /// takes no first-line indent, in any language.
    static func paragraph(_ text: String, language: String, printInk: Bool) -> NSAttributedString {
        let metrics = ProseMetrics(language: language, wide: false)
        var attributes = bodyAttributes(language: language, metrics: metrics, printInk: printInk)
        if metrics.latin, let base = attributes[.paragraphStyle] as? NSParagraphStyle,
           let style = base.mutableCopy() as? NSMutableParagraphStyle {
            style.alignment = .justified
            style.hyphenationFactor = 1
            attributes[.paragraphStyle] = style
        }
        return NSAttributedString(string: text, attributes: attributes)
    }

    static func build(layout: ReaderLayout, language: String = "English", wide: Bool = false, printInk: Bool = false,
                      retainedImages: [Int: RetainedImage] = [:]) -> NSAttributedString {
        let output = NSMutableAttributedString(string: layout.text)
        let metrics = ProseMetrics(language: language, wide: wide)
        let scaled = { (font: UIFont) in UIFontMetrics(forTextStyle: .body).scaledFont(for: font) }
        let attributes = bodyAttributes(language: language, metrics: metrics, printInk: printInk)
        guard let body = attributes[.font] as? UIFont, let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle else { return output }
        let em = body.pointSize
        output.addAttributes(attributes, range: NSRange(location: 0, length: output.length))
        for notice in layout.notices {
            output.addAttributes([.font: LeximoryTypography.interfaceUI(.caption), .foregroundColor: UIColor.secondaryLabel], range: notice.range)
        }
        var previousKind: RenderBlock.Kind?
        for entry in layout.entries {
            let range = entry.documentRange
            let block = entry.block
            defer { previousKind = block.kind }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = block.spans.contains(where: { if case .ruby = $0.style { true } else { false } }) ? em * 0.65 : paragraph.lineSpacing
            style.paragraphSpacing = em * (metrics.latin ? 0.22 : 0.6)
            let font: UIFont
            let heading: CGFloat? = switch block.kind {
            case .heading1: wide ? 1.75 : 1.55
            case .heading2: wide ? 1.4 : 1.3
            case .heading3, .heading4, .heading5, .heading6: wide ? 1.2 : 1.15
            default: nil
            }
            if let heading {
                font = LeximoryTypography.displayUI(em * heading, language: language)
                // EPUB headings: 1.18 leading, balanced margins, never centered.
                style.lineSpacing = 0
                if metrics.latin { style.lineHeightMultiple = 1.18 * font.pointSize / font.lineHeight }
                style.paragraphSpacingBefore = previousKind == nil ? 0 : font.pointSize * (wide ? 1.25 : 0.95)
                style.paragraphSpacing = font.pointSize * (wide ? 0.55 : 0.4)
            } else {
                switch block.kind {
                case .code, .fallback: font = scaled(LeximoryTypography.face("SourceCodePro-Medium", size: 16))
                default: font = body
                }
            }
            switch block.kind {
            case .paragraph where metrics.latin:
                style.alignment = .justified
                style.hyphenationFactor = 1
                style.firstLineHeadIndent = em * 1.5
            case .quote:
                style.firstLineHeadIndent = em * 1.2; style.headIndent = em * 1.2; style.tailIndent = -em * 1.2
                style.paragraphSpacingBefore = em * 0.75; style.paragraphSpacing = em * 0.75
                if metrics.latin { style.alignment = .justified; style.hyphenationFactor = 1 }
            case .divider: style.alignment = .center
            default: break
            }
            // TextKit normalizes paragraph style through the terminating newline.
            let paragraphRange = NSRange(location: range.location, length: range.length + (NSMaxRange(range) < output.length ? 1 : 0))
            output.addAttribute(.paragraphStyle, value: style, range: paragraphRange)
            output.addAttribute(.font, value: font, range: range)
            if block.kind == .divider { output.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: range) }
            for span in block.spans {
                let target = NSRange(location: range.location + span.range.location, length: span.range.length)
                switch span.style {
                case .strong where font == body:
                    output.addAttribute(.font, value: LeximoryTypography.proseUI(font.pointSize, language: language, bold: true), range: target)
                case .emphasis where font == body:
                    // CJK is never slanted; Latin uses Garamond's real italic.
                    if metrics.latin { output.addAttribute(.font, value: LeximoryTypography.proseUI(font.pointSize, language: language, italic: true), range: target) }
                case .strong, .emphasis: break
                case .code: output.addAttribute(.font, value: font.withMonospacedDesign(), range: target)
                case .smallcaps:
                    let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: [[UIFontDescriptor.FeatureKey.type: kLowerCaseType, .selector: kLowerCaseSmallCapsSelector]]])
                    output.addAttribute(.font, value: UIFont(descriptor: descriptor, size: 0), range: target)
                case .link(let url): output.addAttribute(.link, value: url, range: target)
                case .definition, .ruby: break
                case .image(_, let alt):
                    if let image = retainedImages[target.location], image.style == span.style {
                        output.addAttribute(.attachment, value: image.attachment, range: target)
                        continue
                    }
                    let attachment = NSTextAttachment()
                    attachment.image = UIImage(systemName: "photo")
                    attachment.accessibilityLabel = alt
                    attachment.bounds = CGRect(x: 0, y: 0, width: 280, height: 180)
                    output.addAttribute(.attachment, value: attachment, range: target)
                }
            }
        }
        return output
    }
}

@MainActor final class RubyTextView: UITextView {
    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        observeAnnotationAppearance()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        observeAnnotationAppearance()
    }
    private func observeAnnotationAppearance() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: RubyTextView, _) in
            view.updateAnnotationColors()
        }
    }
    private func updateAnnotationColors() {
        let underline = LeximoryPalette.annotationUnderlineUI.resolvedColor(with: traitCollection).cgColor
        CATransaction.begin(); CATransaction.setDisableActions(true)
        markerLayer.fillColor = underline
        revealLayers.forEach { $0.fillColor = underline }
        pressedAnnotationLayer.fillColor = LeximoryPalette.annotationPressUI.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }
    var learningReadOnly = false
    /// 圈选查词, when Apple Pencil traces words in the article.
    var scribble: TextScribbleLookup?
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        ReadingSelectionMenu.removeUnrelatedActions(from: builder)
    }

    var pendingFinalScroll = false
    var fixtureScrollsToEnd = false
    var headerTitleFrame = CGRect.zero
    struct Ruby { let range: NSRange; let pronunciation: String }
    var headerView: UIView?
    var rubySpans: [Ruby] = [] { didSet { setNeedsLayout() } }
    private var pronunciationLabels: [Int: UILabel] = [:]
    private let markerLayer = CAShapeLayer()
    private var revealLayers: [CAShapeLayer] = []
    private var pendingReveal = Set<NSRange>()
    private var revealingRanges = Set<NSRange>()
    private let pressedAnnotationLayer = CAShapeLayer()
    var openAnnotation: ((ReaderLayout.Annotation, CGRect) -> Void)?
    var annotations: [ReaderLayout.Annotation] = [] {
        didSet {
            annotationsByTag = Dictionary(annotations.map { ($0.tag, $0) }, uniquingKeysWith: { first, _ in first })
            annotationsByBlock.removeAll(keepingCapacity: true)
            if let readingLayout {
                for annotation in annotations {
                    for entry in readingLayout.entries(intersecting: annotation.range) {
                        annotationsByBlock[entry.block.id, default: []].append(annotation)
                    }
                }
            }
            annotationSegments.removeAll(); markerViewport = nil
            pendingReveal.formIntersection(annotations.map(\.range))
            setNeedsLayout()
        }
    }
    private var annotationsByTag: [String: ReaderLayout.Annotation] = [:]
    private var annotationsByBlock: [String: [ReaderLayout.Annotation]] = [:]
    private var annotationSegments: [String: [CGRect]] = [:] {
        didSet { annotationClearances = annotationClearances.filter { annotationSegments[$0.key] != nil } }
    }
    private var annotationClearances: [String: CGPath] = [:]
    private var markerViewport: NSRange?
    private var headerWidth: CGFloat?
    private var attachmentWidth: CGFloat?
    private var attachments: [NSTextAttachment] = []
    private struct ViewportAnchor {
        let offset: CGPoint
        let character: Int?
        let distance: CGFloat
    }
    private var viewportAnchor: ViewportAnchor?
    private var updatingPronunciations = false
    private var paragraphElements: [String: UIAccessibilityElement] = [:]
    var readingLayout: ReaderLayout?
    func updateReadingLayout(_ layout: ReaderLayout, changes: ReaderTextChanges?) {
        if let previous = readingLayout, !paragraphElements.isEmpty {
            let blockIDs = Dictionary(layout.entries.map { ($0.documentRange, $0.block.id) }, uniquingKeysWith: { first, _ in first })
            paragraphElements = Dictionary(uniqueKeysWithValues: previous.entries.compactMap { entry in
                let range = changes == nil ? entry.documentRange : changes?.retaining(entry.documentRange)
                guard let range, let id = blockIDs[range], let element = paragraphElements[entry.block.id] else { return nil }
                return (id, element)
            })
        }
        readingLayout = layout
    }
    var accessibleDefine: ((ReadingSelection, Definition, NSRange) -> Void)?
    override var accessibilityElements: [Any]? {
        get {
            guard let layout = readingLayout,
                  let manager = textLayoutManager, let storage = manager.textContentManager,
                  let viewport = manager.textViewportLayoutController.viewportRange else { return [] }
            let start = storage.offset(from: storage.documentRange.location, to: viewport.location)
            let end = storage.offset(from: storage.documentRange.location, to: viewport.endLocation)
            guard start >= 0, end >= start else { return [] }
            let visible = NSRange(location: start, length: end - start)
            let paragraphs = layout.entries(intersecting: visible).compactMap { entry -> UIAccessibilityElement? in
                let element = paragraphElements[entry.block.id] ?? UIAccessibilityElement(accessibilityContainer: self)
                paragraphElements[entry.block.id] = element
                element.accessibilityLabel = entry.block.displayText.replacingOccurrences(of: "\u{FFFC}", with: "")
                if let notice = entry.block.notice, layout.notices.contains(where: { $0.text == notice }) {
                    element.accessibilityLabel = notice + ". " + (element.accessibilityLabel ?? "")
                }
                element.accessibilityTraits = entry.block.kind.rawValue.hasPrefix("heading") ? [.header, .staticText] : .staticText
                element.accessibilityFrameInContainerSpace = self.boundingRect(for: entry.documentRange)
                element.accessibilityCustomActions = annotationsByBlock[entry.block.id]?.map { occurrence in
                    let selection = occurrence.selection
                    return UIAccessibilityCustomAction(name: String(localized: "查看释义 \(selection.text)")) { [weak self] _ in
                        self?.accessibleDefine?(selection, occurrence.definition, occurrence.range)
                        return true
                    }
                }
                return element
            }
            if let headerView, headerView.frame.intersects(bounds) { return [headerView] + paragraphs }
            return paragraphs
        }
        set { }
    }
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        let delta: CGFloat
        switch direction {
        case .down, .next: delta = bounds.height * 0.8
        case .up, .previous: delta = -bounds.height * 0.8
        default: return false
        }
        let next = min(max(-adjustedContentInset.top, contentOffset.y + delta), max(0, contentSize.height - bounds.height + adjustedContentInset.bottom))
        guard next != contentOffset.y else { return false }
        setContentOffset(CGPoint(x: 0, y: next), animated: false)
        UIAccessibility.post(notification: .pageScrolled, argument: nil)
        return true
    }

    override func layoutSubviews() {
        var offsetAfterHeaderResize: CGPoint?
        if attachmentWidth != bounds.width {
            annotationSegments.removeAll(); markerViewport = nil
            if fixtureScrollsToEnd { pendingFinalScroll = true }
        }
        if let headerView, bounds.width > 0, headerWidth != bounds.width {
            let size = headerView.systemLayoutSizeFitting(CGSize(width: bounds.width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            let previousHeight = headerView.bounds.height
            if previousHeight > 0, contentOffset.y + adjustedContentInset.top >= previousHeight,
               previousHeight != size.height {
                offsetAfterHeaderResize = CGPoint(x: contentOffset.x, y: contentOffset.y + size.height - previousHeight)
            }
            headerView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: size.height)
            if textContainerInset.top != size.height + 28 {
                textContainerInset.top = size.height + 28
                annotationSegments.removeAll(); markerViewport = nil
            }
            headerWidth = bounds.width
        }
        let side = max(22, (bounds.width - LeximoryLayout.readingMeasure) / 2)
        if textContainerInset.left != side {
            textContainerInset.left = side
            textContainerInset.right = side
            annotationSegments.removeAll(); markerViewport = nil
        }
        if attachmentWidth != bounds.width {
            for attachment in attachments {
                guard let image = attachment.image, image.size.width > 0 else { continue }
                let ratio = image.size.height / image.size.width
                let width = min(560, bounds.width - side * 2, 600 / max(ratio, 0.1))
                let next = CGRect(x: 0, y: 0, width: width, height: width * ratio)
                if attachment.bounds != next { attachment.bounds = next }
            }
            attachmentWidth = bounds.width
        }
        super.layoutSubviews()
        if let anchor = viewportAnchor {
            viewportAnchor = nil
            // Resolve the text canvas height before restoring the visible passage.
            textLayoutManager?.textViewportLayoutController.layoutViewport()
            var offset = anchor.offset
            if let index = anchor.character, let position = position(from: beginningOfDocument, offset: index) {
                offset.y = caretRect(for: position).minY - anchor.distance
            }
            let top = -adjustedContentInset.top
            let bottom = max(top, contentSize.height - bounds.height + adjustedContentInset.bottom)
            offset.y = min(bottom, max(top, offset.y))
            setContentOffset(offset, animated: false)
        } else if let offsetAfterHeaderResize {
            setContentOffset(offsetAfterHeaderResize, animated: false)
        }
        if pendingFinalScroll, bounds.width > 0, bounds.height > 0, textStorage.length > 0 {
            pendingFinalScroll = false
            scrollRangeToVisible(NSRange(location: textStorage.length - 1, length: 1))
        }
        updatePronunciations()
        updateMarkers()
    }
    private func updateMarkers() {
        guard let layout = readingLayout, let manager = textLayoutManager,
              let storage = manager.textContentManager, let viewport = manager.textViewportLayoutController.viewportRange else {
            markerLayer.path = nil; markerViewport = nil; return
        }
        let start = storage.offset(from: storage.documentRange.location, to: viewport.location)
        let end = storage.offset(from: storage.documentRange.location, to: viewport.endLocation)
        guard start >= 0, end >= start else { return }
        let visible = NSRange(location: start, length: end - start)
        guard markerViewport != visible else { return }
        markerViewport = visible
        updateAnnotationColors()
        if markerLayer.superlayer == nil { layer.insertSublayer(markerLayer, at: 0) }
        let path = UIBezierPath()
        var visibleTags = Set<String>()
        var revealUnderlines: [(rect: CGRect, path: CGPath)] = []
        let newRanges = window != nil && !UIAccessibility.isReduceMotionEnabled ? pendingReveal : []
        pendingReveal.removeAll()
        for entry in layout.entries(intersecting: visible) {
            for occurrence in annotationsByBlock[entry.block.id] ?? [] {
                let tag = occurrence.tag
                guard NSIntersectionRange(occurrence.range, visible).length > 0, !visibleTags.contains(tag) else { continue }
                visibleTags.insert(tag)
                let segments = annotationSegments[tag] ?? segments(for: occurrence.range)
                annotationSegments[tag] = segments
                let clearance = annotationClearances[tag] ?? inkClearance(for: occurrence.range)
                annotationClearances[tag] = clearance
                for rect in segments {
                    let underline = CGRect(x: rect.minX + 1, y: rect.maxY - 3, width: max(1, rect.width - 2), height: 2)
                    // Like native text decoration, the underline breaks where descenders cross it.
                    let stroke = Self.annotationUnderline(below: rect, clearance: clearance)
                    if newRanges.contains(occurrence.range), bounds.intersects(rect) {
                        revealingRanges.insert(occurrence.range)
                        revealUnderlines.append((underline, stroke))
                    } else if !revealingRanges.contains(occurrence.range) {
                        path.append(UIBezierPath(cgPath: stroke))
                    }
                }
            }
        }
        annotationSegments = annotationSegments.filter { visibleTags.contains($0.key) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        markerLayer.path = path.cgPath
        CATransaction.commit()
        if !revealUnderlines.isEmpty { revealAnnotations(revealUnderlines) }
    }
    func queueAnnotationReveal(_ ranges: Set<NSRange>) {
        pendingReveal.formUnion(ranges)
    }
    private func revealAnnotations(_ newUnderlines: [(rect: CGRect, path: CGPath)]) {
        let underlines = newUnderlines.sorted { left, right in
            if left.rect.minY == right.rect.minY { return left.rect.minX < right.rect.minX }
            return left.rect.minY < right.rect.minY
        }
        for (index, (underline, stroke)) in underlines.enumerated() {
            let marker = CAShapeLayer()
            marker.bounds = CGRect(origin: .zero, size: underline.size)
            marker.anchorPoint = .zero; marker.position = underline.origin
            var origin = CGAffineTransform(translationX: -underline.minX, y: -underline.minY)
            marker.path = stroke.copy(using: &origin)
            marker.fillColor = markerLayer.fillColor
            layer.insertSublayer(marker, at: 0); revealLayers.append(marker)
            let animation = CABasicAnimation(keyPath: "transform.scale.x")
            animation.fromValue = 0; animation.toValue = 1; animation.duration = 0.24
            animation.beginTime = CACurrentMediaTime() + Double(index) / Double(max(1, underlines.count)) * 0.3
            animation.fillMode = .backwards; animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            marker.add(animation, forKey: "reveal")
        }
        let lastLayer = revealLayers.last
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, revealLayers.last === lastLayer else { return }
            revealingRanges.removeAll()
            markerViewport = nil
            revealLayers.forEach { $0.removeFromSuperlayer() }; revealLayers.removeAll()
            updateMarkers()
        }
    }
    func annotation(tag: String) -> ReaderLayout.Annotation? { annotationsByTag[tag] }
    func annotation(at point: CGPoint) -> (occurrence: ReaderLayout.Annotation, rect: CGRect)? {
        for (tag, segments) in annotationSegments {
            if let rect = segments.first(where: { $0.insetBy(dx: -2, dy: -2).contains(point) }),
               let occurrence = annotationsByTag[tag] { return (occurrence, rect) }
        }
        // TextKit may not have published a viewport on the first painted frame.
        // Resolve only the touched block, then retain its word geometry for subsequent taps.
        guard let position = closestPosition(to: point), let layout = readingLayout else { return nil }
        let offset = offset(from: beginningOfDocument, to: position)
        for entry in layout.entries(intersecting: NSRange(location: offset, length: 1)) {
            for occurrence in annotationsByBlock[entry.block.id] ?? [] {
                guard NSLocationInRange(offset, occurrence.range) else { continue }
                let rectangles = segments(for: occurrence.range)
                annotationSegments[occurrence.tag] = rectangles
                if let rect = rectangles.first(where: { $0.insetBy(dx: -2, dy: -2).contains(point) }) { return (occurrence, rect) }
            }
        }
        return nil
    }
    func activateAnnotation(at point: CGPoint) {
        guard let hit = annotation(at: point) else { return }
        highlightAnnotation(hit.occurrence.tag)
        openAnnotation?(hit.occurrence, hit.rect)
    }
    func highlightAnnotation(_ tag: String?) {
        updateAnnotationColors()
        if pressedAnnotationLayer.superlayer == nil { layer.insertSublayer(pressedAnnotationLayer, at: 0) }
        let path = UIBezierPath()
        if let tag {
            for rect in annotationSegments[tag] ?? [] {
                path.append(UIBezierPath(roundedRect: rect.insetBy(dx: -2, dy: -1), cornerRadius: 3))
            }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        pressedAnnotationLayer.path = path.cgPath
        CATransaction.commit()
    }
    func invalidateHeaderSize() {
        headerWidth = nil
        setNeedsLayout()
    }
    private func viewportPosition(changes: ReaderTextChanges?) -> UITextPosition? {
        let visibleTop = contentOffset.y + adjustedContentInset.top
        guard visibleTop >= textContainerInset.top,
              let top = closestPosition(to: CGPoint(x: textContainerInset.left + 1, y: visibleTop)) else { return nil }
        guard let changes, let readingLayout else { return top }
        let index = offset(from: beginningOfDocument, to: top)
        guard let retained = readingLayout.entries.first(where: {
            NSMaxRange($0.documentRange) > index && changes.retaining($0.documentRange) != nil
        }), retained.documentRange.location > index,
              let position = position(from: beginningOfDocument, offset: retained.documentRange.location),
              caretRect(for: position).minY < bounds.maxY - adjustedContentInset.bottom else { return top }
        return position
    }
    func applyText(_ text: NSAttributedString, changes: ReaderTextChanges?) {
        let storage = textStorage
        let offset = contentOffset
        let topPosition = viewportPosition(changes: changes)
        let character = topPosition.map { self.offset(from: beginningOfDocument, to: $0) }
        let anchor = ViewportAnchor(offset: offset, character: character.map { changes?.position(afterUpdating: $0) ?? $0 },
                                    distance: topPosition.map { caretRect(for: $0).minY - offset.y } ?? 0)
        let selection = selectedRange
        let update = {
            storage.beginEditing()
            for edit in (changes?.edits ?? []).reversed() {
                storage.replaceCharacters(in: edit.previous, with: text.attributedSubstring(from: edit.current))
            }
            let full = NSRange(location: 0, length: text.length)
            text.enumerateAttributes(in: full) { attributes, range, _ in
                var position = range.location
                while position < NSMaxRange(range) {
                    var existing = NSRange()
                    let current = storage.attributes(at: position, longestEffectiveRange: &existing, in: range)
                    let length = NSMaxRange(existing) - position
                    if !NSDictionary(dictionary: attributes).isEqual(to: current) {
                        storage.setAttributes(attributes, range: NSRange(location: position, length: length))
                    }
                    position += length
                }
            }
            storage.endEditing()
        }
        if let content = textLayoutManager?.textContentManager { content.performEditingTransaction(update) }
        else { update() }
        if let changes, selection.location != NSNotFound, selection.length > 0 || isFirstResponder {
            let target: NSRange
            if let retained = changes.retaining(selection) {
                target = retained
            } else {
                let start = changes.position(afterUpdating: selection.location)
                let end = changes.position(afterUpdating: NSMaxRange(selection))
                target = NSRange(location: start, length: max(0, end - start))
            }
            if selectedRange != target { selectedRange = target }
        }
        viewportAnchor = anchor
        setNeedsLayout()
    }
    func invalidateReaderGeometry() {
        invalidateHeaderSize()
        attachmentWidth = nil; markerViewport = nil
        annotationSegments.removeAll(); attachments.removeAll()
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, _, _ in
            if let attachment = value as? NSTextAttachment { attachments.append(attachment) }
        }
    }
    private func updatePronunciations() {
        guard !updatingPronunciations else { return }
        updatingPronunciations = true
        defer { updatingPronunciations = false }
        guard let manager = textLayoutManager, let storage = manager.textContentManager,
              let viewport = manager.textViewportLayoutController.viewportRange else { return }
        let start = storage.offset(from: storage.documentRange.location, to: viewport.location)
        let end = storage.offset(from: storage.documentRange.location, to: viewport.endLocation)
        guard start >= 0, end >= start else { return }
        let visible = NSRange(location: start, length: end - start)
        var displayed = Set<Int>()
        for ruby in rubySpans where NSIntersectionRange(ruby.range, visible).length > 0 {
            let base = rect(for: ruby.range)
            guard !base.isEmpty, base.intersects(bounds) else { continue }
            let label = pronunciationLabels[ruby.range.location] ?? UILabel()
            if label.superview == nil {
                label.isUserInteractionEnabled = false
                label.isAccessibilityElement = false
                label.textAlignment = .center
                label.textColor = .secondaryLabel
                addSubview(label)
            }
            label.text = ruby.pronunciation
            label.font = LeximoryTypography.face("LeximorySongJP-Regular", size: LeximoryPalette.readingFont.pointSize * 0.48)
            let width = max(base.width, label.sizeThatFits(.zero).width)
            label.frame = CGRect(x: base.midX - width / 2, y: base.minY - label.font.lineHeight + 1,
                                 width: width, height: label.font.lineHeight)
            pronunciationLabels[ruby.range.location] = label
            displayed.insert(ruby.range.location)
        }
        for key in pronunciationLabels.keys.filter({ !displayed.contains($0) }) {
            pronunciationLabels.removeValue(forKey: key)?.removeFromSuperview()
        }
    }

}

@MainActor final class AnnotationTapRecognizer: UIGestureRecognizer {
    weak var reader: RubyTextView?
    private var origin = CGPoint.zero
    private var point = CGPoint.zero
    private var started: TimeInterval = 0
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard numberOfTouches <= 1 else { state = .failed; reader?.highlightAnnotation(nil); return }
        if let reader, let touch = touches.first {
            origin = touch.location(in: reader); started = touch.timestamp
            point = origin
            reader.highlightAnnotation(reader.annotation(at: touch.location(in: reader))?.occurrence.tag)
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let reader, let touch = touches.first else { return }
        let point = touch.location(in: reader)
        if hypot(point.x - origin.x, point.y - origin.y) > 8 { state = .failed; reader.highlightAnnotation(nil) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let touch = touches.first, touch.timestamp - started < 0.35 else {
            state = .failed; reader?.highlightAnnotation(nil); return
        }
        if let reader { point = touch.location(in: reader) }
        state = .ended
    }
    override func location(in view: UIView?) -> CGPoint { reader?.convert(point, to: view) ?? point }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        reader?.highlightAnnotation(nil)
        state = .failed
    }
    override func reset() { super.reset(); reader?.highlightAnnotation(nil) }
}

@MainActor final class AnnotationPopoverController: UIHostingController<AnyView>, UIPopoverPresentationControllerDelegate {
    var onDismiss: (() -> Void)?
    var afterDismiss: (() -> Void)?
    private(set) var isClosing = false
    private var dismissalFinished = false
    private var isOpening = false
    private var pendingDismissal: (animated: Bool, completion: (() -> Void)?)?
    func show(from presenter: UIViewController) {
        isOpening = true
        presenter.present(self, animated: !UIAccessibility.isReduceMotionEnabled) { [self] in
            isOpening = false
            if let pending = pendingDismissal {
                pendingDismissal = nil
                dismiss(animated: pending.animated, completion: pending.completion)
            }
        }
    }
    func setContent(_ content: AnyView, sourceView: UIView, sourceRect: CGRect) {
        modalPresentationStyle = .popover
        sizingOptions = .preferredContentSize
        safeAreaRegions = []
        view.backgroundColor = .clear
        guard let popover = popoverPresentationController, let window = sourceView.window else { return }
        popover.sourceView = sourceView; popover.sourceRect = sourceRect
        popover.delegate = self
        popover.canOverlapSourceViewRect = false
        let available = window.safeAreaLayoutGuide.layoutFrame.inset(by: popover.popoverLayoutMargins)
        let anchor = sourceView.convert(sourceRect, to: window)
        let clearance = max(popover.popoverLayoutMargins.top, popover.popoverLayoutMargins.left)
        let spaces: [(UIPopoverArrowDirection, CGSize)] = [
            (.up, CGSize(width: available.width, height: available.maxY - anchor.maxY - clearance)),
            (.down, CGSize(width: available.width, height: anchor.minY - available.minY - clearance)),
            (.left, CGSize(width: available.maxX - anchor.maxX - clearance, height: available.height)),
            (.right, CGSize(width: anchor.minX - available.minX - clearance, height: available.height))
        ]
        rootView = content
        let eligible = spaces.filter { $0.1.width >= 240 && $0.1.height > 0 }
        let widest = min(400, available.width)
        let naturalHeight = sizeThatFits(in: CGSize(width: widest, height: .greatestFiniteMagnitude)).height
        let wideFits = eligible.filter { min(400, $0.1.width) == widest && naturalHeight <= $0.1.height }
        var heights: [CGFloat: CGFloat] = [widest: naturalHeight]
        let candidates = (wideFits.isEmpty ? eligible : wideFits).map { direction, space in
            let width = min(400, space.width)
            let height = heights[width] ?? sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
            heights[width] = height
            return (direction: direction, size: CGSize(width: width, height: height), space: space)
        }
        let fitting = candidates.filter { $0.size.height <= $0.space.height }
        let chosen = fitting.max {
            if $0.size.width != $1.size.width { return $0.size.width < $1.size.width }
            return $0.space.height < $1.space.height
        } ?? candidates.max { $0.space.height / $0.size.height < $1.space.height / $1.size.height }
        if let chosen {
            rootView = AnyView(content.frame(width: chosen.size.width))
            preferredContentSize = chosen.size
            popover.permittedArrowDirections = chosen.direction
        }
    }
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        guard presentedViewController == nil else { super.dismiss(animated: flag, completion: completion); return }
        isClosing = true
        if isOpening {
            pendingDismissal = (flag, completion)
            return
        }
        super.dismiss(animated: flag) { [self] in
            finishDismissal()
            completion?()
        }
    }
    func presentationControllerWillDismiss(_ presentationController: UIPresentationController) { isClosing = true }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finishDismissal() }
    private func finishDismissal() {
        guard !dismissalFinished else { return }
        dismissalFinished = true
        let dismissed = onDismiss, reopen = afterDismiss
        onDismiss = nil; afterDismiss = nil
        dismissed?()
        reopen?()
    }
}

struct AnnotationPopover: UIViewControllerRepresentable {
    @Binding var item: DefinitionPresentation?
    let anchor: CGRect
    let client: MobileClient?
    let language: String
    var passthroughView: UIView? = nil
    @Environment(\.nativeSync) private var sync
    @Environment(\.browserWorkspace) private var workspace
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> Presenter {
        let host = Presenter()
        host.onReady = { [weak coordinator = context.coordinator, weak host] in
            if let host { coordinator?.update(host) }
        }
        return host
    }
    func updateUIViewController(_ host: Presenter, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(host)
    }
    static func dismantleUIViewController(_ host: Presenter, coordinator: Coordinator) {
        host.onReady = nil; coordinator.popover?.afterDismiss = nil; coordinator.popover?.dismiss(animated: false)
    }
    final class Presenter: UIViewController {
        var onReady: (() -> Void)?
        override func loadView() { view = UIView(); view.backgroundColor = .clear; view.isUserInteractionEnabled = false }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); onReady?() }
    }
    @MainActor final class Coordinator {
        var parent: AnnotationPopover
        weak var popover: AnnotationPopoverController?
        private var identity: UUID?
        private var rect = CGRect.null
        private var viewport = CGSize.zero
        init(_ parent: AnnotationPopover) { self.parent = parent }
        func update(_ host: Presenter) {
            guard let window = host.view.window else { return }
            guard let item = parent.item else {
                popover?.afterDismiss = nil
                if popover?.isClosing == false { popover?.dismiss(animated: !UIAccessibility.isReduceMotionEnabled) }
                return
            }
            if let closing = popover, closing.isClosing {
                closing.afterDismiss = { [weak self, weak host] in
                    if let host { self?.update(host) }
                }
                return
            }
            let anchor = host.view.convert(parent.anchor, from: nil)
            guard identity != item.requestID || rect != anchor || viewport != window.bounds.size || popover == nil else { return }
            identity = item.requestID; rect = anchor; viewport = window.bounds.size
            let existing = popover
            let controller = existing ?? AnnotationPopoverController(rootView: AnyView(EmptyView()))
            let content = DefinitionView(item: item, client: parent.client, language: parent.language, isPopover: true,
                closeTray: { [weak controller] in controller?.dismiss(animated: true) })
                .id(item.id).environment(\.nativeSync, parent.sync).environment(\.browserWorkspace, parent.workspace)
            controller.setContent(AnyView(content), sourceView: host.view, sourceRect: anchor)
            controller.popoverPresentationController?.passthroughViews = parent.passthroughView.map { [$0] }
            controller.onDismiss = { [weak self, weak controller] in
                guard let self, self.popover === controller else { return }
                self.popover = nil
                if self.parent.item?.requestID == item.requestID { self.parent.item = nil }
            }
            popover = controller
            if existing == nil { controller.show(from: host) }
        }
    }
}

private extension UIFont {
    func withMonospacedDesign() -> UIFont {
        LeximoryTypography.face("SourceCodePro-Medium", size: pointSize)
    }
}

/// The annotation underline as the reader draws it: a 2 pt rounded rule along the bottom of each
/// line segment, broken where glyph ink crosses it. Shared with 注解词汇难度's sample paragraph.
@MainActor extension UITextView {
    static func annotationUnderline(below segment: CGRect, clearance: CGPath) -> CGPath {
        let underline = CGRect(x: segment.minX + 1, y: segment.maxY - 3, width: max(1, segment.width - 2), height: 2)
        return UIBezierPath(roundedRect: underline, cornerRadius: underline.height / 2).cgPath.subtracting(clearance)
    }
    /// Glyph ink in `range`, widened by a native-looking gap for underlines to skip.
    func inkClearance(for range: NSRange) -> CGPath {
        let ink = CGMutablePath()
        guard let manager = textLayoutManager, let storage = manager.textContentManager,
              let start = storage.location(storage.documentRange.location, offsetBy: range.location),
              let end = storage.location(start, offsetBy: range.length) else { return ink }
        manager.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            guard fragment.rangeInElement.location.compare(end) == .orderedAscending else { return false }
            let base = storage.offset(from: storage.documentRange.location, to: fragment.rangeInElement.location)
            let frame = fragment.layoutFragmentFrame.offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
            for line in fragment.textLineFragments {
                let text = line.attributedString, string = text.string as NSString
                let local = NSIntersectionRange(line.characterRange, NSRange(location: range.location - base, length: range.length))
                var index = local.location
                while index < NSMaxRange(local) {
                    let composed = string.rangeOfComposedCharacterSequence(at: index)
                    defer { index = NSMaxRange(composed) }
                    guard let font = text.attribute(.font, at: index, effectiveRange: nil) as? UIFont else { continue }
                    var characters = Array(string.substring(with: composed).utf16)
                    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
                    guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count), glyphs[0] != 0 else { continue }
                    var placement = CGAffineTransform(a: 1, b: 0, c: 0, d: -1,
                        tx: frame.minX + line.typographicBounds.minX + line.locationForCharacter(at: index).x,
                        ty: frame.minY + line.typographicBounds.minY + line.glyphOrigin.y)
                    if let glyph = CTFontCreatePathForGlyph(font, glyphs[0], &placement) { ink.addPath(glyph) }
                }
            }
            return true
        }
        return ink.copy(strokingWithWidth: 3, lineCap: .round, lineJoin: .round, miterLimit: 1).union(ink)
    }
    func segments(for range: NSRange) -> [CGRect] {
        guard let manager = textLayoutManager, let storage = manager.textContentManager,
              let start = storage.location(storage.documentRange.location, offsetBy: range.location),
              let end = storage.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return [] }
        var rectangles: [CGRect] = []
        manager.enumerateTextSegments(in: textRange, type: .standard, options: .rangeNotRequired) { _, frame, _, _ in
            if !frame.isEmpty {
                rectangles.append(frame.offsetBy(dx: self.textContainerInset.left, dy: self.textContainerInset.top))
            }
            return true
        }
        return rectangles
    }
}

@MainActor private extension UITextView {
    func presentationRect(for range: NSRange) -> CGRect {
        let rect = rect(for: range).offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        guard !rect.isEmpty else { return .zero }
        return CGRect(x: min(max(0, rect.minX), max(0, bounds.width - rect.width)),
                      y: min(max(0, rect.minY), max(0, bounds.height - rect.height)),
                      width: min(rect.width, bounds.width), height: min(rect.height, bounds.height))
    }
    func boundingRect(for range: NSRange) -> CGRect {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let selection = textRange(from: start, to: end) else { return .zero }
        let result = selectionRects(for: selection).reduce(CGRect.null) { $0.union($1.rect) }
        return result.isNull ? firstRect(for: selection) : result
    }
    func rect(for range: NSRange) -> CGRect {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let selection = textRange(from: start, to: end) else { return .zero }
        return firstRect(for: selection)
    }
}

/// Owns presentation only; reading adapters retain their captured selection and authorization.
@MainActor final class ReadingGlassMenu: UIView, UIScrollViewDelegate {
    private static weak var current: ReadingGlassMenu?
    private static weak var pendingSource: UIView?
    private static var presentationID = UUID()
    private weak var source: UIView?
    private let panel = UIVisualEffectView()
    private let motionHost = UIView()
    private var glass: UIGlassEffect?
    private var enteredAt: CFTimeInterval?
    private var isClosing = false
    private var sourceBounds: CGRect = .zero
    private var sourceFrame: CGRect = .zero
    private var didDismiss: (() -> Void)?
    private var monitor: Timer?
    private var selectionRange: NSRange?
    private var pdfText: String?
    private var actions: [UIMenuElement] = []
    private var anchor: CGRect = .zero
    private var safeBounds: CGRect = .zero
    private weak var rail: UIScrollView?
    private weak var overflowButton: UIButton?
    private var content: UIView?
    private weak var primarySurface: UIView?
    private var observedScrollViews: [(UIScrollView, CGPoint)] = []

    @discardableResult static func present(from source: UIView, rect: CGRect, elements: [UIMenuElement], onDismiss: (() -> Void)? = nil) -> UIMenu {
        // Keep the native responder and selection handles, suppress only its menu.
        let request = UUID()
        presentationID = request; pendingSource = source
        DispatchQueue.main.async { [weak source] in
            guard presentationID == request, let source, let window = source.window, !rect.isEmpty else { return }
            current?.close(animated: false)
            let menu = ReadingGlassMenu(frame: window.bounds)
            menu.overrideUserInterfaceStyle = source.traitCollection.userInterfaceStyle
            menu.source = source
            menu.didDismiss = onDismiss
            menu.sourceBounds = source.bounds
            menu.selectionRange = (source as? UITextView)?.selectedRange
            menu.pdfText = (source as? PDFView)?.currentSelection?.string
            @MainActor func collectScrolls(_ view: UIView) {
                if let scroll = view as? UIScrollView { menu.observedScrollViews.append((scroll, scroll.contentOffset)) }
                view.subviews.forEach(collectScrolls)
            }
            collectScrolls(source)
            var ancestor = source.superview
            while let view = ancestor {
                if let scroll = view as? UIScrollView { menu.observedScrollViews.append((scroll, scroll.contentOffset)) }
                ancestor = view.superview
            }
            menu.sourceFrame = source.convert(source.bounds, to: window)
            menu.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            menu.configure(elements: elements, anchor: source.convert(rect, to: window), window: window)
            window.addSubview(menu)
            current = menu
            menu.reveal()
        }
        return UIMenu(children: [])
    }

    static func dismiss(from source: UIView) {
        if pendingSource === source { presentationID = UUID(); pendingSource = nil }
        if current?.source === source { current?.close() }
    }

    private func configure(elements: [UIMenuElement], anchor: CGRect, window: UIWindow) {
        if UIAccessibility.isReduceTransparencyEnabled {
            panel.backgroundColor = .secondarySystemBackground
        } else {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            self.glass = glass
        }
        panel.layer.cornerRadius = 26
        panel.clipsToBounds = true
        addSubview(motionHost)
        motionHost.addSubview(panel)
        func flattened(_ elements: [UIMenuElement]) -> [UIMenuElement] {
            elements.flatMap { ($0 as? UIMenu).map { flattened($0.children) } ?? [$0] }
        }
        let all = flattened(elements)
        actions = all.filter { $0.title == ReadingSelectionMenu.lookupTitle }
            + all.filter { $0.title == ReadingSelectionMenu.highlightTitle }
            + all.filter { $0.title != ReadingSelectionMenu.lookupTitle && $0.title != ReadingSelectionMenu.highlightTitle }
        self.anchor = anchor
        safeBounds = window.bounds.inset(by: window.safeAreaInsets).insetBy(dx: 16, dy: 10)
        renderRail()
        accessibilityViewIsModal = false
        monitor = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let source = self.source, source.window != nil,
                      source.bounds == self.sourceBounds,
                      (source as? UITextView)?.selectedRange == self.selectionRange,
                      (source as? PDFView)?.currentSelection?.string == self.pdfText,
                      self.observedScrollViews.allSatisfy({ $0.0.contentOffset == $0.1 }),
                      source.convert(source.bounds, to: source.window) == self.sourceFrame else { self.close(); return }
                if self.overrideUserInterfaceStyle != source.traitCollection.userInterfaceStyle {
                    self.overrideUserInterfaceStyle = source.traitCollection.userInterfaceStyle
                }
            }
        }
    }

    private func renderRail() {
        let endPadding: CGFloat = 4
        let availableWidth = safeBounds.width - endPadding * 2
        let row = makeRow()
        row.spacing = 4
        row.accessibilityIdentifier = "reading-selection-compact"
        let primary = actions.first { $0.title == ReadingSelectionMenu.lookupTitle }
        let trailing = actions.filter { $0 !== primary }
        var primaryWidth: CGFloat = 0
        var height: CGFloat = 44
        if let primary {
            let button = makeButton(primary)
            let size = button.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            primaryWidth = min(size.width, availableWidth * 0.5)
            height = max(height, size.height)
            button.widthAnchor.constraint(equalToConstant: primaryWidth).isActive = true
            row.addArrangedSubview(button)
        }
        let scroller = UIScrollView()
        scroller.accessibilityIdentifier = "reading-selection-rail"
        scroller.showsHorizontalScrollIndicator = false
        scroller.bounces = false
        scroller.delegate = self
        rail = scroller
        let strip = makeRow(); strip.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(strip)
        var total: CGFloat = 0
        for (index, element) in trailing.enumerated() {
            if index > 0 {
                let divider = UIView(); divider.backgroundColor = UIColor.separator.withAlphaComponent(0.3)
                divider.widthAnchor.constraint(equalToConstant: 0.5).isActive = true
                divider.heightAnchor.constraint(equalToConstant: 18).isActive = true
                strip.addArrangedSubview(divider); total += 0.5
            }
            let button = makeButton(element)
            let measured = button.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            total += measured.width; height = max(height, measured.height)
            button.widthAnchor.constraint(equalToConstant: measured.width).isActive = true
            strip.addArrangedSubview(button)
        }
        let gap: CGFloat = primary == nil || trailing.isEmpty ? 0 : 4
        let overflow = primaryWidth + gap + total > availableWidth
        let arrowWidth: CGFloat = overflow ? 40 : 0
        let viewport = max(0, min(total, availableWidth - primaryWidth - gap - arrowWidth))
        if !trailing.isEmpty {
            row.addArrangedSubview(scroller)
            NSLayoutConstraint.activate([
                scroller.widthAnchor.constraint(equalToConstant: viewport),
                scroller.heightAnchor.constraint(equalToConstant: height),
                strip.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor),
                strip.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor),
                strip.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
                strip.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
                strip.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor)
            ])
        }
        if overflow {
            let more = makeButton(UIAction(title: String(localized: "更多"), image: UIImage(systemName: "chevron.right")) { [weak self] _ in self?.advanceRail() }, dismisses: false, iconOnly: true)
            more.widthAnchor.constraint(equalToConstant: 36).isActive = true
            more.heightAnchor.constraint(equalToConstant: 36).isActive = true
            row.addArrangedSubview(more); overflowButton = more
        }
        let size = CGSize(width: primaryWidth + gap + viewport + arrowWidth + endPadding * 2, height: height)
        let above = anchor.minY - size.height - 10
        let y = above >= safeBounds.minY ? above : min(safeBounds.maxY - size.height, anchor.maxY + 10)
        panel.frame = CGRect(x: min(max(safeBounds.minX, anchor.midX - size.width / 2), safeBounds.maxX - size.width), y: max(safeBounds.minY, y), width: size.width, height: size.height)
        motionHost.frame = panel.frame
        motionHost.layer.shadowColor = UIColor.black.cgColor
        motionHost.layer.shadowOpacity = 0.14
        motionHost.layer.shadowRadius = 20
        motionHost.layer.shadowOffset = CGSize(width: 0, height: 6)
        motionHost.layer.shadowPath = UIBezierPath(roundedRect: motionHost.bounds, cornerRadius: size.height / 2).cgPath
        panel.frame = motionHost.bounds
        panel.layer.cornerRadius = size.height / 2
        row.frame = panel.bounds.insetBy(dx: endPadding, dy: 0)
        panel.contentView.addSubview(row); content = row
        row.layoutIfNeeded()
        primarySurface?.layer.cornerRadius = max(0, (height - 8) / 2)
        scrollViewDidScroll(scroller)
    }

    private func advanceRail() {
        guard let rail else { return }
        let end = max(0, rail.contentSize.width - rail.bounds.width)
        let target: CGFloat
        if rail.contentOffset.x >= end - 1 { target = 0 }
        else {
            target = min(end, rail.contentOffset.x + rail.bounds.width)
        }
        rail.setContentOffset(CGPoint(x: target, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let button = overflowButton else { return }
        let atEnd = scrollView.contentOffset.x >= scrollView.contentSize.width - scrollView.bounds.width - 1
        button.accessibilityLabel = atEnd ? String(localized: "返回") : String(localized: "更多")
        button.accessibilityIdentifier = atEnd ? "reading-selection-返回" : "reading-selection-更多"
        let icon = button.subviews.compactMap { $0 as? UIStackView }.first?.arrangedSubviews.compactMap { $0 as? UIImageView }.first
        icon?.image = UIImage(systemName: atEnd ? "chevron.left" : "chevron.right")
    }

    private func makeRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal; row.spacing = 0; row.alignment = .center
        return row
    }

    private func makeButton(_ element: UIMenuElement, dismisses: Bool = true, iconOnly: Bool = false) -> UIButton {
        let primary = element.title == ReadingSelectionMenu.lookupTitle
        let button = SelectionGlassButton(type: .custom)
        if let action = element as? UIAction {
            button.addAction(action, for: .touchUpInside)
            button.isEnabled = !action.attributes.contains(.disabled)
        } else if let command = element as? UICommand {
            button.isEnabled = !command.attributes.contains(.disabled)
            button.addAction(UIAction { [weak self] _ in
                guard let source = self?.source else { return }
                UIApplication.shared.sendAction(command.action, to: nil, from: source, for: nil)
            }, for: .touchUpInside)
        }
        let destructive = (element as? UIAction)?.attributes.contains(.destructive) == true
        let ink: UIColor = destructive ? .systemRed : primary ? .white : .label
        let content = UIStackView()
        content.axis = .horizontal; content.alignment = .center; content.spacing = 6
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        let utilitySymbol = ReadingSelectionMenu.isDictionary(element) ? "character.book.closed" : "doc.on.doc"
        let image = element.image ?? UIImage(systemName: (element as? UIAction)?.identifier == ReadingSelectionMenu.searchIdentifier ? "magnifyingglass" : utilitySymbol)
        let icon = UIImageView(image: image)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        icon.contentMode = .scaleAspectFit; icon.tintColor = ink
        icon.widthAnchor.constraint(equalToConstant: element.title.isEmpty ? 24 : 17).isActive = true
        icon.heightAnchor.constraint(equalToConstant: element.title.isEmpty ? 24 : 17).isActive = true
        if primary || element.title == ReadingSelectionMenu.highlightTitle || iconOnly || element.title.isEmpty {
            content.addArrangedSubview(icon)
        }
        if !iconOnly && !element.title.isEmpty {
            let label = ReadingMenuLabel()
            label.text = element.title
            let learningAction = primary || element.title == ReadingSelectionMenu.highlightTitle
            let face = learningAction ? ReadingMenuTypography.learningFont() : LeximoryTypography.interfaceUI(15)
            label.font = ReadingMenuTypography.scaled(face)
            label.numberOfLines = 1
            if primary { label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.8 }
            label.textColor = ink
            label.setContentCompressionResistancePriority(primary ? .defaultHigh : .required, for: .horizontal)
            content.addArrangedSubview(label)

        }
        if primary {
            let wash = UIView()
            wash.isUserInteractionEnabled = false
            primarySurface = wash
            wash.backgroundColor = UIColor(red: 67 / 255, green: 73 / 255, blue: 67 / 255, alpha: 1)
            wash.layer.borderWidth = 0.5
            wash.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
            wash.layer.cornerRadius = 18
            wash.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(wash)
            NSLayoutConstraint.activate([
                wash.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                wash.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                wash.topAnchor.constraint(equalTo: button.topAnchor, constant: 4),
                wash.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -4)
            ])
        }
        if element.title == ReadingSelectionMenu.highlightTitle {
            content.removeArrangedSubview(icon); icon.removeFromSuperview()
            let well = UIView()
            well.backgroundColor = UIColor { traits in
                EbookHighlightColor.sage.ink.withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.3 : 0.65)
            }
            well.layer.cornerRadius = 6
            well.widthAnchor.constraint(equalToConstant: 23).isActive = true
            well.heightAnchor.constraint(equalToConstant: 23).isActive = true
            icon.translatesAutoresizingMaskIntoConstraints = false
            well.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: well.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: well.centerYAnchor)
            ])
            content.insertArrangedSubview(well, at: 0)
        }
        button.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: iconOnly ? 0 : primary ? 14 : 10),
            content.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: iconOnly ? 0 : primary ? -14 : -10),
            content.topAnchor.constraint(equalTo: button.topAnchor, constant: iconOnly ? 0 : 8),
            content.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: iconOnly ? 0 : -8),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: iconOnly ? 36 : 44),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: iconOnly ? 36 : 44)
        ])
        button.backgroundColor = iconOnly ? UIColor.tertiaryLabel.withAlphaComponent(0.08) : .clear
        button.layer.cornerRadius = 22
        button.configureHighlight(primary: primary, iconOnly: iconOnly, below: content)
        content.alpha = button.isEnabled ? 1 : 0.3
        button.isAccessibilityElement = true
        button.accessibilityIdentifier = (element as? UIAction)?.identifier == ReadingSelectionMenu.searchIdentifier
            ? "reading-selection-web-search"
            : "reading-selection-" + (element.title.isEmpty ? ((element as? UIAction)?.discoverabilityTitle ?? "color") : element.title)
        button.accessibilityLabel = element.accessibilityLabel ?? (element.title.isEmpty ? (element as? UIAction)?.discoverabilityTitle : element.title)
        if dismisses {
            button.addAction(UIAction { [weak self] _ in
                self?.close()
            }, for: .touchUpInside)
        }
        return button
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard motionHost.frame.contains(point) else {
            if event?.type == .touches { close() }
            return nil
        }
        return super.hitTest(point, with: event)
    }

    override func accessibilityPerformEscape() -> Bool { close(); return true }

    private func reveal() {
        panel.effect = glass
        content?.alpha = 1
        let frame = motionHost.frame
        let pivot = CGPoint(x: min(1, max(0, (anchor.midX - frame.minX) / frame.width)),
                            y: anchor.midY < frame.midY ? 0 : 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        motionHost.layer.anchorPoint = pivot
        motionHost.layer.position = CGPoint(x: frame.minX + frame.width * pivot.x,
                                       y: frame.minY + frame.height * pivot.y)
        motionHost.layer.opacity = 1
        motionHost.layer.setAffineTransform(.identity)
        CATransaction.commit()
        enteredAt = CACurrentMediaTime()
        motionHost.layer.add(ReadingMenuMotion.animation(entering: true, reduceMotion: UIAccessibility.isReduceMotionEnabled),
                        forKey: "selection-menu-transition")
    }

    private func close(animated: Bool = true) {
        if isClosing {
            if !animated { motionHost.layer.removeAllAnimations(); removeFromSuperview() }
            return
        }
        isClosing = true
        monitor?.invalidate(); monitor = nil
        if Self.current === self { Self.current = nil }
        let completion = didDismiss; didDismiss = nil; completion?()
        guard animated else { motionHost.layer.removeAllAnimations(); removeFromSuperview(); return }
        isUserInteractionEnabled = false
        let presentation = motionHost.layer.presentation()
        let scale = presentation.map { Double($0.transform.m11) } ?? 1
        let opacity = presentation.map { Double($0.opacity) } ?? 1
        let elapsed = enteredAt.map { CACurrentMediaTime() - $0 } ?? 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperview() }
        motionHost.layer.removeAnimation(forKey: "selection-menu-transition")
        motionHost.layer.opacity = 0
        motionHost.layer.add(ReadingMenuMotion.animation(entering: false, fromScale: scale, fromOpacity: opacity,
            velocity: elapsed < 0.4 ? ReadingMenuMotion.entranceVelocity(at: elapsed) : 0,
            reduceMotion: UIAccessibility.isReduceMotionEnabled), forKey: "selection-menu-transition")
        CATransaction.commit()
    }

}

@MainActor enum ReadingMenuTypography {
    private static let learningSample = ReadingSelectionMenu.lookupTitle + ReadingSelectionMenu.highlightTitle
    private static let utilitySample = ReadingSelectionMenu.dictionaryTitle + ReadingSelectionMenu.copyTitle

    static func learningFont(interface: String? = Bundle.main.preferredLocalizations.first) -> UIFont {
        let reference = LeximoryTypography.interfaceUI(15)
        let face: UIFont
        switch interface {
        // Chinese: the display voice. Cascade descriptors discard 吉祥宋's scale matrix,
        // so use the face directly and match its ink height to the utility face.
        case let code? where code.hasPrefix("zh"):
            face = LeximoryTypography.face("Fontquan-XinYiJiXiangSong-Regular", size: 15)
        // Japanese: Leximory Display JP; 吉祥宋 has no kana and draws mainland forms.
        case "ja":
            face = LeximoryTypography.displayUI(15, japaneseInterface: true)
        // Latin interfaces: EB Garamond is too delicate at menu size, so set learning
        // actions apart by weight instead.
        default:
            return LeximoryTypography.interfaceUI(15, semibold: true)
        }
        let ratio = inkBounds(text: utilitySample, font: reference).height
            / inkBounds(text: learningSample, font: face).height
        return face.withSize(15 * ratio)
    }

    /// The face at the subheadline's Dynamic Type size.
    static func scaled(_ font: UIFont) -> UIFont {
        UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: font)
    }

    static func inkBounds(text: String, font: UIFont) -> CGRect {
        CTLineGetBoundsWithOptions(line(text: text, font: font), [.useGlyphPathBounds])
    }

    private static func line(text: String, font: UIFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    }
}

/// Centers visible ink rather than the unrelated line boxes of the two font families.
final class ReadingMenuLabel: UILabel {
    override var intrinsicContentSize: CGSize {
        guard let text, let font else { return .zero }
        let ink = ReadingMenuTypography.inkBounds(text: text, font: font)
        return CGSize(width: ceil(ink.width), height: ceil(ink.height))
    }

    override func drawText(in rect: CGRect) {
        guard let text, let font, let context = UIGraphicsGetCurrentContext() else { return }
        let ink = ReadingMenuTypography.inkBounds(text: text, font: font)
        guard ink.width > 0, ink.height > 0 else { return }
        let scale = adjustsFontSizeToFitWidth ? min(1, max(minimumScaleFactor, bounds.width / ink.width)) : 1
        let color = textColor.resolvedColor(with: traitCollection).cgColor
        let attributed = NSAttributedString(string: text, attributes: [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: bounds.midX - ink.midX * scale,
                            y: bounds.midY + ink.midY * scale)
        context.scaleBy(x: scale, y: -scale)
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

// Fitted to the supplied ScreenRecording_10-31-2026 18-25-33_1.mov using its frame timestamps.
// Scale and opacity have separate tracks; the pivot is the selection's nearest menu edge.
private enum ReadingMenuMotion {
    static func entranceVelocity(at time: Double) -> Double {
        let damping = 0.8485596031
        let frequency = 23.3779488791
        let damped = frequency * sqrt(1 - damping * damping)
        return (1 - 0.2505451395) * exp(-damping * frequency * time)
            * frequency * frequency / damped * sin(damped * time)
    }

    static func animation(entering: Bool, fromScale: Double = 1, fromOpacity: Double = 1,
                          velocity: Double = 0, reduceMotion: Bool) -> CAAnimationGroup {
        let duration = reduceMotion ? 0.12 : entering ? 0.4 : 0.25
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        let times: [Double]
        let values: [Double]
        if reduceMotion {
            times = [0, duration]; values = entering ? [0, 1] : [fromOpacity, 0]
        } else if entering {
            times = [0, 0.01389, 0.03056, 0.04723, 0.06389, 0.08056, 0.09723, 0.11389,
                     0.13056, 0.14723, 0.16389, 0.18056, 0.19723, duration]
            values = [0, 0.004, 0.255, 0.424, 0.569, 0.694, 0.8, 0.859, 0.914, 0.937, 0.98, 0.996, 1, 1]
        } else {
            times = [0, 0.01667, 0.03333, 0.05, 0.06667, 0.08333, 0.1, 0.11667,
                     0.13333, 0.15, 0.16667, 0.18333, 0.2, 0.21667, 0.23333, duration]
            values = [1, 0.976, 0.91, 0.796, 0.69, 0.561, 0.455, 0.345,
                      0.247, 0.184, 0.118, 0.078, 0.059, 0.031, 0.008, 0].map { $0 * fromOpacity }
        }
        opacity.keyTimes = times.map { NSNumber(value: $0 / duration) }
        opacity.values = values
        opacity.calculationMode = .linear
        opacity.duration = duration
        var tracks: [CAAnimation] = [opacity]
        if !reduceMotion {
            let damping = entering ? 0.8485596031 : 0.8102735550
            let frequency = entering ? 23.3779488791 : 19.2726324483
            let start = entering ? 0.2505451395 : fromScale
            let target = entering ? 1 : 0.2264864855
            let spring = CASpringAnimation(keyPath: "transform.scale")
            spring.mass = 1
            spring.stiffness = frequency * frequency
            spring.damping = 2 * damping * frequency
            spring.initialVelocity = abs(target - start) > 0.0001 ? velocity / (target - start) : 0
            spring.fromValue = start
            spring.toValue = target
            spring.duration = duration
            spring.timingFunction = CAMediaTimingFunction(name: .linear)
            tracks.append(spring)
        }
        let group = CAAnimationGroup()
        group.animations = tracks
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .linear)
        return group
    }
}

private final class SelectionGlassButton: UIButton {
    private let highlightSurface = UIView()
    private var highlightInsets = UIEdgeInsets.zero
    private var pointerInside = false

    func configureHighlight(primary: Bool, iconOnly: Bool, below content: UIView) {
        highlightInsets = iconOnly ? .zero : UIEdgeInsets(top: 4, left: primary ? 0 : 2, bottom: 4, right: primary ? 0 : 2)
        highlightSurface.isUserInteractionEnabled = false
        highlightSurface.backgroundColor = primary ? UIColor.white.withAlphaComponent(0.14) : .tertiarySystemFill
        highlightSurface.alpha = 0
        highlightSurface.layer.cornerCurve = .continuous
        insertSubview(highlightSurface, belowSubview: content)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hoverChanged(_:)))
        hover.cancelsTouchesInView = false
        addGestureRecognizer(hover)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        highlightSurface.frame = bounds.inset(by: highlightInsets)
        highlightSurface.layer.cornerRadius = highlightSurface.bounds.height / 2
    }

    override var isHighlighted: Bool {
        didSet { updateHighlight() }
    }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled { pointerInside = false }
            updateHighlight()
        }
    }

    @objc private func hoverChanged(_ recognizer: UIHoverGestureRecognizer) {
        pointerInside = recognizer.state == .began || recognizer.state == .changed
        updateHighlight()
    }

    private func updateHighlight() {
        let active = isEnabled && (isHighlighted || pointerInside)
        let alpha: CGFloat = active ? 0.6 : 0
        guard highlightSurface.alpha != alpha else { return }
        if active || !isEnabled || UIAccessibility.isReduceMotionEnabled {
            highlightSurface.layer.removeAllAnimations()
            highlightSurface.alpha = alpha
        } else {
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.highlightSurface.alpha = alpha
            }
        }
    }
}
