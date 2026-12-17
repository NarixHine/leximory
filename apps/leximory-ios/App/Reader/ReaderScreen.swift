import SwiftUI
import LeximoryCore

private struct ReaderLoadRequest: Equatable {
    let textID: TextID
    let active: Bool
    let online: Bool
    let attempt: Int
}

private enum DocumentState {
    case loading
    case loaded(OpenArticle)
    case failed(String)

    var article: OpenArticle? {
        if case .loaded(let article) = self { return article }
        return nil
    }
}

private struct OpenArticle: Equatable {
    let document: ReadingDocument
    let header: FixtureArticle
    let annotationProgress: String?

    init(document: ReadingDocument, header: FixtureArticle, annotationProgress: String? = nil) {
        self.document = document
        self.header = header
        self.annotationProgress = annotationProgress
    }

    var awaitsAnnotations: Bool { ["annotating", "saving"].contains(annotationProgress ?? "") }
}

struct DefinitionPresentation: Identifiable {
    let requestID: UUID
    let source: DefinitionSource
    let definition: Definition?
    let sourceTitle: String?
    init(source: DefinitionSource, definition: Definition?, sourceTitle: String? = nil, requestID: UUID = UUID()) {
        self.source = source; self.definition = definition; self.requestID = requestID
        let title = sourceTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceTitle = title?.isEmpty == false ? title : nil
    }
    var id: String { source.id }
    var isDynamic: Bool { definition == nil }
}

