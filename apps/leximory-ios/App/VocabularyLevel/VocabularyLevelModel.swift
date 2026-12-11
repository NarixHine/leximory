import Foundation
import LeximoryCore

/// 注解词汇难度: the reader's measured level per language, the check in progress, and the changes on
/// their way to the server. A result shows at once; sending it and retrying is the outbox's job.
@MainActor @Observable final class VocabularyLevelModel {
    static let bank: VocabularyBank? = Bundle.main.url(forResource: "vocabulary-bank", withExtension: "json")
        .flatMap { try? VocabularyBank(data: Data(contentsOf: $0)) }

    /// A check to present: its language and the draft it resumes, if any.
    struct Session: Identifiable {
        let language: String
        let check: VocabularyCheck
        var id: String { language }
    }

    let account: AccountSettingsModel
    var session: Session?
    /// Levels chosen on this device, shown until the account reloads with them.
    private var local: [String: VocabularyLevel] = [:]
    private var drafts: [String: VocabularyCheck] = [:]
    @ObservationIgnored private var levelSave: Task<Void, Never>?

    init(account: AccountSettingsModel) { self.account = account }

    private var client: MobileClient { account.session.client }
    private static func draftKey(_ language: String) -> String { "vocabulary-check-draft/\(language)" }

    func level(_ language: String) -> VocabularyLevel? {
        local[language] ?? account.details?.vocabularyLevels?.first { $0.language == language }
    }

    /// A draft from an older word bank cannot resume, since its words may be gone.
    private func draft(_ language: String) -> VocabularyCheck? {
        drafts[language].flatMap { $0.version == Self.bank?.version && !$0.responses.isEmpty ? $0 : nil }
    }

    func hasDraft(_ language: String) -> Bool { draft(language) != nil }

    func load() async {
        for (language, change) in await client.pendingVocabularyLevels() where local[language] == nil {
            local[language] = change.level
        }
        for language in VocabularyBank.languageCodes {
            drafts[language] = await client.localStore?.value(VocabularyCheck.self, for: Self.draftKey(language))
        }
        if await client.flushVocabularyLevels() { await account.load() }
    }

    func begin(_ language: String) {
        guard let bank = Self.bank else { return }
        session = Session(language: language, check: draft(language) ?? VocabularyCheck(language: language, version: bank.version))
    }

    func keepDraft(_ check: VocabularyCheck) {
        drafts[check.language] = check
        Task { await client.localStore?.save(check, for: Self.draftKey(check.language)) }
    }

    /// Records a finished check. It replaces any level set on the slider: a retest measures afresh.
    @discardableResult func finish(_ check: VocabularyCheck) -> VocabularyLevel? {
        guard let bank = Self.bank, let language = bank.languages[check.language] else { return nil }
        let result = VocabularyLevel(language: check.language, vocabularySize: check.vocabularySize(in: language),
                                     adjustment: 0,
                                     testedAt: ISO8601DateFormatter().string(from: Date()))
        local[check.language] = result
        drafts[check.language] = nil
        let change = PendingVocabularyLevel(level: result, testVersion: check.version, responses: check.responses)
        Task {
            await client.localStore?.remove(Self.draftKey(check.language))
            await client.queueVocabularyLevel(change)
        }
        return result
    }

    /// Moves the reader to another level at once and sends it once the slider settles. The saved
    /// vocabulary becomes that level's centre; the check's answers stay with the row.
    func setLevel(_ language: String, to index: Int) {
        guard var changed = level(language), let levels = Self.bank?.languages[language]?.levels, levels.indices.contains(index),
              Self.bank?.languages[language]?.levelIndex(for: changed.threshold) != index else { return }
        changed.vocabularySize = levels[index].center
        changed.adjustment = 0
        local[language] = changed
        levelSave?.cancel()
        levelSave = Task { [client] in
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            await client.queueVocabularyLevel(PendingVocabularyLevel(level: changed, testVersion: Self.bank?.version ?? 1, responses: nil))
        }
    }
}
