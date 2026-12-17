import SwiftUI
import LeximoryCore

/// 注解词汇难度, a page of 设定: one group per language with a paragraph showing roughly what
/// pre-annotation marks at the reader's level, the level itself, fine-tuning once measured, and the check.
struct VocabularyLevelPage: View {
    @State private var model: VocabularyLevelModel
    @Environment(\.scenePhase) private var scenePhase

    init(account: AccountSettingsModel) {
        _model = State(initialValue: VocabularyLevelModel(account: account))
    }

    var body: some View {
        Form {
            Section { introduction }
            if let bank = VocabularyLevelModel.bank {
                ForEach(VocabularyBank.languageCodes, id: \.self) { code in
                    if let language = bank.languages[code] { section(code, language) }
                }
            }
        }
        .listSectionSpacing(.compact)
        .contentMargins(.top, 8, for: .scrollContent)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await model.load() } } }
        .sheet(item: $model.session, onDismiss: { Task { await model.load() } }) { session in
            if let language = VocabularyLevelModel.bank?.languages[session.language] {
                VocabularyCheckView(model: model, bank: language, check: session.check)
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsIcon("gauge.with.dots.needle.33percent", color: .teal, size: 52)
            VStack(alignment: .leading, spacing: 6) {
                Text("注解词汇难度")
                    .displayFont(.title2)
                    .accessibilityAddTraits(.isHeader)
                Text("Leximory 预注解文章、网页和电子书时，会参考你的词汇量和目标词汇难度选择性注释词汇。例文画线部分是会为你注解的大致词汇水平。")
                    .interfaceFont(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    private func section(_ code: String, _ language: VocabularyBank.Language) -> some View {
        let level = model.level(code)
        // Underline against the level's centre, as the prompt describes the level rather than the score.
        let shown = language.level(for: level?.threshold ?? Double(language.prior))
        return Section {
            VocabularySample(language: code, fragments: language.sample, threshold: Double(shown.center))
                .padding(.vertical, 6)
            LabeledContent("词汇量") {
                Text(level.map { language.displayLabel(for: $0.threshold) } ?? String(localized: "未测试"))
            }
            .accessibilityIdentifier("vocabulary-level-\(code)")
            if let level {
                VocabularyLevelSlider(bank: language, level: language.levelIndex(for: level.threshold)) { model.setLevel(code, to: $0) }
            }
            Button {
                model.begin(code)
            } label: {
                Text(model.hasDraft(code) ? String(localized: "继续测试") : level == nil ? String(localized: "测试词汇量") : String(localized: "重新测试"))
                    .foregroundStyle(Color.blue)
            }
            .accessibilityIdentifier("vocabulary-check-\(code)")
        } header: {
            LeximorySectionHeader(LearningLanguageLabels.chineseName(for: code))
        }
    }
}
