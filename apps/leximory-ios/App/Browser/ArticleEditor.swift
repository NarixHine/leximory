import SwiftUI
import WebKit
import ObjectiveC

@MainActor @Observable final class ArticleEditorController {
    /// Block styles follow Notes: three heading levels, body, then quotation and lists.
    enum Block: String, CaseIterable, Identifiable {
        case heading1, heading2, heading3, paragraph, quote, bulletList, orderedList
        var id: String { rawValue }
        var title: String {
            switch self {
            case .heading1: String(localized: "标题")
            case .heading2: String(localized: "小标题")
            case .heading3: String(localized: "副标题")
            case .paragraph: String(localized: "正文")
            case .quote: String(localized: "引用")
            case .bulletList: String(localized: "列表")
            case .orderedList: String(localized: "编号列表")
            }
        }
        var symbol: String {
            switch self {
            case .heading1: "textformat.size.larger"
            case .heading2: "textformat.size"
            case .heading3: "textformat.size.smaller"
            case .paragraph: "text.alignleft"
            case .quote: "text.quote"
            case .bulletList: "list.bullet"
            case .orderedList: "list.number"
            }
        }
        var isHeading: Bool { [.heading1, .heading2, .heading3].contains(self) }
    }
    struct Format: Equatable {
        var bold = false
        var italic = false
        var block = Block.paragraph
        var canUndo = false
        var canRedo = false
    }

    var ready = false
    var failed = false
    var format = Format()
    weak var web: WKWebView?

    func command(_ name: String) {
        Task { _ = try? await web?.callAsyncJavaScript("window.lexiEditor.command(name)", arguments: ["name": name], in: nil, contentWorld: .page) }
    }
    /// Choosing the current style again returns the block to body text.
    func setBlock(_ block: Block) {
        command(block == format.block && block != .paragraph ? Block.paragraph.rawValue : block.rawValue)
    }
    func endEditing() { command("blur") }
    func markdown() async throws -> String {
        guard ready, let web,
              let value = try await web.callAsyncJavaScript("return window.lexiEditor.markdown()", arguments: [:], in: nil, contentWorld: .page) as? String else { throw URLError(.cannotParseResponse) }
        return value
    }
    func receive(state event: [String: Any]) {
        let next = Format(bold: event["bold"] as? Bool ?? false, italic: event["italic"] as? Bool ?? false,
                          block: (event["block"] as? String).flatMap(Block.init(rawValue:)) ?? .paragraph,
                          canUndo: event["canUndo"] as? Bool ?? false, canRedo: event["canRedo"] as? Bool ?? false)
        if format != next { format = next }
    }
}

struct ArticleEditorPage: View {
    @Binding var content: String
    let language: String
    @State private var controller = ArticleEditorController()
    @State private var saveFailed = false
    @State private var committing = false
    @State private var edited = false
    @State private var confirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if controller.failed {
                LeximoryUnavailableView(String(localized: "未能打开正文"), systemImage: "doc.text") {
                    Button("重新打开正文") { controller = ArticleEditorController() }
                }
            } else {
                ArticleEditorSurface(content: content, language: language, controller: controller, disabled: committing) { edited = $0 != content }
                    .id(ObjectIdentifier(controller))
            }
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LeximoryPalette.paper)
            .navigationTitle("编辑全文").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    LeximorySheetCloseButton("取消") { if edited { confirmingDiscard = true } else { dismiss() } }
                        .disabled(committing)
                        .accessibilityIdentifier("article-editor-cancel")
                        .confirmationDialog("放弃对全文的修改？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                            Button("放弃修改", role: .destructive) { dismiss() }
                            Button("继续编辑", role: .cancel) { }
                        }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetConfirmButton(String(localized: "应用"), busy: committing, action: apply)
                        .disabled(!controller.ready || committing)
                        .accessibilityIdentifier("article-editor-done")
                }.sharedBackgroundVisibility(.hidden)
            }
            .navigationBarBackButtonHidden()
            .alert("修改未能应用", isPresented: $saveFailed) {
                Button("重试", action: apply)
                Button("好", role: .cancel) { }
            }
    }
    private func apply() {
        controller.endEditing()
        committing = true
        Task {
            defer { committing = false }
            do { content = try await controller.markdown(); dismiss() }
            catch { saveFailed = true }
        }
    }
}

/// The article set as it will be read. Formatting stays out of sight until the article has the caret.
struct ArticleEditorSurface: View {
    let content: String
    let language: String
    let controller: ArticleEditorController
    var disabled = false
    var contentChanged: ((String) -> Void)?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        ArticleEditorWebView(source: content, style: style, controller: controller, contentChanged: contentChanged)
            .overlay { if !controller.ready && !controller.failed { ReadingLoadingIndicator(String(localized: "正在打开全文"), background: LeximoryPalette.paper) } }
            .background(LeximoryPalette.paper)
            .tint(.primary).allowsHitTesting(!disabled)
    }
    private var style: ArticleEditorStyle {
        let wide = horizontalSizeClass == .regular && verticalSizeClass != .compact
        _ = dynamicTypeSize
        return ArticleEditorStyle(language: language, wide: wide)
    }
}

