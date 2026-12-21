import SwiftUI
import LeximoryCore

struct ReviewExerciseView: View {
    @Bindable var model: ReviewModel
    let index: Int?
    let availableHeight: CGFloat
    @State private var contentHeight: CGFloat = 160
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focused = false
    @State private var composerHeight: CGFloat = 52
    @Environment(\.nativeSync) private var sync
    @ScaledMetric(relativeTo: .body) private var answerFontSize: CGFloat = ReviewStyle.answerSize
    private var answerFont: UIFont { LeximoryTypography.annotationUI(answerFontSize, language: learningLanguageName(model.selection.language)) }

    private var key: String {
        guard let translation else { return "conversation" }
        return "translation-\(translation.keyword)\n\(translation.prompt)"
    }
    private var translation: ReviewTranslation? {
        guard let index, let items = model.snapshot?.translations, items.indices.contains(index) else { return nil }
        return items[index]
    }
    private var conversation: ReviewConversation? { index == nil ? model.snapshot?.conversation : nil }
    private var status: ReviewStatus { translation?.status ?? conversation?.status ?? .idle }
    private var savedSubmission: String? { model.pendingAnswer(index: index) ?? translation?.submission ?? conversation?.submission }
    private var evaluating: Bool { model.pendingAnswer(index: index) != nil || status == .pending }
    private var feedback: ReviewFeedback? { translation?.feedback ?? conversation?.feedback }
    private var locked: Bool { index == nil && model.snapshot?.conversationUnlocked != true }
    private var limit: Int { index == nil ? 1200 : 500 }
    private var draft: Binding<String> {
        Binding(get: { model.drafts[key] ?? savedSubmission ?? "" }, set: { model.drafts[key] = $0 })
    }
    private var canSubmit: Bool {
        let text = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.snapshot?.exists == true && sync?.online != false && !locked && !model.submitting && !model.awaitingConfirmation && status != .pending && !text.isEmpty && text.utf16.count <= limit
    }
    /// The instruction after a translation prompt, with the keyword set in the learning language.
    /// One catalog sentence, split at the keyword, so each language can place it.
    static func keywordInstruction(_ keyword: String, language: String, rewrite: Bool = false) -> [AnnotationTrailingRun] {
        let marker = "\u{FFFC}"
        let parts = (rewrite ? String(localized: "（使用 \(marker) 改写）") : String(localized: "（使用 \(marker) 翻译）"))
            .components(separatedBy: marker)
        guard parts.count == 2 else {
            return [AnnotationTrailingRun(text: keyword, language: language)]
        }
        return [
            AnnotationTrailingRun(text: parts[0], language: "Chinese", secondary: true),
            AnnotationTrailingRun(text: keyword, language: language),
            AnnotationTrailingRun(text: parts[1], language: "Chinese", secondary: true),
        ]
    }

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    task
                    if hasResponses {
                        Rectangle().fill(ReviewStyle.segment).frame(height: 1).padding(.vertical, 20)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 24) {
                        if locked {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("完成 60% 翻译即可与小黑猫谈心！", systemImage: "lock")
                                Text("完成翻译 \(model.snapshot?.completedTranslations ?? 0)/\(model.snapshot?.translations?.count ?? 0)")
                                    .foregroundStyle(.secondary)
                            }.interfaceFont(.callout).padding(20)
                                .frame(maxWidth: .infinity, alignment: .leading).background(LeximoryPalette.cover, in: .rect(cornerRadius: 20))
                        }
                        if let submission = savedSubmission {
                            section(String(localized: "你的回答"), busy: evaluating ? String(localized: "正在检查") : nil) {
                                ReviewAnnotatedAnswer(content: submission, feedback: evaluating ? nil : feedback, language: learningLanguage)
                                if !evaluating, status == .complete, let feedback, feedback.badPairs.isEmpty {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Image(systemName: "checkmark.seal")
                                        if let rationale = feedback.rationale, !rationale.isEmpty {
                                            Text(rationale).interfaceFont(.subheadline)
                                        }
                                    }.foregroundStyle(ReviewStyle.success).padding(.top, 4)
                                }
                                if status == .failed {
                                    Text("点评暂时无法完成，请重新提交。")
                                        .interfaceFont(.subheadline).foregroundStyle(.secondary)
                                }
                            }.transition(.opacity.combined(with: .offset(y: 8)))
                        }
                        if let reply = conversation?.reply, status == .complete {
                            section(String(localized: "小黑猫的回应")) {
                                AnnotationMarkdownText(content: reply, size: ReviewStyle.answerSize, language: learningLanguage)
                            }
                        }
                        if let translation, status == .complete {
                            section(translation.isRewrite ? String(localized: "参考改写") : String(localized: "参考译文")) {
                                AnnotationMarkdownText(content: translation.answer, size: ReviewStyle.answerSize, language: learningLanguage)
                            }.accessibilityIdentifier("review-reference-answer")
                        }
                        if let error = model.error { Text(error).interfaceFont(.subheadline).foregroundStyle(.secondary) }
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }.frame(height: min(contentHeight, max(90, availableHeight - (showsComposer ? composerHeight + 12 : 0))))
                .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
                .background(LeximoryPalette.shell, in: .rect(cornerRadius: 32))
                .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(ReviewStyle.segment, lineWidth: 1) }
                .accessibilityIdentifier("review-translation-tray")
            Spacer(minLength: 0)
            if showsComposer {
                composer.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }.frame(maxWidth: 640).frame(maxWidth: .infinity).tint(.primary)
            .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.9), value: savedSubmission != nil)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: status)
    }

    private var learningLanguage: String { learningLanguageName(model.selection.language) }
    private func promptLanguage(_ prompt: String) -> String {
        if prompt.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) { return "Japanese" }
        return prompt.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } ? "Chinese" : "English"
    }
    private var showsComposer: Bool { savedSubmission == nil || status == .failed }
    private var hasResponses: Bool {
        locked || savedSubmission != nil || model.error != nil
            || (status == .complete && (translation != nil || conversation?.reply != nil))
    }

    /// The exercise: its title, then what to translate or write about, with the word to use.
    private var task: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(index == nil ? String(localized: "每日练笔") : translation?.isRewrite == true ? String(localized: "改写练习") : String(localized: "翻译练习")).displayFont(.headline)
            } icon: {
                Image(systemName: index == nil ? "square.and.pencil" : "character.bubble")
                    .font(.body.weight(.regular)).accessibilityHidden(true)
            }.labelStyle(ReviewHeadingLabelStyle()).foregroundStyle(ReviewStyle.word)
                .accessibilityAddTraits(.isHeader)
            if let translation {
                // The word to use follows the sentence; only the instruction around it recedes.
                // The sentence is in the reader's explanation language: Chinese or Japanese, else English.
                AnnotationMarkdownText(content: translation.prompt, size: ReviewStyle.promptSize,
                                       language: translation.isRewrite ? learningLanguage : promptLanguage(translation.prompt),
                                       trailing: Self.keywordInstruction(translation.keyword, language: learningLanguage, rewrite: translation.isRewrite))
            } else {
                AnnotationMarkdownText(content: conversation?.prompt ?? "", size: ReviewStyle.promptSize, language: learningLanguage)
                if let keywords = conversation?.keywords, !keywords.isEmpty {
                    Text("不妨试试选用 \(keywords.prefix(6).joined(separator: " / "))")
                        .interfaceFont(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, busy: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                LeximorySectionHeader(title)
                Spacer(minLength: 8)
                if let busy {
                    ProgressView().controlSize(.mini)
                    Text(busy).interfaceFont(.footnote).foregroundStyle(.secondary)
                }
            }
            content()
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ReviewComposerInput(text: draft, focused: $focused, font: answerFont,
                placeholder: index == nil ? String(localized: "写给小黑猫的话……") : translation?.isRewrite == true ? String(localized: "改写这句话……") : model.selection.language == "zh" ? String(localized: "译成文言文……") : String(localized: "你的翻译"),
                minHeight: ReviewStyle.composerButton,
                // A translation is a sentence, so return sends it; a letter keeps its paragraphs.
                maxLines: index == nil ? 8 : 5, returnSubmits: index != nil,
                enabled: sync?.online != false && !locked && !model.submitting && !model.awaitingConfirmation && status != .pending,
                accessibilityLabel: index == nil ? String(localized: "写给小黑猫的话") : translation?.isRewrite == true ? String(localized: "你的改写") : String(localized: "你的翻译"), submit: submit)
            Button(action: submit) {
                Group {
                    if model.submitting || model.awaitingConfirmation { ProgressView().tint(LeximoryPalette.paper) }
                    else { Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold)) }
                }.frame(width: ReviewStyle.composerButton, height: ReviewStyle.composerButton)
            }.buttonStyle(.leximoryProminentCircle).disabled(!canSubmit).accessibilityLabel("提交")
        }
            // A floating glass field over the lawn, distinct from the opaque paper card that holds the task.
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6).frame(maxWidth: 640)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-composer")
    }
    private func submit() {
        guard canSubmit else { return }
        focused = false
        let text = draft.wrappedValue
        Task { await model.submit(index: index, text: text) }
    }
}

