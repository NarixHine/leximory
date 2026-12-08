import SwiftUI
import LeximoryCore

struct ReviewExerciseView: View {
    @Bindable var model: ReviewModel
    let index: Int?
    let availableHeight: CGFloat
    @State private var contentHeight: CGFloat = 160
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focused = false
    @FocusState private var writingFocused: Bool
    @Environment(\.nativeSync) private var sync
    @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 50
    @ScaledMetric(relativeTo: .body) private var translationFontSize: CGFloat = ReviewStyle.answerSize
    private var translationFont: UIFont { LeximoryTypography.annotationUI(translationFontSize, language: learningLanguageName(model.selection.language)) }
    private var inputHeight: CGFloat { index == nil ? editorHeight : max(60, max(editorHeight, translationFont.lineHeight * 2 + 16)) }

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
                            section("你的回答", busy: evaluating ? "正在点评" : nil) {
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
                            section("小黑猫的回应") {
                                AnnotationMarkdownText(content: reply, size: ReviewStyle.answerSize, language: learningLanguage)
                            }
                        }
                        if let translation, status == .complete {
                            section("参考译文") {
                                AnnotationMarkdownText(content: translation.answer, size: ReviewStyle.answerSize, language: learningLanguage)
                            }.accessibilityIdentifier("review-reference-answer")
                        }
                        if let error = model.error { Text(error).interfaceFont(.subheadline).foregroundStyle(.secondary) }
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }.frame(height: min(contentHeight, max(90, availableHeight - (savedSubmission == nil || status == .failed ? inputHeight + 48 : 0))))
                .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
                .background(LeximoryPalette.shell, in: .rect(cornerRadius: 32))
                .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(ReviewStyle.segment, lineWidth: 1) }
                .accessibilityIdentifier("review-translation-tray")
            Spacer(minLength: 0)
            if savedSubmission == nil || status == .failed {
                composer.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }.frame(maxWidth: 640).frame(maxWidth: .infinity).tint(.primary)
            .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.9), value: savedSubmission != nil)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: status)
    }

    private var learningLanguage: String { learningLanguageName(model.selection.language) }
    private var hasResponses: Bool {
        locked || savedSubmission != nil || model.error != nil
            || (status == .complete && (translation != nil || conversation?.reply != nil))
    }

    /// The exercise: its title, then what to translate or write about, with the word to use.
    private var task: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(index == nil ? "每日练笔" : "翻译练习").displayFont(.headline)
            } icon: {
                Image(systemName: index == nil ? "square.and.pencil" : "character.bubble")
                    .font(.body.weight(.regular)).accessibilityHidden(true)
            }.labelStyle(ReviewHeadingLabelStyle()).foregroundStyle(ReviewStyle.word)
                .accessibilityAddTraits(.isHeader)
            if let translation {
                AnnotationMarkdownText(content: translation.prompt, size: ReviewStyle.promptSize, language: "Chinese")
                // The word to use, drawn like the lawn pill that opened this exercise.
                Text(translation.keyword)
                    .font(LeximoryTypography.annotation(15, language: learningLanguage)).foregroundStyle(ReviewStyle.word)
                    .padding(.horizontal, 12).padding(.vertical, 3)
                    .overlay { Capsule().strokeBorder(ReviewStyle.segment, lineWidth: 1) }
                    .accessibilityLabel("要用到的词：\(translation.keyword)")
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
            ZStack(alignment: .topLeading) {
                if draft.wrappedValue.isEmpty {
                    Text(index == nil ? "写给小黑猫的话……" : model.selection.language == "zh" ? "译成文言文……" : "Your translation here ...")
                        .font(LeximoryTypography.annotation(ReviewStyle.answerSize, language: learningLanguage)).foregroundStyle(LeximoryPalette.secondaryLabel)
                        .padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false)
                }
                if index != nil {
                    ReviewTranslationInput(text: draft, focused: $focused, font: translationFont,
                        enabled: sync?.online != false && !model.submitting && !model.awaitingConfirmation && status != .pending, submit: submit)
                        .frame(height: inputHeight)
                } else {
                    TextEditor(text: draft).tint(.blue).font(LeximoryTypography.annotation(ReviewStyle.answerSize, language: learningLanguage)).frame(height: inputHeight)
                        .scrollContentBackground(.hidden).focused($writingFocused)
                        .disabled(sync?.online == false || locked || model.submitting || model.awaitingConfirmation || status == .pending)
                        .accessibilityLabel("写给小黑猫的话")
                }
            }
            Button(action: submit) {
                Group {
                    if model.submitting || model.awaitingConfirmation { ProgressView().tint(LeximoryPalette.paper) }
                    else { Image(systemName: "arrow.up").font(.system(size: 16)) }
                }.foregroundStyle(LeximoryPalette.paper).frame(width: 32, height: 32)
                    .background(ReviewStyle.word, in: .circle).frame(width: 44, height: 44)
            }.buttonStyle(.plain).disabled(!canSubmit).opacity(canSubmit ? 1 : 0.4).accessibilityLabel("提交")
        }.padding(12).frame(maxWidth: 640)
            .background(ReviewStyle.composer, in: .rect(cornerRadius: 32))
            .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(ReviewStyle.segment, lineWidth: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-composer")
    }
    private func submit() {
        guard canSubmit else { return }
        focused = false
        writingFocused = false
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

private struct ReviewTranslationInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    let font: UIFont
    let enabled: Bool
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> FocusView {
        let view = FocusView()
        view.tintColor = .systemBlue
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.returnKeyType = .send
        view.enablesReturnKeyAutomatically = true
        view.accessibilityLabel = "你的翻译"
        return view
    }
    func updateUIView(_ view: FocusView, context: Context) {
        context.coordinator.input = self
        context.coordinator.updating = true
        defer { context.coordinator.updating = false }
        // UIKit owns live edits, selection and IME composition until focus leaves.
        if !view.isFirstResponder, view.text != text { view.text = text }
        view.wantsFocus = focused
        if view.font != font { view.font = font }
        view.textColor = .label
        if view.isEditable != enabled { view.isEditable = enabled }
        if focused, !view.isFirstResponder, view.window != nil { view.becomeFirstResponder() }
        else if !focused, view.isFirstResponder { view.resignFirstResponder() }
    }
    static func dismantleUIView(_ view: FocusView, coordinator: Coordinator) {
        view.delegate = nil
        view.resignFirstResponder()
    }
    final class FocusView: UITextView {
        var wantsFocus = false
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, wantsFocus, isEditable, !isFirstResponder { becomeFirstResponder() }
        }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var input: ReviewTranslationInput
        var updating = false
        init(_ input: ReviewTranslationInput) { self.input = input }
        func textViewDidChange(_ view: UITextView) { if !updating { input.text = view.text } }
        func textViewDidBeginEditing(_ view: UITextView) { if !updating && !input.focused { input.focused = true } }
        func textViewDidEndEditing(_ view: UITextView) { if !updating && input.focused { input.focused = false } }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n", view.markedTextRange == nil { input.submit(); return false }
            return true
        }
    }
}