struct ArticleEditorStyle: Equatable {
    let language: String
    let wide: Bool
    var size: CGFloat
    var placeholder = String(localized: "在此输入或粘贴正文")

    init(language: String, wide: Bool = false) {
        self.language = language
        self.wide = wide
        size = UIFontMetrics(forTextStyle: .body).scaledValue(for: ReaderAttributes.ProseMetrics(language: language, wide: wide).size)
    }
    var options: [String: Any] {
        let metrics = ReaderAttributes.ProseMetrics(language: language, wide: wide)
        let codes = ["English": "en", "French": "fr", "Japanese": "ja", "Chinese": "zh-Hans"]
        return ["size": Double(size), "leading": Double(metrics.leading), "latin": metrics.latin, "wide": wide,
                "lang": codes[language] ?? "", "language": language, "placeholder": placeholder]
    }
    static var fonts: [String: String] {
        let faces = ["latin": ("EBGaramond", "ttf"), "latinItalic": ("EBGaramond-Italic", "ttf"),
                     "chinese": ("ChillDuanHeiSongRegular", "otf"), "chineseBold": ("ChillDuanHeiSongBold", "otf"),
                     "japanese": ("LeximorySongJP-Regular", "otf"), "display": ("jixiangsong", "ttf"),
                     "code": ("SourceCodePro-Medium", "ttf")]
        return faces.compactMapValues { Bundle.main.url(forResource: $0.0, withExtension: $0.1)?.absoluteString }
    }
}

/// Liquid Glass formatting that rides above the keyboard while the article is being edited.
struct ArticleFormatBar: View {
    let controller: ArticleEditorController
    var body: some View {
        let format = controller.format
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    Menu {
                        Picker("段落样式", selection: Binding(get: { format.block }, set: { controller.setBlock($0) })) {
                            ForEach(ArticleEditorController.Block.allCases.filter { $0.isHeading || $0 == .paragraph }) { block in
                                Label(block.title, systemImage: block.symbol).tag(block)
                            }
                        }.pickerStyle(.inline)
                        Picker("结构", selection: Binding(get: { format.block }, set: { controller.setBlock($0) })) {
                            ForEach([ArticleEditorController.Block.quote, .bulletList, .orderedList]) { block in
                                Label(block.title, systemImage: block.symbol).tag(block)
                            }
                        }.pickerStyle(.inline)
                    } label: {
                        HStack(spacing: 4) {
                            Text(format.block.title).interfaceFont(.body).contentTransition(.identity)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }.padding(.horizontal, 12).frame(minWidth: 72, minHeight: 44)
                    }
                    .accessibilityLabel("段落样式")
                    .accessibilityValue(format.block.title)
                    .accessibilityIdentifier("article-format-block")
                    toggle(String(localized: "粗体"), symbol: "bold", command: "bold", on: format.bold)
                    toggle(String(localized: "斜体"), symbol: "italic", command: "italic", on: format.italic)
                    Rectangle().fill(.separator).frame(width: 1, height: 20).padding(.horizontal, 4).accessibilityHidden(true)
                    action(String(localized: "撤销"), symbol: "arrow.uturn.backward", command: "undo").disabled(!format.canUndo)
                    action(String(localized: "重做"), symbol: "arrow.uturn.forward", command: "redo").disabled(!format.canRedo)
                }
                .padding(.horizontal, 4).padding(.vertical, 2)
                .glassEffect(.regular.interactive(), in: .capsule)
                Button("收起键盘", systemImage: "keyboard.chevron.compact.down") { controller.endEditing() }
                    .labelStyle(.iconOnly).font(.body)
                    .frame(width: 48, height: 48).contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityIdentifier("article-format-done")
            }
        }
        .buttonStyle(.plain).foregroundStyle(.primary)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity)
    }
    private func toggle(_ title: String, symbol: String, command: String, on: Bool) -> some View {
        Button(title, systemImage: symbol) { controller.command(command) }
            .labelStyle(.iconOnly).font(.body.weight(on ? .semibold : .regular))
            .frame(width: 36, height: 36)
            .background { if on { Circle().fill(Color.primary.opacity(0.12)) } }
            .frame(width: 44, height: 44).contentShape(.rect)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("article-format-" + command)
    }
    private func action(_ title: String, symbol: String, command: String) -> some View {
        Button(title, systemImage: symbol) { controller.command(command) }
            .labelStyle(.iconOnly).font(.body)
            .frame(width: 44, height: 44).contentShape(.rect)
            .accessibilityIdentifier("article-format-" + command)
    }
}

