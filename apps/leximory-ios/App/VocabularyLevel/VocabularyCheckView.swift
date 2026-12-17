import SwiftUI
import LeximoryCore

/// The vocabulary check, in three scenes on the same lawn: what to expect, one word at a time, and
/// the level it found with a paragraph that shows roughly what will be annotated. Every answer is kept, so
/// closing the sheet midway loses nothing.
struct VocabularyCheckView: View {
    let model: VocabularyLevelModel
    let bank: VocabularyBank.Language
    /// The language the meaning options are written in.
    private let glossLanguage: String
    @State private var check: VocabularyCheck
    @State private var stage: Stage = .intro
    /// The meaning option just chosen, shown against the right one before moving on.
    @State private var chosen: Int?
    @State private var answered = 0
    @State private var revealed = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Stage { case intro, asking, result }

    init(model: VocabularyLevelModel, bank: VocabularyBank.Language, check: VocabularyCheck) {
        self.model = model
        let explanation = ReaderLocale.glossLanguage
        self.bank = bank.explained(in: explanation)
        glossLanguage = bank.words.first?.glosses?[explanation] == nil ? "zh-Hans" : explanation
        _check = State(initialValue: check)
    }

    private var language: String { check.language }
    private var languageName: String { LearningLanguageLabels.chineseName(for: language) }
    private var resuming: Bool { !check.responses.isEmpty }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        VocabularyLawn(progress: stage == .intro ? 0 : check.progress(in: bank))
                            .frame(maxWidth: min(300, geometry.size.width * 0.7))
                            .padding(.top, 8)
                        Group {
                            switch stage {
                            case .intro: intro
                            case .asking: asking
                            case .result: result
                            }
                        }
                        .frame(maxWidth: 480, maxHeight: .infinity)
                        .padding(.horizontal, LeximoryLayout.pageInset)
                    }
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(stage == .asking ? "\(languageName)词汇量" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if stage == .asking, check.canStopEarly(in: bank) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("先到这里") { finish(stoppingEarly: true) }
                            .accessibilityHint("用已经回答的词估算")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetCloseButton { dismiss() }.accessibilityIdentifier("vocabulary-check-close")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: answered)
        .sensoryFeedback(.success, trigger: revealed)
        .interactiveDismissDisabled(stage == .asking)
        .leximorySheetStyle()
    }

    // MARK: Intro

    private var intro: some View {
        VStack(spacing: 0) {
            Text(resuming ? String(localized: "接着测\(languageName)词汇量") : String(localized: "测一测你的\(languageName)词汇量"))
                .displayFont(.title2)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 20)
            Text("知道语汇的意思选「认识」，不确定就选「不认识」，有时会抽查词义。中间会混入几个编造的词噢！")
                .interfaceFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Spacer(minLength: 32)
            Text(resuming ? String(localized: "已答 \(check.realAnswers) 个词，恢复上次进度") : String(localized: "大约两分钟，进度自动保存"))
                .interfaceFont(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 12)
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { stage = .asking }
            } label: {
                Text(resuming ? String(localized: "继续") : String(localized: "开始"))
                    .interfaceFont(.body, semibold: true)
                    .frame(maxWidth: .infinity, minHeight: 26)
            }
            .buttonStyle(.leximoryProminentText)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("vocabulary-check-start")
            .padding(.bottom, 24)
        }
    }

    // MARK: Asking

    @ViewBuilder private var asking: some View {
        if let prompt = check.prompt(in: bank) {
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                switch prompt {
                case .word(let word):
                    headword(word)
                    caption(check.progress(in: bank) >= 0.5 && check.progress(in: bank) < 0.65 ? String(localized: "已经过半") : String(localized: "认识这个词吗？"))
                    Spacer(minLength: 40)
                    wordAnswers
                case .meaning(let word, let options, let answer):
                    headword(word)
                    caption(String(localized: "它的意思是"))
                    Spacer(minLength: 32)
                    meaningAnswers(options, answer: answer)
                }
            }
            .id(check.responses.count * 2 + (check.awaitingMeaning ? 1 : 0))
            .transition(.opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.16)))
        }
    }

    private func headword(_ word: String) -> some View {
        var text = AttributedString(word)
        text.languageIdentifier = language
        return Text(text)
            .font(LeximoryTypography.annotation(36, language: learningLanguageName(language)))
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("vocabulary-check-word")
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .interfaceFont(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.top, 12)
    }

    private var wordAnswers: some View {
        HStack(spacing: 12) {
            Button { answer(false) } label: {
                Text("不认识").interfaceFont(.body).frame(maxWidth: .infinity, minHeight: 52).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .foregroundStyle(.primary)
            .keyboardShortcut(.leftArrow, modifiers: [])
            .accessibilityIdentifier("vocabulary-check-unknown")
            Button { answer(true) } label: {
                Text("认识").interfaceFont(.body, semibold: true).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.leximoryProminent)
            .keyboardShortcut(.rightArrow, modifiers: [])
            .accessibilityIdentifier("vocabulary-check-known")
        }
        .padding(.bottom, 24)
    }

    private func meaningAnswers(_ options: [String], answer: Int) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button { choose(index, answer: answer) } label: {
                    HStack(spacing: 8) {
                        Text(option)
                            .font(LeximoryTypography.annotation(17, language: ["ja": "Japanese", "en": "English"][glossLanguage] ?? "Chinese"))
                            .typesettingLanguage(Locale.Language(identifier: glossLanguage))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if chosen != nil, index == answer {
                            Image(systemName: "checkmark").foregroundStyle(LeximoryPalette.sage)
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(optionFill(index, answer: answer), in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .foregroundStyle(Color(uiColor: LeximoryPalette.readingInkUI))
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
                .accessibilityValue(chosen == nil ? "" : index == answer ? String(localized: "正确答案") : index == chosen ? String(localized: "你的选择") : "")
            }
            Button("不确定") { unsure() }
                .interfaceFont(.body)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .accessibilityIdentifier("vocabulary-check-unsure")
        }
        .allowsHitTesting(chosen == nil)
        .padding(.bottom, 16)
    }

    private func optionFill(_ index: Int, answer: Int) -> Color {
        guard let chosen else { return .clear }
        if index == answer { return Color(uiColor: LeximoryPalette.evaluationPraiseUI) }
        if index == chosen { return Color(uiColor: LeximoryPalette.evaluationCorrectionUI) }
        return .clear
    }

    // MARK: Result

    @ViewBuilder private var result: some View {
        if let level = model.level(language) {
            VStack(spacing: 0) {
                Text("你的\(languageName)词汇量约在")
                    .interfaceFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 12)
                Text(bank.displayLabel(for: level.threshold))
                    .displayFont(.hero)
                    .foregroundStyle(.primary)
                    .padding(.top, 2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("vocabulary-check-level")
                VStack(alignment: .leading, spacing: 16) {
                    VocabularySample(language: language, fragments: bank.sample, threshold: Double(bank.level(for: level.threshold).center))
                    Text("此后预注解会参考本次测试水平，可以通过拖动滑块进一步调整。")
                        .interfaceFont(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VocabularyLevelSlider(bank: bank, level: bank.levelIndex(for: level.threshold)) { model.setLevel(language, to: $0) }
                }
                .padding(20)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
                .padding(.top, 28)
                Spacer(minLength: 32)
                Button { dismiss() } label: {
                    Text("完成").interfaceFont(.body, semibold: true).frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.leximoryProminentText)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("vocabulary-check-done")
                .padding(.bottom, 24)
            }
            .transition(.opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.3)))
        }
    }

    // MARK: Answers

    private func answer(_ known: Bool) {
        check.answer(known, in: bank)
        answered += 1
        advance()
    }

    private func choose(_ index: Int, answer: Int) {
        guard chosen == nil else { return }
        chosen = index
        answered += 1
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 500 : 700))
            check.answerMeaning(correct: index == answer)
            chosen = nil
            advance()
        }
    }

    private func unsure() {
        guard chosen == nil else { return }
        check.answerMeaning(correct: nil)
        answered += 1
        advance()
    }

    private func advance() {
        if check.prompt(in: bank) == nil { finish(stoppingEarly: false) } else { model.keepDraft(check) }
    }

    private func finish(stoppingEarly: Bool) {
        if stoppingEarly { check.stopEarly(in: bank) }
        guard model.finish(check) != nil else { return }
        revealed += 1
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { stage = .result }
    }
}

/// One stop per level, lowest at the left. The thumb sits at the reader's level, and moving it
/// chooses another.
struct VocabularyLevelSlider: View {
    let bank: VocabularyBank.Language
    let level: Int
    let change: (Int) -> Void

    var body: some View {
        Slider(value: Binding(get: { Double(level) }, set: { change(Int($0.rounded())) }),
               in: 0...Double(bank.levels.count - 1), step: 1) {
            Text("词汇量")
        } minimumValueLabel: {
            Text(bank.levels.first.map { VocabularyBank.Language.displayLabel($0.label) } ?? "").interfaceFont(.footnote).foregroundStyle(.secondary)
        } maximumValueLabel: {
            Text(bank.levels.last.map { VocabularyBank.Language.displayLabel($0.label) } ?? "").interfaceFont(.footnote).foregroundStyle(.secondary)
        }
        .tint(LeximoryPalette.sage)
        .sensoryFeedback(.selection, trigger: level)
        .accessibilityValue(VocabularyBank.Language.displayLabel(bank.levels[level].label))
        .accessibilityIdentifier("vocabulary-level-slider")
    }
}