struct ReaderScreen: View {
    let article: FixtureArticle
    let playback: PlaybackController
    var language = "English"
    var client: MobileClient? = nil
    var loadDocument: (@Sendable (TextID) async throws -> ReadingDocument)? = nil
    @Environment(\.nativeSync) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.browserWorkspace) private var workspace
    @Environment(\.browserChromeHeight) private var browserChromeHeight
    @Environment(\.browserResourceActive) private var resourceActive
    @State private var state: DocumentState = .loading
    @State private var definition: DefinitionPresentation?
    @State private var titlePastViewport = false
    @State private var playbackHeight: CGFloat = 76
    @State private var audio = ArticleAudioModel()
    @State private var loadAttempt = 0
    private var online: Bool { sync?.online != false }
    private var workspaceDocument: RemoteDocument? { workspace?.documents[article.id.rawValue] }
    private var currentArticle: FixtureArticle { state.article?.header ?? article }
    private var jumpToEnd: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--reader-end")
        #else
        false
        #endif
    }

    var body: some View {
        let audioRequest = audio.request
        ZStack {
            switch state {
            case .loading: ReadingLoadingIndicator(String(localized: "正在打开文章"))
            case .failed(let message):
                LeximoryLoadFailureView(title: String(localized: "暂时无法打开文章"), message: message,
                    retry: .init(title: String(localized: "重试"), systemImage: "arrow.clockwise", identifier: "reader-load-retry") { loadAttempt += 1 })
            case .loaded(let snapshot):
                ReadingTextView(document: snapshot.document, article: snapshot.header,
                    language: language, textID: article.id, jumpToEnd: jumpToEnd,
                    bottomObstruction: browserChromeHeight + (playback.textID == article.id ? playbackHeight + 24 : 0), localStore: client?.localStore, client: client, sync: sync, readOnly: !online, resourceActive: resourceActive, lookupOpen: definition != nil,
                    articleAudio: ArticleAudioButton(textID: article.id, title: currentArticle.title, online: online, model: audio, playback: playback),
                    onTitleVisibilityChange: { titlePastViewport = !$0 }, onDefine: { selection, embedded, _ in
                        definition = DefinitionPresentation(source: .article(selection), definition: embedded, sourceTitle: article.title)
                    })
                .background(LeximoryPalette.paper)
                .ignoresSafeArea(.container, edges: [.top, .bottom])

            }
        }
        .background(LeximoryPalette.paper.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            ZStack {
                if playback.textID == article.id {
                    PlaybackBar(playback: playback)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { playbackHeight = $0 }
                        .padding(.horizontal, LeximoryLayout.pageInset).padding(.bottom, 12 + browserChromeHeight)
                        .transition(reduceMotion ? .opacity : .offset(y: 8).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .timingCurve(0.25, 1, 0.5, 1, duration: 0.24), value: playback.textID == article.id)
        }
        .overlay(alignment: .top) {
            if let item = definition, item.isDynamic {
                DefinitionTopTray(item: item, client: client, language: language) { definition = nil }
                    .id(item.id)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar(workspace == nil ? .visible : .hidden, for: .navigationBar)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(currentArticle.title).displayFont(.title3, language: language)
                    .lineLimit(1).truncationMode(.tail).foregroundStyle(LeximoryPalette.ink)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .glassEffect(.regular, in: Capsule())
                    .opacity(titlePastViewport ? 1 : 0)
                    .offset(y: reduceMotion || titlePastViewport ? 0 : 5)
                    .animation(reduceMotion ? nil : .timingCurve(0.25, 1, 0.5, 1,
                        duration: titlePastViewport ? 0.24 : 0.18), value: titlePastViewport)
                    .allowsHitTesting(false)
                    .accessibilityHidden(!titlePastViewport)
                    .accessibilityIdentifier("reader-scrolled-title")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let client {
                    Menu("阅读选项", systemImage: "ellipsis") {
                        Link(destination: client.webURL.appending(path: "read/\(article.id.rawValue)")) {
                            Label("在网页版打开", systemImage: "safari")
                        }
                    }
                }
            }
        }
        .onChange(of: workspaceDocument, initial: true) { _, details in
            #if DEBUG
            if Self.forcesLoadFailure { return }
            #endif
            if let details { apply(details) }
        }
        .task(id: ReaderLoadRequest(textID: article.id, active: resourceActive, online: online, attempt: loadAttempt)) {
            guard resourceActive else { return }
            await load()
        }
        .task(id: audioRequest?.id) {
            if let audioRequest, let client, !Task.isCancelled { await generateAudio(audioRequest, client: client) }
        }
        .onChange(of: resourceActive) { _, active in
            if !active { definition = nil }
        }
    }

    #if DEBUG
    private static var forcesLoadFailure: Bool { ProcessInfo.processInfo.arguments.contains("--resource-load-failure-fixture") }
    #endif

    private func apply(_ details: RemoteDocument) {
        guard let document = details.document else { return }
        let previous = state.article
        let next = OpenArticle(document: document, header: details.text.preview, annotationProgress: details.annotationProgress)
        let annotationRefresh = previous?.awaitsAnnotations == true ||
            (next.annotationProgress == "completed" && previous?.annotationProgress != "completed")
        audio.update(document: document, audioID: details.fullArticleAudioId,
                     canGenerate: client != nil && details.library.owned && !details.library.shadow,
                     awaitsAnnotations: next.awaitsAnnotations, annotationRefresh: annotationRefresh)
        if previous != next { state = .loaded(next) }
    }

    private func generateAudio(_ request: ArticleAudioModel.Request, client: MobileClient) async {
        let textID = article.id
        do {
            let (id, recordedDocument) = try await recording(for: request, textID: textID, client: client)
            try Task.checkCancellation()
            if let workspace {
                guard let latest = workspace.documents[textID.rawValue]?.document,
                      latest.hasSameArticleText(as: recordedDocument) ||
                      (request.awaitsAnnotations && latest.revision == request.document.revision) else {
                    audio.finish(request, with: .failure(SelectionError.staleRevision))
                    return
                }
            }
            guard audio.finish(request, with: .success(id)) else { return }
            workspace?.recordArticleAudio(textID: textID.rawValue, original: recordedDocument, audioID: id)
            if workspace == nil || workspace?.current.textID == textID.rawValue {
                let title = workspace?.documents[textID.rawValue]?.text.title ?? currentArticle.title
                playback.play(textID: textID, audioID: id, title: title)
            }
        } catch {
            if !Task.isCancelled { audio.finish(request, with: .failure(error)) }
        }
    }

    private func recording(for request: ArticleAudioModel.Request, textID: TextID, client: MobileClient) async throws -> (String, ReadingDocument) {
        let document = request.document
        do {
            let id = try await client.generateArticleAudio(textID: textID.rawValue, revision: document.revision)
            return (id, document)
        } catch let error where (MobileClient.cause(of: error) as? MobileFailure)?.error.code == "stale_revision" {
            try Task.checkCancellation()
            let latest = try await client.documentDetails(textID: textID.rawValue)
            try Task.checkCancellation()
            // A stale revision is rejected before the server generates audio.
            guard let current = latest.document, latest.library.owned, !latest.library.shadow,
                  current.hasSameArticleText(as: document) ||
                  (request.awaitsAnnotations && ["saving", "completed"].contains(latest.annotationProgress ?? "")) else { throw error }
            if let id = latest.fullArticleAudioId { return (id, current) }
            let id = try await client.generateArticleAudio(textID: textID.rawValue, revision: current.revision)
            return (id, current)
        }
    }

    private func load() async {
        #if DEBUG
        if Self.forcesLoadFailure { state = .failed(String(localized: "请检查网络后重试。")); return }
        #endif
        if workspace == nil, let cached = await client?.cachedDocument(textID: article.id.rawValue), !Task.isCancelled {
            apply(cached)
        }
        guard !Task.isCancelled else { return }
        if !online {
            if workspaceDocument?.document != nil { return }
            if case .loaded = state { return }
            state = .failed(String(localized: "请连接网络后重试。"))
            return
        }
        do {
            if let workspace, client != nil {
                try await workspace.refreshArticle(article.id.rawValue)
            } else if let client {
                for _ in 0..<90 {
                    let details = try await client.documentDetails(textID: article.id.rawValue)
                    try Task.checkCancellation()
                    guard details.document != nil else { throw URLError(.cannotParseResponse) }
                    apply(details)
                    guard ["annotating", "saving"].contains(details.annotationProgress ?? "") else { return }
                    try await Task.sleep(for: .seconds(2))
                }
            } else if workspaceDocument == nil {
                let document = try await loadDocument?(article.id) ?? article.document()
                try Task.checkCancellation()
                state = .loaded(OpenArticle(document: document, header: article))
            }
        } catch {
            guard !Task.isCancelled else { return }
            if MobileClient.isAccessFailure(error) {
                if playback.textID == article.id { playback.stop() }
                audio.update(document: nil, audioID: nil, canGenerate: false)
                state = .failed(String(localized: "暂时无法访问这篇文章。"))
                return
            }
            if workspaceDocument?.document != nil { return }
            if case .loaded = state { return }
            state = .failed(String(localized: "请检查网络后重试。"))
        }
    }
}

struct DictionaryLink: View {
    let url: URL
    var closeAnnotation: (() -> Void)? = nil
    @Environment(\.browserWorkspace) private var workspace

    var body: some View {
        Link(destination: url) {
            Image(systemName: "arrow.up.right.square").font(.system(size: 20))
                .frame(width: 44, height: 44).foregroundStyle(LeximoryPalette.muted)
        }
        .accessibilityLabel("在词典中查看")
        .environment(\.openURL, OpenURLAction { destination in
            guard let workspace else { return .systemAction }
            closeAnnotation?()
            workspace.openURL(destination)
            return .handled
        })
    }
}

struct DefinitionView: View {
    let item: DefinitionPresentation
    let client: MobileClient?
    private let initialLanguage: String
    private var language: String {
        if let guest, let selection = try? item.source.guestSelection(title: item.sourceTitle, language: initialLanguage) {
            return learningLanguageName(guest.language(for: selection))
        }
        return model.browserTarget?.displayLanguage ?? initialLanguage
    }
    let isPopover: Bool
    let topTrayHeight: CGFloat?
    let closeTray: (() -> Void)?
    let trayDragging: Bool
    let onScrollPermission: ((Bool) -> Void)?
    let allowsFeedback: Bool
    /// The tray has begun closing. Its lookup stops now rather than after the exit animation.
    let dismissing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var contentHeight: CGFloat = 64
    @State private var bottomSafeArea: CGFloat = 0
    @State private var lookupAttempt = 0
    @State private var editing = false
    @State private var saveAcknowledged = false
    @State private var savePulse = 0
    @State private var streamFeedback = DefinitionStreamFeedback()
    @State private var streamImpact: UIImpactFeedbackGenerator?
    @State private var model: DefinitionModel
    @Environment(\.nativeSync) private var sync
    @Environment(\.guestSession) private var guest
    @Environment(\.accountSession) private var account
    @Environment(\.browserWorkspace) private var workspace
    @AppStorage("guest.contextual-ai-consent.v1") private var guestAIConsent = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var bodyBaseSize: CGFloat {
        if topTrayHeight != nil { return sizeClass == .regular ? 17 : 16 }
        return sizeClass == .regular ? 18 : 17
    }
    init(item: DefinitionPresentation, client: MobileClient?, language: String, isPopover: Bool, topTrayHeight: CGFloat? = nil, closeTray: (() -> Void)? = nil, trayDragging: Bool = false, onScrollPermission: ((Bool) -> Void)? = nil, allowsFeedback: Bool = true, dismissing: Bool = false) {
        self.item = item; self.client = client; self.initialLanguage = language; self.isPopover = isPopover
        self.topTrayHeight = topTrayHeight; self.closeTray = closeTray
        self.trayDragging = trayDragging; self.onScrollPermission = onScrollPermission
        self.allowsFeedback = allowsFeedback
        self.dismissing = dismissing
        _model = State(initialValue: DefinitionModel(embedded: item.definition))
    }
    private var lemma: String {
        if let definition = model.visibleDefinition, !definition.lemma.isEmpty { return definition.lemma }
        return item.definition?.lemma ?? item.source.text
    }
    private var waiting: Bool {
        model.isGenerating && model.visibleDefinition == nil && (client != nil || guest != nil) && !requiresGuestConsent
    }
    private var requiresGuestConsent: Bool { guest != nil && item.isDynamic && !guestAIConsent }
    private var feedbackAllowed: Bool { AnnotationFeedback.supported && allowsFeedback && scenePhase == .active }
    private var streamedCharacterCount: Int {
        guard let definition = model.visibleDefinition else { return 0 }
        return definition.definition.count + (definition.etymology?.count ?? 0) + (definition.cognates?.count ?? 0)
    }
    private var trayHeight: CGFloat? {
        guard let available = topTrayHeight else { return nil }
        return min(max(64, contentHeight), max(64, available * 0.78))
    }
    private var definitionContents: some View {
        VStack(alignment: .leading, spacing: item.isDynamic ? 12 : 16) {
            if editing, let client, let editor = model.editor {
                VocabularyEditor(model: editor, language: language, failure: model.saveError, submit: {
                    model.submitEdit(client: client)
                    editing = false
                }, cancel: { editing = false })
            } else {
                if !waiting {
                    HStack(alignment: .center, spacing: 10) {
                        AnnotationHeadword(text: lemma, language: language, lineLimit: item.isDynamic ? 3 : nil)
                        Spacer(minLength: 0)
                        if model.isGenerating, client != nil, !requiresGuestConsent {
                            ProgressView().controlSize(.mini).tint(.secondary)
                                .accessibilityLabel("正在生成释义")
                                .accessibilityIdentifier("definition-generating")
                        }
                    }
                }
                if let definition = model.visibleDefinition {
                    section(String(localized: "释义"), content: definition.definition)
                    if let etymology = definition.etymology, !etymology.isEmpty { section(String(localized: "语源"), content: etymology) }
                    if let cognates = definition.cognates, !cognates.isEmpty { section(String(localized: "同源词"), content: cognates) }
                }
                if item.isDynamic { elaborationSection }
                switch model.state {
                case .ready:
                    definitionActions
                    saveFailure
                case .generating:
                    if requiresGuestConsent {
                        Text("免费体验 20 次猫忆查。允许将所选词句交由第三方 AI 生成释义吗？")
                            .interfaceFont(.subheadline).foregroundStyle(.secondary)
                        Button("允许并查词") { guestAIConsent = true }
                            .interfaceFont(.body).buttonStyle(.leximoryProminentText)
                    } else if waiting {
                        LeximoryLoadingLabel(title: String(localized: "正在理解语境"), tint: LeximoryPalette.muted, typography: .inline)
                            .frame(maxWidth: .infinity, minHeight: topTrayHeight != nil ? 32 : 24)
                    } else if client == nil && guest == nil { Text("示例模式暂不支持生成语境释义。").foregroundStyle(LeximoryPalette.muted) }
                case .failed(let message, _):
                    if model.quotaExhausted, let guest {
                        Text("免费体验的 \(guest.allowance?.limit ?? 20) 次猫忆查已用完。")
                            .interfaceFont(.subheadline).foregroundStyle(.secondary)
                        Button("登录后继续查词") { account?.entry = AccountEntryContext(purpose: .service) }
                    } else if model.quotaExhausted {
                        AllowanceExhaustedNotice(kind: .definitions, role: .subheadline) { lookupAttempt += 1 }
                    } else {
                        Text(message).foregroundStyle(LeximoryPalette.muted)
                        if client != nil || guest != nil { Button("重试", systemImage: "arrow.clockwise") { lookupAttempt += 1 } }
                    }
                }
            }
        }.padding(item.isDynamic ? 20 : 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if abs(height - contentHeight) > 1 { contentHeight = height }
            }
            .frame(maxWidth: .infinity, alignment: .top)
    }
    private var trayContent: some View {
        Group {
            if isPopover {
                AnnotationPopoverContent(content: definitionContents)
            } else {
                trayLayout
            }
        }
        .accessibilityIdentifier("definition-tray")
        .accessibilityAction(.escape) { if let closeTray { closeTray() } else { dismiss() } }
    }
    private var trayLayout: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let safeAreaBottom = geometry.safeAreaInsets.bottom
                ScrollView {
                    definitionContents
                }
                .scrollDisabled(trayDragging)
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.visibleRect.maxY >= geometry.contentSize.height - 1
                } action: { _, atBottom in onScrollPermission?(atBottom) }
                .scrollDismissesKeyboard(.interactively)
                .ignoresSafeArea(.container, edges: isPopover || topTrayHeight != nil ? [] : .bottom)
                .onGeometryChange(for: CGFloat.self) { _ in safeAreaBottom } action: { if !editing { bottomSafeArea = $0 } }
            }
            .frame(height: topTrayHeight != nil ? trayHeight : nil)
            .clipped()
        }
        .animation(reduceMotion || model.isGenerating || model.elaboration.isStreaming ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.24), value: trayHeight)
        // A height detent adds the bottom safe area; our content already includes its edge inset.
        .presentationDetents([.height(max(160, min(contentHeight, 560) - bottomSafeArea)), .large])
    }
    private var feedbackContent: some View {
        trayContent
            .onChange(of: streamedCharacterCount) { _, count in
                updateStreamFeedback(characterCount: count)
            }
            .sensoryFeedback(.success, trigger: model.saveState) { old, new in
                shouldPlaySaveFeedback(from: old, to: new)
            }
            .onChange(of: model.saveState) { old, new in
                if old == .saving, new == .saved, !reduceMotion { savePulse += 1 }
            }
            .onChange(of: model.isReady) { _, ready in
                announceDefinition(ready: ready)
            }
    }
    var body: some View {
        feedbackContent
            .task(id: model.saveState) { await acknowledgeSave() }
            .task(id: lookupTaskID) { await loadDefinition() }
            // Closing the tray abandons an unfinished lookup, so the AI call is aborted at once.
            .onChange(of: dismissing) { _, closing in if closing { dismissDefinition() } }
            .onDisappear(perform: dismissDefinition)
    }
    private var lookupTaskID: String {
        "\(item.id):\(lookupAttempt):\(guest == nil || guestAIConsent)"
    }
    private func shouldPlaySaveFeedback(from old: DefinitionModel.SaveState, to new: DefinitionModel.SaveState) -> Bool {
        old == .saving && new == .saved && feedbackAllowed
    }
    private func announceDefinition(ready: Bool) {
        guard ready, allowsFeedback, scenePhase == .active, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: String(localized: "释义已显示"))
    }
    private func loadDefinition() async {
        if sync?.online == false, item.definition == nil { model.offline() }
        else if let guest {
            guard !requiresGuestConsent else { return }
            model.startGeneration { () async throws -> (events: AsyncThrowingStream<DefinitionEvent, Error>, target: BrowserTarget?) in
                let selection = try item.source.guestSelection(title: item.sourceTitle, language: language)
                let events = try await guest.lookup(selection)
                return (events: events, target: nil)
            }
        }
        else if let client { model.startGeneration(client: client, source: item.source) }
    }
    private func dismissDefinition() {
        streamImpact = nil
        model.dismiss()
    }
    private func updateStreamFeedback(characterCount: Int) {
        let previousPulse = streamFeedback.pulse
        streamFeedback.update(characterCount: characterCount, enabled: model.isGenerating && feedbackAllowed)
        guard streamFeedback.pulse != previousPulse else { return }
        let impact = streamImpact ?? UIImpactFeedbackGenerator(style: .soft)
        streamImpact = impact
        impact.impactOccurred(intensity: 0.5)
        impact.prepare()
    }
    private func acknowledgeSave() async {
        saveAcknowledged = false
        guard case .saved = model.saveState else { return }
        if allowsFeedback, scenePhase == .active, UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: String(localized: "词汇已收藏"))
        }
        do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
        withAnimation(actionMotion) { saveAcknowledged = true }
    }
    private var definitionActions: some View {
        HStack(spacing: 16) {
            if let guest {
                Button {
                    guard let definition = model.visibleDefinition,
                          let selection = try? item.source.guestSelection(title: item.sourceTitle, language: language) else { return }
                    account?.entry = AccountEntryContext(purpose: .words,
                        word: AccountWordContext(definition: definition, original: selection.quote, quote: selection.excerpt,
                            title: selection.title, language: guest.language(for: selection)))
                } label: {
                    Image(systemName: "book.closed").font(.system(size: 20)).frame(width: 48, height: 48)
                }.buttonStyle(.leximoryProminentCircle)
                    .accessibilityLabel("收藏词汇").disabled(!model.isReady)
            } else if let client {
                Button {
                    if case .idle = model.saveState {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { model.requestSave(client: client, source: item.source) }
                    }
                    else if case .saved = model.saveState, saveAcknowledged { withAnimation(actionMotion) { editing = true } }
                } label: {
                    ZStack {
                        if model.saveState == .queued || model.saveState == .saving {
                            ProgressView().tint(LeximoryPalette.paper).transition(primarySymbolTransition)
                        } else {
                            // One symbol view: the save check and the edit pencil swap with the native replace effect.
                            Image(systemName: saveSymbol).font(.system(size: 20))
                                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp))
                                .transition(primarySymbolTransition)
                        }
                    }.frame(width: 24, height: 24).frame(width: 48, height: 48)
                }.buttonStyle(.leximoryProminentCircle).accessibilityLabel(saveLabel)
                    .disabled(saveUnavailable)
                    .animation(model.saveState == .saving ? nil : actionMotion, value: model.saveState)
                    .animation(actionMotion, value: saveAcknowledged)
                    // The completed save swells and settles like a pressed glass button, in step with the success haptic.
                    .keyframeAnimator(initialValue: 1.0, trigger: savePulse) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        SpringKeyframe(1.16, duration: 0.14, spring: .snappy(duration: 0.14))
                        SpringKeyframe(1.0, duration: 0.46, spring: .bouncy(duration: 0.46, extraBounce: 0.12))
                    }

            }
            if item.isDynamic {
                Button {
                    if let client { model.elaborate(client: client, source: item.source) }
                    else { account?.entry = AccountEntryContext(purpose: .service) }
                } label: {
                    Image(systemName: "questionmark.circle.dashed")
                        .font(.system(size: 22)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).foregroundStyle(LeximoryPalette.ink)
                .accessibilityLabel("进一步了解")
                .accessibilityHint("了解更多，消耗一次语境查词额度")
                .accessibilityIdentifier("definition-elaborate")
                .disabled(!model.isReady || model.elaboration.isStreaming || elaborationComplete || sync?.online == false
                    || (client != nil && model.completionID == nil) || (client == nil && guest == nil))
            }
        }
    }
    private var elaborationComplete: Bool {
        if case .ready = model.elaboration { true } else { false }
    }
    @ViewBuilder private var elaborationSection: some View {
        if case .idle = model.elaboration {} else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("参考").interfaceFont(size: 14, relativeTo: .subheadline).foregroundStyle(.secondary)
                    if model.elaboration.isStreaming {
                        ProgressView().controlSize(.mini).tint(.secondary)
                            .accessibilityLabel("正在补充说明")
                    }
                }
                if !model.elaboration.text.isEmpty {
                    AnnotationMarkdownText(content: model.elaboration.text, size: bodyBaseSize, language: language, blockFormatting: true)
                        .foregroundStyle(LeximoryPalette.ink)
                }
                if case .failed(let message, _) = model.elaboration {
                    if model.elaborationQuotaExhausted, let guest {
                        Text("免费体验的 \(guest.allowance?.limit ?? 20) 次猫忆查已用完。").interfaceFont(.footnote).foregroundStyle(.secondary)
                        Button("登录后继续查词") { account?.entry = AccountEntryContext(purpose: .service) }
                            .interfaceFont(size: 14, relativeTo: .subheadline)
                    } else if model.elaborationQuotaExhausted {
                        AllowanceExhaustedNotice(kind: .definitions) {
                            if let client { model.elaborate(client: client, source: item.source) }
                        }
                    } else {
                        Text(message).interfaceFont(.footnote).foregroundStyle(.secondary)
                        Button("重试", systemImage: "arrow.clockwise") {
                            if let client { model.elaborate(client: client, source: item.source) }
                        }.interfaceFont(size: 14, relativeTo: .subheadline).disabled(sync?.online == false)
                    }
                }
            }
            .padding(.top, 4)
            .accessibilityIdentifier("definition-elaboration")
        }
    }
    private var actionMotion: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }
    @ViewBuilder private var saveFailure: some View {
        if let error = model.saveError ?? model.editor?.error {
            Text(error).interfaceFont(.footnote).foregroundStyle(LeximoryPalette.muted)
        }
    }
    private var primarySymbolTransition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }
    private var saveSymbol: String {
        switch model.saveState {
        case .idle: "book.closed"
        case .queued, .saving: "book.closed"
        case .saved: saveAcknowledged ? "pencil" : "checkmark"
        }
    }
    private var saveLabel: String {
        switch model.saveState {
        case .idle: String(localized: "收藏词汇")
        case .queued, .saving: String(localized: "正在收藏")
        case .saved: saveAcknowledged ? String(localized: "编辑词汇") : String(localized: "已收藏")
        }
    }
    /// Only states the user cannot act on dim the button. In-flight and just-saved taps are ignored
    /// by the action instead, so the spinner and the save check keep full contrast.
    private var saveUnavailable: Bool {
        if sync?.online == false { return true }
        switch model.saveState {
        case .idle: return !model.isReady && !model.isGenerating
        case .queued, .saving, .saved: return false
        }
    }
    private func section(_ title: String, content: String) -> some View {
        AnnotationDefinitionSection(title: title, content: content, size: bodyBaseSize, language: language)
    }
}