/// Hosts the format bar as the article's keyboard accessory, in place of WebKit's form navigation bar,
/// so it rides the keyboard (and the bottom edge with a hardware keyboard) wherever the editor appears.
final class ArticleEditorWeb: WKWebView {
    private var accessory: UIView?
    func installFormatBar(_ controller: ArticleEditorController) {
        let host = UIHostingController(rootView: ArticleFormatBar(controller: controller))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 60))
        container.autoresizingMask = .flexibleWidth
        container.backgroundColor = .clear
        host.view.frame = container.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(host.view)
        objc_setAssociatedObject(container, &Self.hostKey, host, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        accessory = container
        adoptAccessory()
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        adoptAccessory()
    }
    private static var hostKey: UInt8 = 0
    /// WebKit's content view owns first responder; give it a subclass whose accessory is ours.
    func adoptAccessory() {
        guard let content = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let base = object_getClass(content) else { return }
        let name = "LeximoryArticleEditorContent_" + NSStringFromClass(base)
        if NSStringFromClass(base) == name { return }
        let subclass: AnyClass
        if let existing = NSClassFromString(name) { subclass = existing } else {
            guard let created = objc_allocateClassPair(base, name, 0),
                  let method = class_getInstanceMethod(UIResponder.self, #selector(getter: UIResponder.inputAccessoryView)) else { return }
            let accessory: @convention(block) (UIView) -> UIView? = { view in
                var ancestor = view.superview
                while let current = ancestor, !(current is ArticleEditorWeb) { ancestor = current.superview }
                return (ancestor as? ArticleEditorWeb)?.accessory
            }
            class_addMethod(created, #selector(getter: UIResponder.inputAccessoryView), imp_implementationWithBlock(accessory), method_getTypeEncoding(method))
            objc_registerClassPair(created)
            subclass = created
        }
        object_setClass(content, subclass)
    }
}

struct ArticleEditorWebView: UIViewRepresentable {
    let source: String
    let style: ArticleEditorStyle
    let controller: ArticleEditorController
    var contentChanged: ((String) -> Void)?

    init(source: String, style: ArticleEditorStyle, controller: ArticleEditorController, contentChanged: ((String) -> Void)? = nil) {
        self.source = source; self.style = style; self.controller = controller; self.contentChanged = contentChanged
    }
    init(source: String, language: String, controller: ArticleEditorController, contentChanged: ((String) -> Void)? = nil) {
        self.init(source: source, style: ArticleEditorStyle(language: language), controller: controller, contentChanged: contentChanged)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(context.coordinator, name: "editor")
        let web = ArticleEditorWeb(frame: .zero, configuration: configuration)
        web.installFormatBar(controller)
        web.tintColor = .systemBlue
        web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear
        web.navigationDelegate = context.coordinator
        web.scrollView.keyboardDismissMode = .interactive
        controller.ready = false; controller.failed = false
        controller.web = web
        context.coordinator.appliedStyle = style
        // Read access covers the bundled faces, so the article is set in Leximory's own type.
        if let url = Bundle.main.url(forResource: "editor", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL)
        } else { controller.failed = true }
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        guard controller.ready, context.coordinator.appliedStyle != style else { return }
        context.coordinator.appliedStyle = style
        Task { _ = try? await web.callAsyncJavaScript("window.lexiEditor.style(options)", arguments: ["options": style.options], in: nil, contentWorld: .page) }
    }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "editor")
        web.navigationDelegate = nil
    }
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ArticleEditorWebView
        var appliedStyle: ArticleEditorStyle?
        init(_ parent: ArticleEditorWebView) { self.parent = parent }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let event = message.body as? [String: Any], let kind = event["kind"] as? String else { return }
            switch kind {
            case "ready":
                guard let web = parent.controller.web else { return }
                var options = parent.style.options
                options["fonts"] = ArticleEditorStyle.fonts
                appliedStyle = parent.style
                Task {
                    do {
                        _ = try await web.callAsyncJavaScript("window.lexiEditor.load(source, options)", arguments: ["source": parent.source, "options": options], in: nil, contentWorld: .page)
                    } catch { parent.controller.failed = true }
                }
            case "loaded": parent.controller.ready = true
            case "state": parent.controller.receive(state: event)
            case "change":
                if let markdown = event["markdown"] as? String { parent.contentChanged?(markdown) }
            default: break
            }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { (webView as? ArticleEditorWeb)?.adoptAccessory() }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { parent.controller.failed = true }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { parent.controller.failed = true }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            navigationAction.navigationType == .other && navigationAction.request.url?.isFileURL == true ? .allow : .cancel
        }
    }
}