/// The exercise symbol sits on the title's first line, centred on its ink.
private struct ReviewHeadingLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { configuration.icon; configuration.title }
    }
}

/// A field that rests at the send button's height and grows line by line as the answer wraps,
/// then scrolls once it reaches `maxLines`.
private struct ReviewComposerInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    let font: UIFont
    let placeholder: String
    let minHeight: CGFloat
    let maxLines: Int
    let returnSubmits: Bool
    let enabled: Bool
    let accessibilityLabel: String
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> FocusView {
        let view = FocusView()
        view.tintColor = .systemBlue
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainer.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }
    func updateUIView(_ view: FocusView, context: Context) {
        context.coordinator.input = self
        context.coordinator.updating = true
        defer { context.coordinator.updating = false }
        // UIKit owns live edits, selection and IME composition until focus leaves.
        if !view.isFirstResponder, view.text != text { view.text = text }
        view.wantsFocus = focused
        if view.font != font { view.font = font; view.placeholder.font = font }
        view.textColor = .label
        view.placeholder.text = placeholder
        view.accessibilityLabel = accessibilityLabel
        view.placeholder.isHidden = !view.text.isEmpty
        view.minHeight = minHeight
        view.returnKeyType = returnSubmits ? .send : .default
        view.enablesReturnKeyAutomatically = returnSubmits
        if view.isEditable != enabled { view.isEditable = enabled }
        if focused, !view.isFirstResponder, view.window != nil { view.becomeFirstResponder() }
        else if !focused, view.isFirstResponder { view.resignFirstResponder() }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: FocusView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: view.fittingHeight(width: width, maxLines: maxLines))
    }
    static func dismantleUIView(_ view: FocusView, coordinator: Coordinator) {
        view.delegate = nil
        view.resignFirstResponder()
    }
    final class FocusView: UITextView {
        var wantsFocus = false
        var minHeight: CGFloat = 40
        let placeholder = UILabel()
        override init(frame: CGRect, textContainer: NSTextContainer?) {
            super.init(frame: frame, textContainer: textContainer)
            placeholder.textColor = .secondaryLabel
            placeholder.numberOfLines = 0
            placeholder.isAccessibilityElement = false
            addSubview(placeholder)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, wantsFocus, isEditable, !isFirstResponder { becomeFirstResponder() }
        }
        /// One line sits centred in `minHeight`; further lines add their own height up to `maxLines`.
        func fittingHeight(width: CGFloat, maxLines: Int) -> CGFloat {
            let line = (font ?? .preferredFont(forTextStyle: .body)).lineHeight
            let inset = max(4, ((minHeight - line) / 2).rounded(.down))
            if textContainerInset.top != inset {
                textContainerInset = UIEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
            }
            let available = CGSize(width: width, height: .greatestFiniteMagnitude)
            let content = text.isEmpty ? placeholder.sizeThatFits(available).height + inset * 2 : super.sizeThatFits(available).height
            let limit = line * CGFloat(maxLines) + inset * 2
            let scrolls = content > limit + 0.5
            if isScrollEnabled != scrolls {
                isScrollEnabled = scrolls
                if scrolls { DispatchQueue.main.async { [weak self] in self?.scrollToCaret() } }
            }
            return max(minHeight, min(content, limit)).rounded(.up)
        }
        func scrollToCaret() {
            guard isScrollEnabled, let end = selectedTextRange?.end else { return }
            scrollRectToVisible(caretRect(for: end).insetBy(dx: 0, dy: -textContainerInset.bottom), animated: false)
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            let width = bounds.width - textContainerInset.left - textContainerInset.right
            let size = placeholder.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            placeholder.frame = CGRect(x: textContainerInset.left, y: textContainerInset.top, width: width, height: size.height)
        }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var input: ReviewComposerInput
        var updating = false
        init(_ input: ReviewComposerInput) { self.input = input }
        func textViewDidChange(_ view: UITextView) {
            (view as? FocusView)?.placeholder.isHidden = !view.text.isEmpty
            if !updating { input.text = view.text }
            (view as? FocusView)?.scrollToCaret()
        }
        func textViewDidBeginEditing(_ view: UITextView) { if !updating && !input.focused { input.focused = true } }
        func textViewDidEndEditing(_ view: UITextView) { if !updating && input.focused { input.focused = false } }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if input.returnSubmits, text == "\n", view.markedTextRange == nil { input.submit(); return false }
            return true
        }
    }
}