struct AnnotationHeadword: View {
    let text: String
    let language: String
    var lineLimit: Int? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Text(text)
            .font(LeximoryTypography.annotation(sizeClass == .regular ? 22 : 20, language: language, bold: true))
            .foregroundStyle(LeximoryPalette.ink).textSelection(.enabled).tint(.blue)
            .lineLimit(lineLimit)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("definition-headword")
    }
}

struct AnnotationDefinitionSection: View {
    let title: String
    let content: String
    let size: CGFloat
    let language: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).interfaceFont(size: 14, relativeTo: .subheadline).foregroundStyle(.secondary)
            AnnotationMarkdownText(content: content, size: size, language: language)
                .foregroundStyle(LeximoryPalette.ink)
        }
    }
}

struct AnnotationPopoverContent<Content: View>: View {
    let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
        }
        .frame(idealWidth: 400, maxWidth: 400, alignment: .topLeading)
    }
}

private struct DefinitionGlassSurface: ViewModifier {
    var enabled = true
    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content
                .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        } else { content }
    }
}

/// The card moves independently of the reading document; its children own its height.
struct DefinitionTopTray: View {
    let item: DefinitionPresentation
    let client: MobileClient?
    let language: String
    let close: () -> Void
    @State private var presented = false
    @State private var extent: CGFloat = 100
    @State private var dismissal: Task<Void, Never>?
    @State private var entrance: Task<Void, Never>?
    @State private var laidOut = false
    @State private var displacement: CGFloat = 0
    @State private var dragging = false
    @State private var atScrollBottom = true
    @GestureState private var startedAtScrollBottom: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var settling: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .timingCurve(0.32, 0.72, 0, 1, duration: 0.5)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { dismissTray() }
                    .accessibilityHidden(true)
                DefinitionView(item: item, client: client, language: language, isPopover: false,
                               topTrayHeight: geometry.size.height, closeTray: dismissTray,
                               trayDragging: dragging, onScrollPermission: { atScrollBottom = $0 },
                               allowsFeedback: presented && dismissal == nil && !dragging,
                               dismissing: dismissal != nil)
                    .frame(width: min(LeximoryLayout.annotationMeasure, geometry.size.width - 24))
                    .modifier(DefinitionGlassSurface())
                    .shadow(color: .black.opacity(0.14), radius: 20, y: 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        extent = height
                        guard !laidOut else { return }
                        laidOut = true
                        entrance = Task { @MainActor in
                            // Commit the measured offscreen frame before animating into view.
                            try? await Task.sleep(for: .milliseconds(32))
                            guard !Task.isCancelled else { return }
                            presented = true
                        }
                    }
                    .offset(y: presented ? displacement : -extent - geometry.safeAreaInsets.top)
                    .opacity(reduceMotion && !presented ? 0 : 1)
                    .animation(settling, value: presented)
                    .simultaneousGesture(moveGesture)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .coordinateSpace(name: "annotation-tray")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("definition-top-tray")
        .onDisappear { entrance?.cancel(); dismissal?.cancel() }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("annotation-tray"))
            .updating($startedAtScrollBottom) { _, atBottom, _ in
                // Reaching the bottom mid-swipe must not turn a scroll into dismissal.
                if atBottom == nil { atBottom = atScrollBottom }
            }
            .onChanged { value in
                let distance = value.translation.height
                guard dismissal == nil,
                      dragging || ((startedAtScrollBottom ?? atScrollBottom) && distance < 0 && abs(distance) > abs(value.translation.width)) else { return }
                dragging = true
                // Follow upward movement one-to-one; use Vaul's damping beyond the resting edge.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    displacement = distance < 0 ? distance : max(0, 8 * (log1p(distance) - 2))
                }
            }
            .onEnded { value in
                guard dragging else { return }
                dragging = false
                if -value.translation.height > extent * 0.25 || value.velocity.height < -400 {
                    dismissTray()
                } else {
                    withAnimation(settling) { displacement = 0 }
                }
            }
    }

    private func dismissTray() {
        guard dismissal == nil else { return }
        entrance?.cancel()
        presented = false
        dismissal = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 500))
            guard !Task.isCancelled else { return }
            close()
        }
    }
}
