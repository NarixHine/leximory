import SwiftUI
import LeximoryCore

struct CorpusWordTray: View {
    @Environment(\.nativeSync) private var sync
    @State private var editor: VocabularyEditModel
    private let initialWord: SavedWord
    private var word: SavedWord { editor.word ?? initialWord }
    let library: FixtureLibrary
    let client: MobileClient
    let isPopover: Bool
    let updated: (SavedWord) -> Void
    let deleted: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var verifiedWord: SavedWord?
    @State private var confirmingDelete = false
    @State private var deleting = false
    @State private var deletionError: String?
    @State private var editing = false
    @State private var sheetHeight: CGFloat = 320
    @State private var bottomInset: CGFloat = 0
    init(word: SavedWord, library: FixtureLibrary, client: MobileClient, isPopover: Bool, deleted: ((String) -> Void)? = nil, updated: @escaping (SavedWord) -> Void) {
        initialWord = word
        _editor = State(initialValue: VocabularyEditModel(word: word))
        self.library = library; self.client = client; self.isPopover = isPopover; self.updated = updated; self.deleted = deleted
    }
    private var contents: some View {
        VStack(alignment: .leading, spacing: 16) {
            if editing {
                VocabularyEditor(model: editor, language: library.language, submit: {
                    editor.submit(persist: { try await client.editWord(id: word.id, fields: $0) },
                        reload: { try await client.savedWord(id: word.id) }, changed: { _ in if let word = editor.word { updated(word) } })
                    editing = false
                }, cancel: { editing = false })
            } else {
                AnnotationHeadword(text: word.fields.lemma, language: library.language)
                section("释义", word.fields.definition)
                if let content = word.fields.etymology, !content.isEmpty { section("语源", content) }
                if let content = word.fields.cognates, !content.isEmpty { section("同源词", content) }
                actions
                if let error = editor.error {
                    Text(error).interfaceFont(13).foregroundStyle(LeximoryPalette.muted)
                }
                if let deletionError { Text(deletionError).interfaceFont(13).foregroundStyle(.secondary) }
            }
        }
        .foregroundStyle(LeximoryPalette.ink)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack(spacing: 16) {
            if library.owned && (verifiedWord?.protected ?? word.protected) != true {
                Button { editing = true } label: {
                    Image(systemName: "pencil").font(.system(size: 20)).frame(width: 48, height: 48)
                }
                .buttonStyle(DefinitionPrimaryButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("编辑词汇")
                .disabled(sync?.online == false || deleting)
                if deleted != nil {
                    Button("删除词汇", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                        .disabled(sync?.online == false || deleting || editor.saving)
                        .accessibilityIdentifier("review-delete-word")
                }
            }
            if let dictionaryURL {
                DictionaryLink(url: dictionaryURL, client: client) { dismiss() }
            }
        }
    }

    var body: some View {
        Group {
            if isPopover {
                AnnotationPopoverContent(content: contents)
                    .presentationSizing(.fitted)
            } else {
                GeometryReader { geometry in
                    ScrollView {
                        contents
                            .frame(maxWidth: 580)
                            .frame(maxWidth: .infinity)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("vocabulary-editor-scroll")
                    .ignoresSafeArea(.container, edges: .bottom)
                    .onAppear { bottomInset = geometry.safeAreaInsets.bottom }
                }
                .background(LeximoryPalette.shell)
                .presentationDetents([.height(max(1, min(sheetHeight, 720) - bottomInset)), .large])
                .presentationDragIndicator(.visible)
            }
        }
            .accessibilityIdentifier("definition-tray")
            .accessibilityAction(.escape) { if !deleting { dismiss() } }
            .interactiveDismissDisabled(deleting)
            .task(id: initialWord.id) {
                // Timeline rows do not carry welcome-word protection. Fetch it before enabling removal.
                verifiedWord = try? await MutationRetry.run { try await client.savedWord(id: initialWord.id) }
            }
            .confirmationDialog("删除词汇？", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    guard !deleting, !editor.saving else { return }
                    let target = verifiedWord ?? word
                    deleting = true; deletionError = nil
                    Task {
                        defer { deleting = false }
                        do {
                            try await client.removeWord(target)
                            SavedWordsWidgetSync.schedule(client: client)
                            deleted?(target.id); dismiss()
                        }
                        catch { deletionError = "删除未能完成，请重试。" }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: { Text("删除后无法恢复。") }
    }
    private var dictionaryURL: URL? {
        let base: String?
        switch library.language {
        case "English": base = "https://www.etymonline.com/word/"
        case "Chinese": base = "https://www.zdic.net/hans/"
        case "French": base = "https://www.cnrtl.fr/definition/"
        case "Japanese": base = "https://jisho.org/search/"
        default: base = nil
        }
        return base.flatMap { URL(string: $0)?.appending(path: word.fields.lemma) }
    }
    private func section(_ label: String, _ content: String) -> some View {
        AnnotationDefinitionSection(title: label, content: content, size: isPopover ? 18 : 17, language: library.language)
    }
}
