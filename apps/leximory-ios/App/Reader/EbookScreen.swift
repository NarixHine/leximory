import SwiftUI
import WebKit
import PDFKit
import LeximoryCore

struct EbookChapter: Identifiable {
    let title: String
    let location: String
    var depth = 0
    let id = UUID()
}

struct EbookBookmarkColorRequest: Equatable {
    let bookmarkID: Int
    let color: EbookHighlightColor
}

@MainActor @Observable final class EbookReaderState {
    var chapters: [EbookChapter] = []
    var book: LocalEbook?
    func export(title: String) -> EbookExport? {
        guard let type = EbookExport.Format(rawValue: format),
              let bytes = type == .pdf ? (pdfOutline?.savedData ?? book?.data) : book?.data else { return nil }
        return EbookExport(data: bytes, format: type, title: title)
    }
    var pdfOutline: PDFOutlineModel?
    var pdfTextRepair: PDFTextRepairModel?
    var preannotations: EbookPreannotationModel?
    var annotationSelection: EbookAnnotationSelection?
    func toggleAnnotation(_ prepared: PreparedEbookAnnotation, rect: CGRect) {
        if annotationSelection?.prepared.id == prepared.id { annotationSelection = nil }
        else { annotationSelection = EbookAnnotationSelection(prepared: prepared, rect: rect) }
    }
    @ObservationIgnored weak var annotationView: UIView?
    @ObservationIgnored var requestPreannotations: (() -> Void)?
    /// Releases the words a Pencil trace marked once their lookup closes.
    @ObservationIgnored var endLookup: (() -> Void)?
    private var annotationUnits: [EbookAnnotationUnit] = []
    private var annotationOrigin: String?
    func receiveAnnotationUnits(_ units: [EbookAnnotationUnit], origin: String?, neighbor: Bool = false) {
        guard origin == location else { return }
        if !neighbor || annotationOrigin != origin { annotationUnits = []; annotationOrigin = origin }
        let existing = Set(annotationUnits.map(\.id))
        annotationUnits.append(contentsOf: units.filter { !existing.contains($0.id) })
        preannotations?.setWindow(annotationUnits, origin: origin)
    }
    var positionSaver: EbookPositionSaver?
    var resumeLocation: String?
    /// Where on the opening page a PDF opens, when this device remembers it.
    var pdfOpeningSpot: PDFReadingSpot?
    /// Where on the page the PDF last came to rest.
    var pdfReadingSpot: PDFReadingSpot?
    var bookmarks: [EbookBookmark] = []
    /// Reported by the renderer for the highlight overview.
    var highlightOrder: [EbookHighlightOrderEntry] = []
    var location: String?
    var chapter: String?
    var chapterPage = 1
    var chapterPages = 0
    var selection: EbookSelection?
    var menuSelection: EbookSelection?
    var selectionAction: EbookSelectionAction?
    var chromeVisible = false
    var format = "epub"
    var trayRequest: String?
    var backRequest: UUID?
    var canBookmark = false
    var offline = false
    var canEditHighlights: Bool { canBookmark && (!readOnly || offline) }
    var canFind = false
    @ObservationIgnored var search: ((String) -> Void)?
    @ObservationIgnored weak var findInteraction: UIFindInteraction?
    @ObservationIgnored var dismissSelection: (() -> Void)?
    @ObservationIgnored var prepareForFind: (() async -> Void)?
    var bookmarkNotice: UUID?
    private(set) var bookmarkConfirmation: UUID?
    var bookmarkErrorMessage = String(localized: "标记未能保存，请重试。")
    var bookmarkColorRequest: EbookBookmarkColorRequest?
    var lastHighlightColor: EbookHighlightColor {
        get { EbookHighlightColor(rawValue: UserDefaults.standard.string(forKey: "pdfHighlightColor") ?? "") ?? .sage }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "pdfHighlightColor") }
    }
    func beginBookmarkColorChange(_ request: EbookBookmarkColorRequest) -> EbookBookmark? {
        guard canEditHighlights, request.bookmarkID != 0,
              let index = bookmarks.firstIndex(where: { $0.id == request.bookmarkID }) else { return nil }
        lastHighlightColor = request.color
        let previous = bookmarks[index]
        guard previous.color != request.color else { return nil }
        bookmarks[index] = EbookBookmark(id: previous.id, quote: previous.quote, chapter: previous.chapter,
                                        location: previous.location, createdAt: previous.createdAt, color: request.color)
        return previous
    }
    var bookmarkRemovalRequest: Int?
    func beginBookmarkRemoval(_ id: Int) -> EbookBookmark? {
        guard let index = bookmarks.firstIndex(where: { $0.id == id }) else { return nil }
        return bookmarks.remove(at: index)
    }
    var pageBounds: CGRect?
    var readOnly = false
    var drawingEnabled = false
    var rightToLeft = false
    var command: (id: UUID, action: String, value: String?)?
    var loadFailure: String?
    var ready = false
    var totalPages = 0
    var atStart = true
    var atEnd = false
    func beginBookmark(_ selection: EbookSelection, color: EbookHighlightColor = .sage) -> EbookBookmark {
        let location = selection.location ?? location
        // A footnote reference the selection reached is not part of the excerpt.
        let bookmark = EbookBookmark(id: -Int.random(in: 1...Int.max), quote: HighlightFootnotes.trimmingTrailingMarker(selection.quote),
                                     chapter: format == "pdf" ? pdfSection(forPage: location) ?? chapter : chapter,
                                     location: location, color: color)
        bookmarks.append(bookmark)
        bookmarkConfirmation = UUID()
        self.selection = nil; menuSelection = nil
        return bookmark
    }
    /// The outline section a PDF page falls in: the last entry starting on or before it.
    /// A PDF without an outline lists its pages as chapters, so it has no sections.
    func pdfSection(forPage location: String?) -> String? {
        guard format == "pdf", let page = location.flatMap({ Int($0) }),
              chapters.contains(where: { $0.title != $0.location }) else { return nil }
        return chapters.enumerated()
            .compactMap { index, chapter -> (start: Int, index: Int, title: String)? in
                let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let start = Int(chapter.location), start <= page, !title.isEmpty else { return nil }
                return (start, index, title)
            }
            .max { ($0.start, $0.index) < ($1.start, $1.index) }?.title
    }
    /// The heading shown beside a highlight. A PDF highlight's section comes from the
    /// outline when there is one. Highlights saved before sections were recorded carry a
    /// page label instead, which the page marker already shows, so it is left out.
    func highlightHeading(_ bookmark: EbookBookmark) -> String? {
        guard format == "pdf" else { return bookmark.chapter }
        if let section = pdfSection(forPage: bookmark.location) { return section }
        guard let saved = bookmark.chapter?.trimmingCharacters(in: .whitespacesAndNewlines), saved != bookmark.location,
              saved.wholeMatch(of: #/\d+|[ivxlcdm]+/#.ignoresCase()) == nil else { return nil }
        return saved
    }
    func gutterSide(at point: CGPoint) -> Bool? {
        guard let pageBounds, point.y >= pageBounds.minY, point.y <= pageBounds.maxY else { return nil }
        if point.x < pageBounds.minX { return false }
        if point.x > pageBounds.maxX { return true }
        return nil
    }
    /// Counts page turns the reader asked for, so surrounding chrome can step aside while reading.
    var pageTurns = 0
    func navigate(_ action: String, value: String? = nil) {
        selection = nil
        menuSelection = nil
        if action == "next" || action == "previous" { pageTurns += 1 }
        command = (UUID(), action, value)
    }
}

private enum EbookTray: String, Identifiable {
    case contents, bookmarks, settings
    var id: String { rawValue }
}

struct EbookScreen: View {
    let article: FixtureArticle
    let client: MobileClient?
    var language = "English"
    var localInput: LocalEbookInput? = nil
    @State private var reader = EbookReaderState()
    @State private var data: Data?
    @State private var contentID = UUID()
    @State private var bookRequest = UUID()
    @State private var notes: PDFNotesModel?
    private var format: String { reader.format }
    @State private var loading = true
    @State private var refreshingContent = false
    @State private var loadError: String?
    @State private var tray: EbookTray?
    @State private var definition: DefinitionPresentation?
    @State private var annotationRect = CGRect.zero
    private var positionSaver: EbookPositionSaver? { reader.positionSaver }
    @State private var scrubPosition: Double?
    @Namespace private var readerTools
    @Environment(\.accountSession) private var accountSession
    /// Said once per open book when preannotation stops for the allowance, never as an error.
    @State private var preannotationPause: String?
    /// Changes when repaired text replaces the file, for the success haptic.
    @State private var textRepaired: UUID?
    @State private var preannotationPauseShown = false
    @AppStorage("ebook.appearance") private var appearance = EbookAppearance.paper
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("ebook.prose.size") private var fontSize = 18.0
    @AppStorage("ebook.prose.leading") private var lineHeight = 1.6
    @AppStorage("ebook.compact.prose.size") private var compactFontSize: Double?
    @AppStorage("ebook.compact.prose.leading") private var compactLineHeight: Double?
    @AppStorage("ebook.latin.prose.size") private var latinFontSize: Double?
    @AppStorage("ebook.latin.prose.leading") private var latinLineHeight: Double?
    @AppStorage("ebook.japanese.prose.size") private var japaneseFontSize = 24.0
    @AppStorage("ebook.japanese.prose.leading") private var japaneseLineHeight = 1.7
    private var proseSize: Binding<Double> {
        if language == "Japanese" { return $japaneseFontSize }
        if !usesCompactTypography {
            guard language != "Chinese" else { return $fontSize }
            return Binding(get: { latinFontSize ?? (fontSize != 18 ? fontSize : 20) }, set: { latinFontSize = $0 })
        }
        return Binding(get: {
            if let compactFontSize { return compactFontSize }
            if fontSize != 18 { return fontSize }
            return language == "Chinese" ? 18 : 19
        }, set: { compactFontSize = $0 })
    }
    /// Regular-width screens read from further away. Garamond's small x-height
    /// sets about two points smaller than most text faces, so Latin books get more.
    private var regularSizeBoost: Double {
        guard !usesCompactTypography, language != "Japanese" else { return 0 }
        return language == "Chinese" ? 2 : 4
    }
    private var proseLeading: Binding<Double> {
        if language == "Japanese" { return $japaneseLineHeight }
        // Garamond's small x-height reads as an even texture at book leading
        // (Little.pdf sets 1.27). Untouched Latin defaults follow that; CJK keeps
        // its taller default and an explicit choice always wins.
        let latin = language != "Chinese"
        if !usesCompactTypography {
            guard latin else { return $lineHeight }
            return Binding(get: { latinLineHeight ?? (lineHeight != 1.6 ? lineHeight : 1.45) }, set: { latinLineHeight = $0 })
        }
        return Binding(get: {
            if let compactLineHeight { return compactLineHeight }
            if lineHeight != 1.6 || !latin { return lineHeight }
            return 1.3
        }, set: { compactLineHeight = $0 })
    }
    /// The middle of the five size choices; matches the fallbacks above.
    private var defaultProseSize: Double {
        if language == "Japanese" { return 24 }
        if language == "Chinese" { return 18 }
        return usesCompactTypography ? 19 : 20
    }
    private var leadingOptions: [Double] {
        if language == "Japanese" { return [1.5, 1.6, 1.7, 1.85, 2] }
        if language == "Chinese" { return [1.4, 1.5, 1.6, 1.75, 1.9] }
        return usesCompactTypography ? [1.2, 1.25, 1.3, 1.4, 1.5] : [1.25, 1.35, 1.45, 1.55, 1.7]
    }
    @Environment(\.nativeSync) private var sync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    private var usesCompactTypography: Bool { sizeClass != .regular || verticalSizeClass == .compact }
    @Environment(\.browserWorkspace) private var workspace
    @Environment(\.browserChromeHeight) private var browserChromeHeight
    @Environment(\.browserResourceActive) private var resourceActive

    private var readerPresentation: some View {
        ZStack {
            if let data {
                if format == "pdf" { NativePDFReader(data: data, reader: reader, command: reader.command, notes: notes, notesRevision: notes?.revision ?? 0, drawingEnabled: notes?.drawing == true, annotationRevision: reader.preannotations?.revision ?? 0)
                    .id(contentID).ignoresSafeArea(.container, edges: [.top, .bottom]) }
                else { NativeEPUBReader(data: data, language: language, reader: reader, command: reader.command, fontSize: proseSize.wrappedValue + regularSizeBoost, lineHeight: proseLeading.wrappedValue, appearance: appearance, bottomChromeHeight: browserChromeHeight, annotationRevision: reader.preannotations?.revision ?? 0).id(contentID).ignoresSafeArea(.container, edges: [.top, .bottom]) }
            }
            if refreshingContent && loading {
                ProgressView().padding(18)
                    .glassEffect(.regular, in: .circle)
                    .accessibilityLabel("正在更新内容")
            }
            if loading && !refreshingContent { ReadingLoadingIndicator(String(localized: "正在打开电子书")).frame(maxWidth: .infinity, maxHeight: .infinity).background(LeximoryPalette.paper) }
            if let loadError {
                LeximoryLoadFailureView(title: String(localized: "暂时无法打开电子书"), message: loadError,
                    retry: .init(title: String(localized: "重试"), systemImage: "arrow.clockwise", identifier: "ebook-load-retry") { Task { await load() } })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background((format == "epub" ? appearance.paperColor(dark: colorScheme == .dark) : LeximoryPalette.paper).ignoresSafeArea())
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            GlassEffectContainer(spacing: 8) {
                topControls
            }
            .padding(.top, 4)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: reader.chromeVisible)
        .overlay(alignment: .top) {
            if let item = definition, item.isDynamic {
                DefinitionTopTray(item: item, client: client, language: language) { definition = nil }
                    .id(item.id)
            }
        }
        .overlay(alignment: .top) {
            if reader.bookmarkNotice != nil {
                Text(reader.bookmarkErrorMessage)
                    .interfaceFont(.callout).padding(.horizontal, 20).padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 60).padding(.horizontal, 20)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("ebook-bookmark-error")
            }
        }
        .sensoryFeedback(.error, trigger: reader.bookmarkNotice)
        .overlay(alignment: .top) {
            if let preannotationPause, reader.bookmarkNotice == nil {
                Text(preannotationPause)
                    .interfaceFont(.callout).multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 60).padding(.horizontal, 20)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("ebook-preannotation-paused")
            }
        }
        .onChange(of: reader.preannotations?.quotaExhausted == true) { _, exhausted in
            guard exhausted, !preannotationPauseShown else { return }
            preannotationPauseShown = true
            Task {
                let allowance = await AIAllowanceKind.definitions.currentAllowance(session: accountSession)
                let message = String(localized: "\(AIAllowanceKind.definitions.exhaustedMessage(allowance))预注释已暂停。")
                preannotationPause = message
                UIAccessibility.post(notification: .announcement, argument: message)
                try? await Task.sleep(for: .seconds(5))
                preannotationPause = nil
            }
        }
        .background {
            AnnotationPopover(item: Binding(get: { definition?.isDynamic == false ? definition : nil }, set: {
                if $0 == nil, reader.annotationSelection?.id == definition?.requestID { reader.annotationSelection = nil }
                definition = $0
            }),
                              anchor: annotationRect, client: client, language: language, passthroughView: reader.annotationView)
        }
        .sensoryFeedback(.success, trigger: reader.bookmarkConfirmation) { _, _ in scenePhase == .active }
        .sensoryFeedback(.success, trigger: textRepaired) { _, _ in scenePhase == .active }
        .task(id: reader.bookmarkNotice) {
            guard reader.bookmarkNotice != nil else { return }
            UIAccessibility.post(notification: .announcement, argument: reader.bookmarkErrorMessage)
            do { try await Task.sleep(for: .seconds(4)); reader.bookmarkNotice = nil } catch {}
        }
        .accessibilityAction(named: reader.chromeVisible ? String(localized: "隐藏阅读工具") : String(localized: "显示阅读工具")) { reader.chromeVisible.toggle() }
        .accessibilityScrollAction { edge in
            if edge == .trailing { reader.navigate(reader.rightToLeft ? "previous" : "next") }
            if edge == .leading { reader.navigate(reader.rightToLeft ? "next" : "previous") }
        }
    }
    private var readerActivity: some View {
        readerPresentation
        .onChange(of: sync?.online) { _, _ in
            reader.offline = sync?.online == false && !ProcessInfo.processInfo.arguments.contains("--ebook-read-only")
            reader.readOnly = sync?.online == false || ProcessInfo.processInfo.arguments.contains("--ebook-read-only")
        }
        .task(id: reader.pdfOutline?.textID) { await reader.pdfOutline?.refreshAllowance() }
        .onChange(of: reader.readOnly) { _, readOnly in
            reader.pdfOutline?.online = !readOnly
            reader.pdfTextRepair?.online = !readOnly
            reader.preannotations?.resume(online: !readOnly, active: resourceActive && scenePhase == .active)
            if !readOnly {
                Task { await reader.pdfOutline?.refreshAllowance() }
                retryPosition()
            }
        }
        .task(id: notes?.document) { await notes?.run() }
        .onChange(of: notes?.drawing) { _, drawing in
            reader.drawingEnabled = drawing == true
            if drawing == true { reader.chromeVisible = true; definition = nil; tray = nil }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { positionSaver?.flush(); notes?.flush() }
            else { retryPosition() }
            reader.preannotations?.resume(online: !reader.readOnly, active: resourceActive && phase == .active)
        }
        .onChange(of: reader.backRequest) { _, _ in if let workspace { workspace.go(-1) } else { dismiss() } }
        .onChange(of: resourceActive, initial: true) { _, active in updateResourceActivity(active) }
    }
    private var readerSelectionLifecycle: some View {
        readerActivity
        .onChange(of: reader.trayRequest) { _, request in
            guard resourceActive, let request else { return }
            tray = EbookTray(rawValue: request); reader.trayRequest = nil
        }

        .onDisappear { positionSaver?.flush(); notes?.deactivate(); reader.preannotations?.stop(); reader.pdfTextRepair?.stop() }
        .onChange(of: reader.preannotations?.enabled) { _, _ in reader.requestPreannotations?() }
        .onReceive(NotificationCenter.default.publisher(for: .ebookPreannotationPreferenceChanged)) { _ in
            Task { await reader.preannotations?.restorePreference() }
        }
        .onChange(of: reader.annotationSelection?.id) { _, _ in
            guard let tap = reader.annotationSelection else {
                if definition?.isDynamic == false { definition = nil }
                return
            }
            annotationRect = tap.rect
            definition = DefinitionPresentation(source: .ebookAnnotation(textID: article.id.rawValue, unitID: tap.prepared.unitID, annotation: tap.prepared.annotation), definition: tap.prepared.annotation.definition, sourceTitle: article.title, requestID: tap.id)
        }
        .onChange(of: reader.selectionAction?.id) { _, _ in handleSelectionAction() }
        .onChange(of: definition?.id) { _, id in if id == nil { reader.endLookup?() } }
        .onChange(of: reader.bookmarkColorRequest) { _, request in
            reader.bookmarkColorRequest = nil
            guard let request, let previous = reader.beginBookmarkColorChange(request) else { return }
            guard let updated = reader.bookmarks.first(where: { $0.id == previous.id }) else { return }
            Task { await client?.editHighlight(textID: article.id.rawValue, bookmark: updated) }
        }
        .onChange(of: reader.bookmarkRemovalRequest) { _, id in
            reader.bookmarkRemovalRequest = nil
            guard let id, reader.canEditHighlights, let bookmark = reader.beginBookmarkRemoval(id) else { return }
            Task { await client?.editHighlight(textID: article.id.rawValue, bookmark: bookmark, removed: true) }
        }
    }
    private var readerLifecycle: some View {
        readerSelectionLifecycle
        .task(id: article.id) { await load() }
        .task(id: resourceActive) {
            guard resourceActive, let client, let loadedBook = reader.book else { return }
            await refreshBook(loadedBook, client: client)
        }
        .onChange(of: reader.loadFailure) { _, failure in if let failure { loading = false; refreshingContent = false; loadError = failure } }
        .onChange(of: reader.ready) { _, ready in if ready { loading = false; refreshingContent = false } }
        .onChange(of: textRepairAssessment, initial: true) { _, key in
            guard key != nil else { return }
            reader.pdfTextRepair?.assess(around: max(0, (Int(reader.location ?? "") ?? 1) - 1))
        }
        .onChange(of: reader.location) { previous, location in
            // Only pages the reader settled on while reading here are saved; offline ones wait on this device.
            guard reader.format == "pdf", !reader.readOnly || reader.offline, reader.ready, resourceActive,
                  previous != location, let location else { return }
            positionSaver?.schedule(location)
        }
        .onChange(of: reader.pdfReadingSpot) { _, spot in
            guard reader.format == "pdf", !reader.readOnly || reader.offline, reader.ready, resourceActive,
                  let spot, let client, let url = reader.book?.descriptor.url else { return }
            let textID = article.id.rawValue
            Task { await client.recordPDFReadingSpot(textID: textID, url: url, spot: spot) }
        }
    }
    private func updateResourceActivity(_ active: Bool) {
        reader.preannotations?.resume(online: !reader.readOnly, active: active && scenePhase == .active)
        if active {
            retryPosition()
            workspace?.ebookReader = reader
            workspace?.ebookTextID = article.id.rawValue
            if let workspace {
                reader.search = { [weak workspace] (query: String) in workspace?.search(query) }
            } else { reader.search = nil }
            if let notes { sync?.activePDF = notes.document; sync?.scheduleNotes() }
        } else {
            reader.search = nil; definition = nil; tray = nil
            if reader.format == "epub" { reader.dismissSelection?() }
            positionSaver?.flush(); notes?.deactivate()
        }
    }
    /// Sends a position this device recorded while the server could not be reached.
    private func retryPosition() {
        guard resourceActive, !reader.readOnly, reader.book != nil, let client else { return }
        let textID = article.id.rawValue
        Task { try? await client.synchronizeEbookPosition(textID: textID) }
    }
    private func handleSelectionAction() {
        guard let action = reader.selectionAction else { return }
        reader.annotationSelection = nil
        switch action.kind {
        case .define:
            definition = DefinitionPresentation(source: .ebook(textID: article.id.rawValue, quote: action.selection.quote, context: action.selection.context, offset: action.selection.offset), definition: nil, sourceTitle: article.title)
        case .bookmark(let color): Task { await saveBookmark(action.selection, color: color) }
        }
    }
    var body: some View {
        readerLifecycle
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ebook-reader")
        .accessibilityValue(readerAccessibilityValue)
    }
    private var readerAccessibilityValue: String {
        guard reader.ready else { return String(localized: "正在打开") }
        return format == "epub" ? String(localized: "epub已打开，\(reader.chapter ?? "")，章节第\(reader.chapterPage)页") : String(localized: "pdf已打开")
    }
    private var contentsTray: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if format == "pdf" {
                    PDFOutlineControls(model: reader.pdfOutline, readOnly: reader.readOnly)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
                List(reader.chapters) { chapter in
                    Button { reader.navigate("display", value: chapter.location); tray = nil } label: {
                        Text(chapter.title).foregroundStyle(LeximoryPalette.ink)
                            .padding(.leading, CGFloat(chapter.depth) * 16)
                    }
                    .listRowBackground(LeximoryPalette.paper)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .background(LeximoryPalette.paper)
            .navigationTitle("目录").navigationBarTitleDisplayMode(.inline)
        }
        .frame(minWidth: sizeClass == .regular ? 360 : nil, idealHeight: min(540, CGFloat(reader.chapters.count) * 48 + (format == "pdf" ? 164 : 100)))
        .presentationCompactAdaptation(.sheet).presentationDetents([.medium, .large])
        .presentationBackground(LeximoryPalette.paper)
    }
    private var bookmarksTray: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(reader.highlightGroups(language: language).enumerated(), id: \.element.id) { index, group in
                        if index > 0 { Divider() }
                        Button {
                            if let location = group.lead.location { reader.navigate("display", value: location); tray = nil }
                        } label: {
                            EbookHighlightRow(group: group, heading: reader.highlightHeading(group.lead), number: index + 1,
                                              language: language, isPDF: format == "pdf")
                        }.buttonStyle(.plain)
                            .disabled(group.lead.location?.isEmpty != false)
                    }
                }.padding(.horizontal, 20)
            }.background(LeximoryPalette.paper)
                .overlay {
                    if reader.bookmarks.isEmpty {
                        LeximoryUnavailableView(String(localized: "暂无标记"), systemImage: "highlighter",
                            message: reader.canEditHighlights ? String(localized: "选中文字后，轻点「荧光笔」即可摘录。") : nil)
                    }
                }
                .navigationTitle("荧光笔").navigationBarTitleDisplayMode(.inline)
        }.frame(idealWidth: sizeClass == .regular ? 400 : nil, maxWidth: sizeClass == .regular ? 400 : nil,
                idealHeight: min(620, max(260, CGFloat(reader.bookmarks.count) * 180 + 80)))
            .presentationCompactAdaptation(.sheet).presentationDetents([.medium, .large])
            .presentationBackground(LeximoryPalette.paper)
    }
    /// The tools sit at the top trailing edge; the page position lives in the workspace's address bar.
    private var topControls: some View {
        HStack(spacing: 8) {
            readerNavigation
            if reader.chromeVisible || reader.drawingEnabled {
                readerActions.fixedSize(horizontal: true, vertical: false).transition(.opacity)
            }
        }.frame(height: 44)
            .buttonStyle(.plain).foregroundStyle(LeximoryPalette.ink)
            .padding(.horizontal, 16)
    }
    /// Only the debug fixture harness shows a reader outside the workspace; it stands in for the
    /// workspace's back button and address bar there.
    @ViewBuilder private var readerNavigation: some View {
        if workspace == nil {
            if reader.chromeVisible {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 16))
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("返回")
            }
            EbookPagePosition(reader: reader, title: article.title, color: readerLabelColor)
                .interfaceFont(.subheadline).opacity(reader.ready ? 1 : 0)
        }
        Spacer(minLength: 0)
    }
    private func trayBinding(_ item: EbookTray) -> Binding<Bool> {
        Binding(get: { tray == item }, set: { presented in
            if presented { tray = item }
            else if tray == item { tray = nil }
        })
    }
    /// One of the reader's tools. Their glass unites into a single capsule, as tall as the back
    /// button and page pill; each tool keeps a full 44-point target.
    private func readerTool(_ label: some View) -> some View {
        label.frame(width: 44, height: 36)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectUnion(id: "reader-tools", namespace: readerTools)
            .frame(height: 44).contentShape(Rectangle())
    }
    private func readerActionIcon(_ symbol: String) -> some View {
        readerTool(Image(systemName: symbol).font(.system(size: 17)))
    }
    private var readerActions: some View {
        GlassEffectContainer(spacing: 0) { HStack(spacing: 0) {
            if format == "pdf" {
                Button {
                    guard let notes else { return }
                    if !notes.drawing && (notes.localError || notes.loadError || !notes.problems.isEmpty) { notes.showsProblems = true }
                    else { Task { await notes.toggleDrawing() } }
                } label: {
                    readerActionIcon(notes?.drawing == true ? "checkmark" : "pencil.tip")
                        .overlay(alignment: .topTrailing) {
                            if notes?.localError == true || notes?.loadError == true || notes?.problems.isEmpty == false {
                                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12)).foregroundStyle(.orange)
                                    .padding(.top, 7).padding(.trailing, 5)
                            }
                        }
                }
                .accessibilityLabel(notes?.drawing == true ? String(localized: "完成手写") : String(localized: "手写笔记"))
                .accessibilityHint("手写时用双指滚动页面。")
                .accessibilityIdentifier("pdf-drawing-toggle")
                .disabled(!reader.ready || notes == nil || notes?.preparing == true || !PDFDrawingOverlays.supportsDrawing)
                .popover(isPresented: Binding(get: { notes?.showsProblems == true }, set: { notes?.showsProblems = $0 })) {
                    if let notes { PDFNotesProblems(model: notes) }
                }
            }
            if format == "pdf", let repair = reader.pdfTextRepair, repair.needed || repair.busy, notes?.drawing != true {
                Button { repair.presented = true } label: { readerTool(PDFTextRepairIcon(model: repair)) }
                    .accessibilityLabel("重新识别文字")
                    .accessibilityValue(repair.busy ? "正在识别" : "")
                    .accessibilityIdentifier("pdf-text-repair")
                    .disabled(!reader.ready)
                    .popover(isPresented: Binding(get: { repair.presented }, set: { repair.presented = $0 })) {
                        PDFTextRepairPanel(model: repair)
                    }
            }
            Button { tray = .contents } label: { readerActionIcon("list.bullet") }
                .accessibilityLabel("目录").accessibilityIdentifier("ebook-contents").disabled(!reader.ready)
                .popover(isPresented: trayBinding(.contents)) { contentsTray }
            Button { tray = .bookmarks } label: { readerActionIcon("highlighter") }
                .accessibilityLabel("荧光笔").accessibilityIdentifier("ebook-bookmarks").disabled(!reader.ready)
                .popover(isPresented: trayBinding(.bookmarks)) { bookmarksTray }
            if format == "epub" {
                Button { tray = .settings } label: { readerActionIcon("slider.horizontal.3") }
                    .accessibilityLabel("阅读选项").accessibilityIdentifier("ebook-settings").disabled(!reader.ready)
                    .popover(isPresented: trayBinding(.settings)) { readingSettings.presentationCompactAdaptation(.sheet) }
            }
        }.padding(.horizontal, 4) }
    }
    private var progressControl: some View {
        Slider(value: Binding(get: { scrubPosition ?? Double(reader.location ?? "1") ?? 1 }, set: { scrubPosition = $0 }), in: 1...Double(max(2, reader.totalPages)), step: 1) { editing in
            if !editing, let position = scrubPosition { reader.navigate("display", value: String(Int(position))); scrubPosition = nil }
        }.accessibilityLabel("阅读进度")
            .accessibilityValue("第\(Int(scrubPosition ?? Double(reader.location ?? "1") ?? 1))页，共\(reader.totalPages)页")
            .disabled(reader.totalPages < 2)
    }
    private var readerLabelColor: Color {
        format == "epub"
            ? appearance.inkColor(dark: colorScheme == .dark, softerInk: language == "Chinese" || language == "Japanese")
            : LeximoryPalette.muted
    }

    private var readingSettings: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if format == "epub" {
                        if reader.totalPages > 0 {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("阅读进度")
                                progressControl
                            }
                        }
                        EbookThemePicker(selection: $appearance)
                        VStack(alignment: .leading, spacing: 12) { Text("字号"); EbookStepPicker(title: String(localized: "字号"), kind: .size(language == "Japanese" ? "あ" : language == "Chinese" ? "文" : "A"), value: proseSize, options: [-4, -2, 0, 2, 4].map { defaultProseSize + $0 }) }
                        VStack(alignment: .leading, spacing: 12) { Text("行距"); EbookStepPicker(title: String(localized: "行距"), kind: .leading, value: proseLeading, options: leadingOptions) }
                    }
                }.interfaceFont(.body).foregroundStyle(LeximoryPalette.ink)
                    .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }.background(LeximoryPalette.paper)
                .navigationTitle("阅读选项").navigationBarTitleDisplayMode(.inline)
        }.frame(minWidth: sizeClass == .regular ? 340 : nil, idealHeight: 400)
            .presentationDetents(typeSize.isAccessibilitySize || verticalSizeClass == .compact ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(LeximoryPalette.paper).tint(LeximoryPalette.ink)
    }
    private func load() async {
        reader.preannotations?.stop(); reader.preannotations = nil
        notes?.deactivate(); notes = nil; reader.drawingEnabled = false
        reader.pdfOutline = nil; reader.highlightOrder = []
        reader.pdfTextRepair?.stop(); reader.pdfTextRepair = nil
        positionSaver?.flush()
        reader.positionSaver = nil; reader.location = nil; reader.resumeLocation = nil
        reader.pdfOpeningSpot = nil; reader.pdfReadingSpot = nil
        reader.canBookmark = client != nil || ProcessInfo.processInfo.arguments.contains("--ebook-bookmark-fixtures")
        reader.offline = sync?.online == false && !ProcessInfo.processInfo.arguments.contains("--ebook-read-only")
        reader.readOnly = sync?.online == false || ProcessInfo.processInfo.arguments.contains("--ebook-read-only")
        reader.rightToLeft = language == "Japanese"
        bookRequest = UUID(); reader.book = nil
        loading = true; refreshingContent = false; loadError = nil; reader.ready = false; reader.loadFailure = nil; data = nil
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--resource-load-failure-fixture") {
            loading = false; loadError = String(localized: "请检查网络后重试。"); return
        }
        #endif
        do {
            if let localInput {
                reader.format = localInput.book.descriptor.format
                data = localInput.book.data
                reader.book = localInput.book
                reader.canBookmark = false
            } else if let client {
                let book: LocalEbook
                let cached = await client.cachedEbook(textID: article.id.rawValue)
                if let cached { book = cached }
                else {
                    guard sync?.online != false else { throw URLError(.notConnectedToInternet) }
                    book = try await client.downloadEbook(textID: article.id.rawValue)
                }
                try Task.checkCancellation()
                if book.descriptor.format == "pdf", book.descriptor.pdfSourceVersion != nil, let store = client.notesStore {
                    notes = PDFNotesModel(book: book, store: store, sync: sync)
                }
                reader.location = book.location; reader.bookmarks = book.descriptor.bookmarks
                if book.descriptor.format == "pdf" {
                    reader.pdfOpeningSpot = await client.pdfReadingSpot(textID: article.id.rawValue, url: book.descriptor.url,
                                                                        page: Int(book.location ?? "") ?? 1)
                    reader.pdfOutline = PDFOutlineModel(book: book, client: client)
                    reader.pdfOutline?.online = !reader.readOnly
                    reader.pdfTextRepair = makeTextRepair(book, client: client)
                }
                reader.format = book.descriptor.format; data = book.data
                reader.book = book
                configurePositionSaver(book, client: client)
                retryPosition()
                await configurePreannotations(book, client: client)
                if cached != nil { await refreshBook(book, client: client) }
            } else {
                reader.format = article.resource.hasSuffix("pdf") ? "pdf" : "epub"
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ebook-bookmark-fixtures") {
                    reader.bookmarks = format == "pdf" ? [
                        EbookBookmark(id: 1, quote: "The final PDF page", chapter: "The final page", location: "2")
                    ] : [
                        EbookBookmark(id: 1, quote: "We walked along the bank. The river was calm.", chapter: "The river", location: "one.xhtml"),
                        EbookBookmark(id: 2, quote: "The final chapter remains readable after rotation.", chapter: "The garden", location: "two.xhtml", color: .pink)
                    ]
                }
                if language == "Japanese", let path = ProcessInfo.processInfo.environment["LEXIMORY_EXAMPLE_EPUB"] {
                    data = try Data(contentsOf: URL(fileURLWithPath: path))
                } else if format == "pdf", let path = UserDefaults.standard.string(forKey: "LEXIMORY_EXAMPLE_PDF") {
                    data = try Data(contentsOf: URL(fileURLWithPath: path))
                } else {
                    guard let url = Bundle.main.url(forResource: article.resource, withExtension: nil) else { throw CocoaError(.fileNoSuchFile) }
                    data = try Data(contentsOf: url)
                }
                if format == "pdf", ProcessInfo.processInfo.arguments.contains("--pdf-outline-failure-fixture"), let data {
                    reader.pdfOutline = PDFOutlineModel(textID: article.id.rawValue, data: data, revision: nil, writable: true,
                        generate: { _, _ in throw URLError(.cannotConnectToHost) },
                        save: { _, _, _, _ in throw URLError(.cannotConnectToHost) },
                        usage: { Account.Allowance(used: 0, limit: 10, resetsIn: 300) })
                }
                if format == "pdf", ProcessInfo.processInfo.arguments.contains("--pdf-text-repair-fixture") {
                    // Repairs stay on the device: the repaired file replaces the open one in place.
                    reader.pdfTextRepair = PDFTextRepairModel(textID: article.id.rawValue, version: UUID().uuidString, language: language,
                        writable: true, source: { data }, replace: { repaired in
                            reader.pdfTextRepair = nil
                            reader.ready = false; loading = true; refreshingContent = true
                            data = repaired; contentID = UUID(); textRepaired = UUID()
                            return nil
                        })
                }
                #else
                guard let url = Bundle.main.url(forResource: article.resource, withExtension: nil) else { throw CocoaError(.fileNoSuchFile) }
                data = try Data(contentsOf: url)
                #endif
            }
        } catch {
            if !Task.isCancelled {
                loading = false; loadError = sync?.online == false ? String(localized: "请连接网络后重试。") : String(localized: "请检查网络后重试。")
            }
        }
    }
    private func refreshBook(_ book: LocalEbook, client: MobileClient) async {
        guard sync?.online != false, reader.pdfOutline?.busy != true, reader.pdfOutline?.hasPendingSave != true,
              reader.pdfTextRepair?.busy != true else { return }
        let request = UUID(); bookRequest = request
        let bookmarks = reader.bookmarks
        do {
            let refreshed = try await client.downloadEbook(textID: article.id.rawValue)
            try Task.checkCancellation()
            guard bookRequest == request, reader.pdfOutline?.busy != true, reader.pdfOutline?.hasPendingSave != true,
                  reader.pdfTextRepair?.busy != true else { return }
            if let outline = reader.pdfOutline,
               refreshed.descriptor.pdfSourceVersion == book.descriptor.pdfSourceVersion,
               refreshed.descriptor.outlineRevision == outline.revision {
                if reader.bookmarks == bookmarks { reader.bookmarks = refreshed.descriptor.bookmarks }
                followRemotePosition(from: book, to: refreshed)
                reader.book = refreshed
                return
            }
            if refreshed.data != book.data || refreshed.descriptor.format != book.descriptor.format {
                let previousSaver = positionSaver
                await previousSaver?.suspend()
                // A new outline file has the same pages, so it reopens at the same spot.
                let openingSpot = refreshed.descriptor.format == "pdf"
                    ? await client.pdfReadingSpot(textID: article.id.rawValue, url: refreshed.descriptor.url, page: Int(refreshed.location ?? "") ?? 1)
                    : nil
                guard bookRequest == request, !Task.isCancelled else { previousSaver?.resume(); return }
                notes?.deactivate(); notes = nil
                reader.ready = false; loading = true; refreshingContent = true
                reader.location = refreshed.location; reader.resumeLocation = nil; reader.format = refreshed.descriptor.format
                reader.pdfOpeningSpot = openingSpot; reader.pdfReadingSpot = nil
                reader.bookmarks = refreshed.descriptor.bookmarks
                if refreshed.descriptor.format == "pdf", refreshed.descriptor.pdfSourceVersion != nil, let store = client.notesStore {
                    notes = PDFNotesModel(book: refreshed, store: store, sync: sync)
                }
                reader.pdfOutline = refreshed.descriptor.format == "pdf" ? PDFOutlineModel(book: refreshed, client: client) : nil
                reader.pdfOutline?.online = !reader.readOnly
                reader.pdfTextRepair?.stop()
                reader.pdfTextRepair = refreshed.descriptor.format == "pdf" ? makeTextRepair(refreshed, client: client) : nil
                configurePositionSaver(refreshed, client: client)
                data = refreshed.data; contentID = UUID()
            } else {
                if reader.bookmarks == bookmarks { reader.bookmarks = refreshed.descriptor.bookmarks }
                followRemotePosition(from: book, to: refreshed)
            }
            reader.book = refreshed
            await configurePreannotations(refreshed, client: client)
        } catch {
            // A failed revalidation must leave the cached book readable.
            guard !Task.isCancelled, bookRequest == request else { return }
            if MobileClient.isAccessFailure(error) {
                reader.preannotations?.stop(); reader.preannotations = nil
                notes?.deactivate(); notes = nil; data = nil; reader.book = nil; reader.pdfOutline = nil; loading = false
                reader.pdfTextRepair?.stop(); reader.pdfTextRepair = nil
                loadError = String(localized: "暂时无法访问这本电子书。")
            }
        }
    }
    /// A cached PDF opens at the position it was cached with. When the server has a newer
    /// one (read further on another device) and this reader has not moved yet, go there.
    private func followRemotePosition(from book: LocalEbook, to refreshed: LocalEbook) {
        guard reader.format == "pdf", let remote = refreshed.location, remote != book.location, Int(remote) != nil,
              (reader.location ?? "1") == (book.location ?? "1") else { return }
        reader.navigate("display", value: remote)
    }
    /// Starts the text check once the PDF is on screen.
    private var textRepairAssessment: ObjectIdentifier? {
        guard reader.ready, resourceActive, let repair = reader.pdfTextRepair else { return nil }
        return ObjectIdentifier(repair)
    }
    private func makeTextRepair(_ book: LocalEbook, client: MobileClient) -> PDFTextRepairModel? {
        guard book.descriptor.format == "pdf", let version = book.descriptor.pdfSourceVersion, !version.isEmpty else { return nil }
        let model = PDFTextRepairModel(
            textID: book.descriptor.text.id, version: version, language: language,
            writable: book.descriptor.library.owned && !book.descriptor.library.shadow,
            source: { [reader] in reader.pdfOutline?.savedData ?? reader.book?.data },
            replace: { data in try await installRepairedText(data, replacing: book, client: client) })
        model.online = !reader.readOnly
        return model
    }
    /// Uploads a repaired file in place of the open one and keeps reading where the reader is.
    /// Handwritten notes move to the new file version; it has the same pages.
    private func installRepairedText(_ repaired: Data, replacing book: LocalEbook, client: MobileClient) async throws -> String? {
        let textID = book.descriptor.text.id
        guard let oldVersion = book.descriptor.pdfSourceVersion else { throw PDFTextRepair.Failure.unreadable }
        let oldDocument = PDFNoteDocument(textID: textID, pdfVersion: oldVersion)
        await notes?.flush()?.value
        // Notes kept only on the server must be known before the file changes.
        let remoteNotes = client.notesStore == nil ? [] : try await client.allPDFNotes(of: oldDocument)
        let saver = positionSaver
        await saver?.suspend()
        let replacement: (text: CatalogText, book: LocalEbook?)
        do { replacement = try await client.replacePDF(textID: textID, data: repaired, location: reader.location) }
        catch { saver?.resume(); throw error }
        await workspace?.contentChanged(replacement.text, reloadReader: false)
        // Without the new descriptor the reader keeps this file; it opens the new one next time.
        guard reader.book?.descriptor.text.id == textID, let replaced = replacement.book,
              let newVersion = replaced.descriptor.pdfSourceVersion else { saver?.resume(); return nil }
        PDFTextRepairModel.record(false, textID: textID, version: newVersion)
        notes?.deactivate(); await notes?.flush()?.value
        try? await client.notesStore?.carryNotes(from: oldDocument, to: PDFNoteDocument(textID: textID, pdfVersion: newVersion),
                                                 remote: remoteNotes)
        await adoptRepairedBook(replaced, client: client)
        textRepaired = UUID()
        UIAccessibility.post(notification: .announcement, argument: String(localized: "已重新识别文字"))
        return newVersion
    }
    /// Swaps in a repaired file at the same page without the server's reading position.
    private func adoptRepairedBook(_ book: LocalEbook, client: MobileClient) async {
        let page = book.location
        let spot = [reader.pdfReadingSpot, reader.pdfOpeningSpot].compactMap { $0 }.first { String($0.page) == page }
        bookRequest = UUID()
        notes = nil
        reader.ready = false; loading = true; refreshingContent = true
        reader.location = book.location; reader.resumeLocation = nil
        reader.pdfOpeningSpot = spot; reader.pdfReadingSpot = nil
        if let store = client.notesStore { notes = PDFNotesModel(book: book, store: store, sync: sync) }
        reader.pdfOutline = PDFOutlineModel(book: book, client: client)
        reader.pdfOutline?.online = !reader.readOnly
        // The finishing repair runs this; it ends on its own once this returns.
        reader.pdfTextRepair = makeTextRepair(book, client: client)
        configurePositionSaver(book, client: client)
        data = book.data; contentID = UUID()
        reader.book = book
        if let page { positionSaver?.schedule(page) }
        if let spot {
            let url = book.descriptor.url
            Task { await client.recordPDFReadingSpot(textID: book.descriptor.text.id, url: url, spot: spot) }
        }
        await configurePreannotations(book, client: client)
    }
    private func configurePositionSaver(_ book: LocalEbook, client: MobileClient) {
        let textID = article.id.rawValue
        if client.localStore != nil {
            let url = book.descriptor.url
            reader.positionSaver = EbookPositionSaver(checkpoint: { location in
                await client.recordEbookPosition(textID: textID, url: url, location: location)
            }, save: { _ in
                try await client.synchronizeEbookPosition(textID: textID)
            })
        } else {
            reader.positionSaver = EbookPositionSaver { location in
                try await client.saveEbookPosition(textID: textID, location: location)
            }
        }
    }
    private func configurePreannotations(_ book: LocalEbook, client: MobileClient) async {
        guard let version = book.descriptor.sourceVersion else { return }
        if reader.preannotations?.sourceVersion == version { return }
        reader.preannotations?.stop()
        let model = EbookPreannotationModel(textID: article.id.rawValue, sourceVersion: version, client: client)
        model.online = !reader.readOnly; model.active = resourceActive && scenePhase == .active
        reader.preannotations = model
        await model.restorePreference()
        reader.requestPreannotations?()
    }
    private func saveBookmark(_ selection: EbookSelection, color: EbookHighlightColor) async {
        guard reader.canEditHighlights, let client else { return }
        let pending = reader.beginBookmark(selection, color: color)
        await client.editHighlight(textID: article.id.rawValue, bookmark: pending)
    }
}

private struct EbookHighlightRow: View {
    let group: EbookHighlightGroup
    let heading: String?
    let number: Int
    let language: String
    let isPDF: Bool
    @Environment(\.accessibilityDifferentiateWithoutColor) private var showColorName
    var body: some View {
        let bookmark = group.lead, quote = group.passage.text
        let chapter = heading?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let page = isPDF ? bookmark.location.flatMap { Int($0) } : nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(page.map { "P\($0)" } ?? number.formatted(.number.precision(.integerLength(2...))))
                    .monospacedDigit()
                    .displayFont(.title3)
                    .foregroundStyle(Color.black.opacity(0.82))
                    .padding(.horizontal, 9)
                    .background {
                        MarkerStroke().fill(Color(bookmark.color.ink.withAlphaComponent(0.88)))
                    }
                    .fixedSize()
                if showColorName {
                    Text(bookmark.color.title).interfaceFont(.footnote).foregroundStyle(.secondary)
                }
                if !chapter.isEmpty {
                    Text(chapter).interfaceFont(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if bookmark.location?.isEmpty == false {
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            HighlightPassage(pieces: group.passage.pieces, language: language)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel([bookmark.color.title, page.map { String(localized: "第\($0)页") } ?? "", chapter, quote].filter { !$0.isEmpty }.joined(separator: String(localized: "，")))
    }

    private struct MarkerStroke: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: 4, y: 2))
                path.addLine(to: CGPoint(x: rect.maxX, y: 0))
                path.addLine(to: CGPoint(x: rect.maxX - 4, y: rect.maxY - 2))
                path.addLine(to: CGPoint(x: 0, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// A highlight, or highlights from one sentence with faded ellipses for the words between.
private struct HighlightPassage: UIViewRepresentable {
    let pieces: [HighlightPassages.Piece]
    let language: String
    @Environment(\.colorScheme) private var scheme

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        var omitted: [NSRange] = [], text = ""
        for piece in pieces {
            switch piece {
            case .quote(let quote), .join(let quote): text += quote
            case .ellipsis(let spaced):
                let mark = spaced ? " … " : "…"
                omitted.append(NSRange(location: (text as NSString).length, length: (mark as NSString).length))
                text += mark
            }
        }
        let passage = NSMutableAttributedString(attributedString: ReaderAttributes.paragraph(text, language: language, printInk: scheme == .light))
        for range in omitted where NSMaxRange(range) <= passage.length {
            let ink = passage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? UIColor ?? .label
            passage.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.35), range: range)
        }
        label.attributedText = passage
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}

private struct NativeEPUBReader: UIViewRepresentable {
    let data: Data
    let language: String
    let reader: EbookReaderState
    let command: (id: UUID, action: String, value: String?)?
    let fontSize: Double
    let lineHeight: Double
    let appearance: EbookAppearance
    var bottomChromeHeight: CGFloat = 0
    var annotationRevision = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.browserWorkspace) private var workspace
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "reader")
        let web = LearningWebView(frame: .zero, configuration: config)
        web.reader = reader
        reader.annotationView = web
        reader.requestPreannotations = { [weak coordinator = context.coordinator] in
            coordinator?.requestAnnotations()
            coordinator?.pageTurn?.prepare()
        }
        reader.dismissSelection = { [weak web] in
            guard let web else { return }
            web.dismissSelectionMenu()
            Task { _ = try? await web.callAsyncJavaScript("window.readerClearSelection()", arguments: [:], in: nil, contentWorld: .page) }
        }
        context.coordinator.pageTurn = EPUBPageTurn(web: web, reader: reader)
        context.coordinator.web = web
        context.coordinator.gestures.install(on: web, centerTap: true)
        if ScribbleLookupPreference.isSupported {
            let scribble = WebScribbleLookup.ebook(web: web, reader: reader)
            scribble.willBegin = { [weak coordinator = context.coordinator] in coordinator?.gestures.cancelTracking() }
            scribble.prepare = { [weak reader, weak web] in
                reader?.annotationSelection = nil
                web?.dismissHighlightMenu()
                reader?.dismissSelection?()
            }
            // The Pencil turns pages too: the page turn waits on each stroke's intent.
            scribble.pageTurn = context.coordinator.pageTurn?.pan
            // Japanese books are set in vertical-rl (see the theme below).
            scribble.verticalWriting = { [weak reader] in reader?.rightToLeft == true }
            web.scribble = scribble
            reader.endLookup = { [weak scribble] in scribble?.endLookup() }
        }
        web.navigationDelegate = context.coordinator
        #if DEBUG
        web.isInspectable = true
        #endif
        web.isOpaque = false; web.backgroundColor = LeximoryPalette.paperUI
        web.scrollView.bounces = false
        web.scrollView.delaysContentTouches = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        guard let url = Bundle.main.url(forResource: "ebook-reader", withExtension: "html") else { return web }
        web.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL)
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.updateAnnotations()
        let theme = context.coordinator.theme(web)
        if reader.ready, theme != context.coordinator.appliedTheme {
            context.coordinator.appliedTheme = theme
            context.coordinator.pageTurn?.invalidateSnapshot()
            Task { [weak coordinator = context.coordinator] in
                _ = try? await web.callAsyncJavaScript("await window.readerTheme(theme)", arguments: ["theme": theme], in: nil, contentWorld: .page)
                coordinator?.appliedAnnotationRevision = -1
                coordinator?.requestAnnotations()
                coordinator?.updateAnnotations()
                coordinator?.pageTurn?.prepare()
            }
        }
        let bookmarks = reader.bookmarks.map { ["id":String($0.id), "location":$0.location ?? "", "quote":$0.quote, "color":$0.color.rawValue] }
        if reader.ready, bookmarks != context.coordinator.appliedBookmarks {
            context.coordinator.appliedBookmarks = bookmarks
            context.coordinator.pageTurn?.invalidateSnapshot()
            Task { [weak coordinator = context.coordinator] in
                _ = try? await web.callAsyncJavaScript("window.readerBookmarks(quotes)", arguments: ["quotes": bookmarks], in: nil, contentWorld: .page)
                (web as? LearningWebView)?.refreshHighlightMenu()
                coordinator?.pageTurn?.prepare()
                await coordinator?.updateHighlightOrder(bookmarks, in: web)
            }
        }
        if reader.ready, let command, command.id != context.coordinator.commandID {
            (web as? LearningWebView)?.dismissHighlightMenu()
            context.coordinator.commandID = command.id
            context.coordinator.pageTurn?.invalidateSnapshot()
            let quote = command.action == "display" ? reader.bookmarks.first { $0.location == command.value }?.quote : nil
            Task { [weak coordinator = context.coordinator] in
                do {
                    _ = try await web.callAsyncJavaScript("return await window.readerCommand(action, value, quote)", arguments: ["action": command.action, "value": command.value ?? "", "quote": quote ?? ""], in: nil, contentWorld: .page)
                } catch {
                    reader.bookmarkErrorMessage = command.action == "display" ? String(localized: "未能跳转到所选位置，请重试。") : String(localized: "未能翻页，请重试。")
                    reader.bookmarkNotice = UUID()
                }
                coordinator?.pageTurn?.prepare()
            }
        }
    }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        (web as? LearningWebView)?.dismissSelectionMenu()
        (web as? LearningWebView)?.scribble?.tearDown()
        coordinator.pageTurn?.stop()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
        web.navigationDelegate = nil
    }
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: NativeEPUBReader
        var commandID: UUID?
        var appliedTheme: [String: String] = [:]
        var appliedBookmarks: [[String: String]] = []
        var appliedAnnotationRevision = -1
        weak var web: WKWebView?
        var pageTurn: EPUBPageTurn?
        let gestures: EbookGestures
        init(_ parent: NativeEPUBReader) { self.parent = parent; gestures = EbookGestures(reader: parent.reader) }
        func updateHighlightOrder(_ bookmarks: [[String: String]], in web: WKWebView) async {
            let result = try? await web.callAsyncJavaScript("return await window.readerHighlightOrder(entries)",
                                                            arguments: ["entries": bookmarks], in: nil, contentWorld: .page)
            // A newer save asks again with its own list.
            guard bookmarks == appliedBookmarks, let rows = result as? [[String: Any]] else { return }
            parent.reader.highlightOrder = rows.compactMap { row in
                (row["id"] as? String).flatMap(Int.init).map { EbookHighlightOrderEntry(id: $0, gapBefore: row["gap"] as? String) }
            }
        }
        func requestAnnotations() {
            guard parent.reader.preannotations?.enabled == true, parent.reader.ready, let web else { return }
            let origin = parent.reader.location
            let version = parent.reader.preannotations?.sourceVersion
            Task { [weak self, weak web] in
                guard let self, let web,
                      let values = try? await web.callAsyncJavaScript("await navigationIdle(); return window.readerAnnotationViewport()", arguments: [:], in: nil, contentWorld: .page) as? [[String: String]] else { return }
                let units = values.compactMap { value -> EbookAnnotationUnit? in
                    guard let location = value["location"], let text = value["text"] else { return nil }
                    return EbookAnnotationUnit(location: location, text: text)
                }
                guard parent.reader.preannotations?.sourceVersion == version else { return }
                parent.reader.receiveAnnotationUnits(units, origin: origin)
            }
        }
        func updateAnnotations() {
            guard parent.reader.ready, let web else { return }
            let revision = parent.reader.preannotations?.revision ?? 0
            guard revision != appliedAnnotationRevision else { return }
            appliedAnnotationRevision = revision
            let marks: [[String: Any]] = (parent.reader.preannotations?.annotations ?? []).map {
                ["id": $0.id, "location": $0.unit.location, "start": $0.annotation.start,
                 "length": $0.annotation.length, "quote": $0.annotation.quote]
            }
            Task { _ = try? await web.callAsyncJavaScript("window.readerAnnotationMarks(marks)", arguments: ["marks": marks], in: nil, contentWorld: .page) }
        }
        func theme(_ web: WKWebView) -> [String: String] {
            let dark = parent.scheme == .dark
            let colors = parent.appearance.colors(dark: dark, softerInk: parent.language == "Chinese" || parent.language == "Japanese")
            if let rgb = UInt32(colors.paper.dropFirst(), radix: 16) {
                web.backgroundColor = UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                                              green: CGFloat((rgb >> 8) & 255) / 255,
                                              blue: CGFloat(rgb & 255) / 255, alpha: 1)
            }
            let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: parent.fontSize, compatibleWith: web.traitCollection)
            // The paper runs edge to edge, so the prose keeps its own top and
            // bottom margins clear of the controls and address bar.
            let safeTop = web.window?.safeAreaInsets.top ?? 0
            let safeBottom = (web.window?.safeAreaInsets.bottom ?? 0) + parent.bottomChromeHeight
            var theme = LeximoryPalette.ebookAnnotationTheme(dark: dark)
            theme.merge([
                "paper": colors.paper, "ink": colors.ink, "mode": dark ? "dark" : "light",
                "size": String(Double(size)), "leading": String(parent.lineHeight), "weight": "400",
                "writing": parent.language == "Japanese" ? "vertical-rl" : "horizontal-tb",
                "top": String(Double(safeTop) + 52), "bottom": String(Double(safeBottom) + 12),
                "highlightOpacity": String(Double(EbookHighlightColor.opacity(dark: dark)))
            ]) { _, value in value }
            return theme
        }
        private func embeddedFonts() -> [String: String] {
            guard parent.language != "Japanese" else { return [:] }
            func fontURL(_ name: String, _ ext: String) -> String? {
                guard let url = Bundle.main.url(forResource: name, withExtension: ext),
                      let data = try? Data(contentsOf: url) else { return nil }
                return "data:font/\(ext);base64," + data.base64EncodedString()
            }
            if parent.language == "Chinese" {
                return [
                    "regular": fontURL("ChillDuanHeiSongRegular", "otf") ?? "",
                    "bold": fontURL("ChillDuanHeiSongBold", "otf") ?? ""
                ]
            }
            return [
                "regular": fontURL("EBGaramond", "ttf") ?? "",
                "italic": fontURL("EBGaramond-Italic", "ttf") ?? "",
                "displayRange": "U+0000-024F,U+1E00-1EFF,U+2000-206F"
            ]
        }
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            let fonts = embeddedFonts()
            let bookmarks = parent.reader.bookmarks.map { ["id":String($0.id), "location": $0.location ?? "", "quote": $0.quote, "color": $0.color.rawValue] }
            let theme = theme(web)
            appliedTheme = theme
            Task { do {
            _ = try await web.callAsyncJavaScript("await window.openBook(bytes, location, fonts, theme, bookmarks)", arguments: [
                "bytes": parent.data.base64EncodedString(), "location": parent.reader.location ?? "",
                "fonts": fonts,
                "theme": theme, "bookmarks": bookmarks
            ], in: nil, contentWorld: .page)
            } catch { parent.reader.loadFailure = String(localized: "电子书未能加载，请重试。") } }

        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
               TextBrowserModel.address(url.absoluteString) != nil, let workspace = parent.workspace {
                workspace.openURL(url)
                return .cancel
            }
            let scheme = navigationAction.request.url?.scheme
            return ["file", "blob", "about", "data"].contains(scheme ?? "") ? .allow : .cancel
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
            switch kind {
            case "diagnostic":
                #if DEBUG
                NSLog("EPUB bridge: %@", body["message"] as? String ?? "")
                #endif
            case "pageTap":
                guard let side = body["side"] as? String, side == "left" || side == "right" else { return }
                if parent.reader.annotationSelection != nil { parent.reader.annotationSelection = nil; return }
                pageTurn?.requestTurn(advancing: (side == "right") != parent.reader.rightToLeft)
            case "layout":
                if let x = body["x"] as? Double, let y = body["y"] as? Double,
                   let width = body["width"] as? Double, let height = body["height"] as? Double {
                    let bounds = CGRect(x: x, y: y, width: width, height: height)
                    if let previous = parent.reader.pageBounds, previous != bounds {
                        (web as? LearningWebView)?.dismissHighlightMenu()
                        pageTurn?.invalidateSnapshot()
                    }
                    parent.reader.pageBounds = bounds
                }
            case "ready":
                parent.reader.ready = true
                web?.becomeFirstResponder()
                pageTurn?.prepare()
                requestAnnotations()
            case "annotationTapped":
                guard let id = body["id"] as? String,
                      let prepared = parent.reader.preannotations?.annotations.first(where: { $0.id == id }),
                      let anchor = body["rect"] as? [String: Double], let web else { return }
                let rect = web.convert(CGRect(x: anchor["x"] ?? 0, y: anchor["y"] ?? 0, width: anchor["width"] ?? 1, height: anchor["height"] ?? 1), to: nil)
                (web as? LearningWebView)?.dismissHighlightMenu()
                parent.reader.toggleAnnotation(prepared, rect: rect)
            case "failed": parent.reader.loadFailure = String(localized: "电子书未能加载，请重试。")
            case "contents":
                parent.reader.chapters = (body["items"] as? [[String: Any]] ?? []).compactMap { item in
                    guard let title = item["title"] as? String, let href = item["href"] as? String else { return nil }
                    return EbookChapter(title: title, location: href, depth: item["depth"] as? Int ?? 0)
                }
            case "selected":
                guard let quote = body["quote"] as? String, let context = body["context"] as? String,
                      let offset = body["offset"] as? Int, let anchor = body["rect"] as? [String: Double],
                      let web = web as? LearningWebView else { return }
                let rect = web.convert(CGRect(x: anchor["x"] ?? 0, y: anchor["y"] ?? 0,
                    width: anchor["width"] ?? 0, height: anchor["height"] ?? 0), to: nil)
                let selection = EbookSelection(quote: quote, context: context, offset: offset, location: body["location"] as? String,
                                               rect: rect)
                web.updateSelectionMenu(selection)
            case "highlightTapped":
                guard let value = body["bookmarkID"] as? String, let id = Int(value),
                      let bookmark = parent.reader.bookmarks.first(where: { $0.id == id }),
                      let anchor = body["rect"] as? [String: Double], let web = web as? LearningWebView else { return }
                let rect = web.convert(CGRect(x: anchor["x"] ?? 0, y: anchor["y"] ?? 0,
                    width: anchor["width"] ?? 1, height: anchor["height"] ?? 1), to: nil)
                let selection = EbookSelection(quote: bookmark.quote, context: body["context"] as? String ?? bookmark.quote,
                    offset: body["offset"] as? Int ?? 0, location: bookmark.location, bookmarkID: id, rect: rect)
                web.presentHighlightMenu(selection: selection)
            case "selectionCleared":
                if parent.reader.menuSelection == parent.reader.selection { parent.reader.menuSelection = nil }
                parent.reader.selection = nil
                (web as? LearningWebView)?.dismissSelectionMenu()
            case "location":
                let reader = parent.reader
                if let resumeLocation = body["resumeLocation"] as? String, resumeLocation != reader.resumeLocation {
                    reader.resumeLocation = resumeLocation
                    if reader.ready && (!reader.readOnly || reader.offline) {
                        reader.positionSaver?.schedule(resumeLocation)
                    }
                }
                let moved = parent.reader.location != body["location"] as? String
                parent.reader.location = body["location"] as? String
                parent.reader.chapterPage = body["page"] as? Int ?? 1
                parent.reader.chapterPages = body["pages"] as? Int ?? 0
                parent.reader.chapter = body["chapter"] as? String
                appliedAnnotationRevision = -1
                requestAnnotations()
                parent.reader.atStart = body["atStart"] as? Bool ?? false
                parent.reader.atEnd = body["atEnd"] as? Bool ?? false
                if moved { (web as? LearningWebView)?.scribble?.pageMoved() }
                pageTurn?.pageArrived()
            default: break
            }
        }
    }
}

struct NativePDFReader: View {
    let data: Data
    let reader: EbookReaderState
    let command: (id: UUID, action: String, value: String?)?
    var notes: PDFNotesModel? = nil
    var notesRevision = 0
    var drawingEnabled = false
    var annotationRevision = 0
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        PDFReaderView(data: data, reader: reader, command: command, notes: notes,
            notesRevision: notesRevision, drawingEnabled: drawingEnabled, annotationRevision: annotationRevision)
            .overlay {
                Color.white.opacity(colorScheme == .dark ? 1 : 0)
                    .blendMode(.difference)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .compositingGroup()
            .hueRotation(.degrees(colorScheme == .dark ? 180 : 0))
    }
}

struct PDFReaderView: UIViewRepresentable {
    let data: Data
    let reader: EbookReaderState
    let command: (id: UUID, action: String, value: String?)?
    var notes: PDFNotesModel? = nil
    var notesRevision = 0
    var drawingEnabled = false
    var annotationRevision = 0
    func makeCoordinator() -> Coordinator { Coordinator(reader: reader) }
    func makeUIView(context: Context) -> PDFView {
        let view = LearningPDFView()
        view.reader = reader
        reader.annotationView = view
        reader.requestPreannotations = { [weak coordinator = context.coordinator] in coordinator?.requestAnnotations() }
        view.isFindInteractionEnabled = true
        context.coordinator.gestures.install(on: view, centerTap: true)
        #if !targetEnvironment(macCatalyst)
        let scribble = PDFScribbleLookup(pdf: view, reader: reader)
        scribble.willBegin = { [weak coordinator = context.coordinator] in coordinator?.gestures.cancelTracking() }
        view.scribble = scribble
        reader.endLookup = { [weak scribble] in scribble?.endLookup() }
        #endif
        view.backgroundColor = .white
        view.autoScales = true; view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true; view.pageBreakMargins = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0); view.pageShadowsEnabled = false
        view.usePageViewController(false)
        if let notes {
            let overlays = PDFDrawingOverlays(model: notes, pdf: view)
            context.coordinator.drawingOverlays = overlays
            view.pageOverlayViewProvider = overlays
        }
        guard let document = PDFDocument(data: data), document.pageCount > 0 else {
            Task { reader.loadFailure = String(localized: "电子书未能加载，请重试。") }
            return view
        }
        view.document = document
        Task { @MainActor in
            reader.canFind = await Task.detached(priority: .utility) { [data] in
                guard let searchableDocument = PDFDocument(data: data) else { return false }
                return (0..<searchableDocument.pageCount).contains { index in
                    guard let text = searchableDocument.page(at: index)?.string else { return false }
                    return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }.value
        }
        reader.totalPages = document.pageCount
        view.initialPageNumber = Int(reader.location ?? "")
        view.initialSpot = reader.pdfOpeningSpot
        if let outline = reader.pdfOutline { outline.attach(document, reader: reader) }
        else { reader.chapters = PDFOutlineModel.chapters(document) }
        reader.findInteraction = view.findInteraction
        reader.dismissSelection = { [weak view] in view?.dismissSelection() }
        reader.prepareForFind = { [weak view, weak coordinator = context.coordinator] in
            view?.dismissSelection()
            await coordinator?.drawingOverlays?.finishDrawing()
        }
        context.coordinator.observe(view)
        view.onInitialLayout = {
            Task { reader.ready = true; context.coordinator.pageChanged() }
        }
        view.onReadingPageChanged = { [weak coordinator = context.coordinator] in coordinator?.pageChanged() }
        view.onReadingSpotSettled = { [weak reader] spot in reader?.pdfReadingSpot = spot }
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.drawingOverlays?.update()
        context.coordinator.updateBookmarks(in: view)
        context.coordinator.updateAnnotations(in: view)
        if let command, command.id != context.coordinator.commandID {
            context.coordinator.commandID = command.id
            switch command.action {
            case "next": view.goToNextPage(nil)
            case "previous": view.goToPreviousPage(nil)
            case "display": if let index = Int(command.value ?? ""), let page = view.document?.page(at: index - 1) { view.go(to: page) }
            default: break
            }
        }
    }
    static func dismantleUIView(_ uiView: PDFView, coordinator: Coordinator) {
        coordinator.drawingOverlays?.tearDown()
        (uiView as? LearningPDFView)?.scribble?.tearDown()
        coordinator.removeUnderlines()
        (uiView as? LearningPDFView)?.onAnnotationLayout = nil
        uiView.pageOverlayViewProvider = nil
    }
    @MainActor final class Coordinator: NSObject {
        let reader: EbookReaderState
        var commandID: UUID?
        var drawingOverlays: PDFDrawingOverlays?
        private var appliedBookmarks: [EbookBookmark] = []
        private var bookmarkAnnotations: [(PDFPage, PDFAnnotation)] = []
        private var annotationRevision = -1
        private var annotationStrokes: [(PDFPage, EbookPDFPreannotation)] = []
        private var annotationPages: [Int: [EbookAnnotationUnit]] = [:]
        func requestAnnotations() {
            guard reader.ready, reader.preannotations?.enabled == true, let document = view?.document,
                  let page = view?.currentPage else { return }
            let current = document.index(for: page)
            var pages: [[EbookAnnotationUnit]] = []
            for index in [current, current + 1, current - 1] where index >= 0 && index < document.pageCount {
                if annotationPages[index] == nil {
                    annotationPages[index] = EbookAnnotationUnit.pdfPage(index + 1, text: document.page(at: index)?.string ?? "")
                }
                pages.append(annotationPages[index] ?? [])
            }
            let units = (0..<(pages.map(\.count).max() ?? 0)).flatMap { offset in pages.compactMap { $0.indices.contains(offset) ? $0[offset] : nil } }
            reader.receiveAnnotationUnits(units, origin: reader.location)
        }
        func updateAnnotations(in view: PDFView) {
            let revision = reader.preannotations?.revision ?? 0
            guard revision != annotationRevision, let document = view.document else { return }
            annotationRevision = revision
            let prepared = reader.preannotations?.annotations ?? []
            let ids = Set(prepared.map(\.id))
            annotationStrokes.removeAll { page, stroke in
                if !ids.contains(stroke.prepared.id) { stroke.removeUnderline(); page.removeAnnotation(stroke); return true }
                return false
            }
            let drawn = Set(annotationStrokes.map { $0.1.prepared.id })
            for item in prepared where !drawn.contains(item.id) {
                let components = item.unit.location.split(separator: ":")
                guard components.count == 3, components[0] == "pdf", let number = Int(components[1]), let offset = Int(components[2]),
                      let page = document.page(at: number - 1), let text = page.string else { continue }
                let source = text as NSString
                let range = NSRange(location: offset + item.annotation.start, length: item.annotation.length)
                guard range.location >= 0, NSMaxRange(range) <= source.length,
                      source.substring(with: range) == item.annotation.quote, let selection = page.selection(for: range) else { continue }
                for segment in PDFTextLayout(page: page, text: source).segments(for: selection) {
                    let stroke = EbookPDFPreannotation(bounds: segment.bounds, prepared: item, vertical: segment.vertical)
                    page.addAnnotation(stroke); annotationStrokes.append((page, stroke))
                    stroke.reveal(in: view, page: page)
                }
            }
        }
        func updateBookmarks(in view: PDFView, force: Bool = false) {
            let menuChanged = reader.bookmarks != appliedBookmarks
            if menuChanged {
                (view as? LearningPDFView)?.refreshHighlightMenu()
            }
            guard force || reader.bookmarks != appliedBookmarks, let document = view.document else { return }
            appliedBookmarks = reader.bookmarks
            for (page, annotation) in bookmarkAnnotations { page.removeAnnotation(annotation) }
            bookmarkAnnotations.removeAll()
            for bookmark in reader.bookmarks.reversed() {
                guard let number = Int(bookmark.location ?? ""), let target = document.page(at: number - 1),
                      let text = target.string, let range = text.range(of: bookmark.quote),
                      let selection = target.selection(for: NSRange(range, in: text)) else { continue }
                for line in selection.selectionsByLine() {
                    for page in line.pages {
                        let covering = bookmarkAnnotations.compactMap { entry in
                            entry.0 === page ? entry.1.bounds : nil
                        }
                        let annotation = EbookPDFHighlight(bounds: line.bounds(for: page), bookmarkID: bookmark.id, color: bookmark.color, excluding: covering,
                                                          dark: view.traitCollection.userInterfaceStyle == .dark)
                        bookmarkAnnotations.append((page, annotation))
                    }
                }
            }
            bookmarkAnnotations.reverse()
            for (page, annotation) in bookmarkAnnotations { page.addAnnotation(annotation) }
            reader.highlightOrder = PDFHighlightOrder.entries(reader.bookmarks, in: document)
        }
        weak var view: PDFView?
        let gestures: EbookGestures
        init(reader: EbookReaderState) { self.reader = reader; gestures = EbookGestures(reader: reader) }
        func observe(_ view: PDFView) {
            self.view = view
            view.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (view: PDFView, _) in
                self?.updateBookmarks(in: view, force: true)
                self?.updateUnderlines()
            }
            (view as? LearningPDFView)?.onAnnotationLayout = { [weak self] in self?.updateUnderlines() }
            NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: view)
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: view)
            NotificationCenter.default.addObserver(self, selector: #selector(updateUnderlines), name: .PDFViewScaleChanged, object: view)
        }
        @objc func updateUnderlines() {
            guard let view else { return }
            for (page, stroke) in annotationStrokes { stroke.updateUnderline(in: view, page: page) }
        }
        func removeUnderlines() {
            for (page, stroke) in annotationStrokes { stroke.removeUnderline(); page.removeAnnotation(stroke) }
            annotationStrokes.removeAll()
        }
        @objc func pageChanged() {
            drawingOverlays?.schedulePresentationUpdate()
            updateUnderlines()
            // While the view is relaid out, or the app is in the background (where the
            // app switcher relays it out for snapshots), the page shown is not one the
            // reader chose. The page is reported once layout settles.
            guard reader.ready, let view, let document = view.document, let current = view.currentPage,
                  (view as? LearningPDFView)?.holdingPosition != true,
                  view.window?.windowScene?.activationState != .background else { return }
            // The reading page is the one in the middle of the view, the text a resize keeps in place.
            let index = (view as? LearningPDFView)?.readingPageIndex ?? document.index(for: current)
            guard let page = document.page(at: index) else { return }
            reader.location = String(index + 1); reader.chapter = page.label ?? String(index + 1)
            reader.atStart = index == 0; reader.atEnd = index == document.pageCount - 1
            requestAnnotations()
        }
        @objc func selectionChanged() {
            guard let view, let current = view.currentSelection, let selection = EbookSelection.pdf(current, in: view) else {
                reader.selection = nil; return
            }
            reader.selection = selection
            reader.menuSelection = selection
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }
}

/// Five fixed choices drawn as pictures, not numbers: the middle one is the
/// default and the row never moves. Values saved before the picker existed
/// select their nearest choice until the reader picks another.
private struct EbookStepPicker: View {
    enum Kind { case size(String), leading }
    let title: String
    let kind: Kind
    @Binding var value: Double
    let options: [Double]

    private var selection: Int {
        options.indices.min { abs(options[$0] - value) < abs(options[$1] - value) } ?? options.count / 2
    }
    private var names: [String] {
        switch kind {
        case .size: [String(localized: "最小"), String(localized: "较小"), String(localized: "默认"), String(localized: "较大"), String(localized: "最大")]
        case .leading: [String(localized: "最紧"), String(localized: "较紧"), String(localized: "默认"), String(localized: "较松"), String(localized: "最松")]
        }
    }

    var body: some View {
        Picker(title, selection: Binding(get: { selection }, set: { value = options[$0] })) {
            ForEach(options.indices, id: \.self) { index in
                Image(uiImage: Self.glyph(kind, index)).accessibilityLabel(names[index]).tag(index)
            }
        }.pickerStyle(.segmented).accessibilityLabel(title)
    }

    private static func glyph(_ kind: Kind, _ index: Int) -> UIImage {
        let step = CGFloat(index)
        switch kind {
        case .size(let letter):
            let font = UIFont(name: "Georgia", size: 11 + step * 2.5) ?? .systemFont(ofSize: 11 + step * 2.5)
            let text = NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: UIColor.black])
            let size = text.size()
            return UIGraphicsImageRenderer(size: CGSize(width: ceil(size.width), height: ceil(size.height))).image { _ in
                text.draw(at: .zero)
            }.withRenderingMode(.alwaysTemplate)
        case .leading:
            let line: CGFloat = 1.5, gap = 1.5 + step * 1.5
            let size = CGSize(width: 18, height: line * 3 + gap * 2)
            return UIGraphicsImageRenderer(size: size).image { context in
                UIColor.black.setFill()
                for row in 0..<3 { context.fill(CGRect(x: 0, y: CGFloat(row) * (line + gap), width: row == 2 ? 12 : 18, height: line)) }
            }.withRenderingMode(.alwaysTemplate)
        }
    }
}

/// The reader's page position: the whole book's pages for a PDF, the chapter's for an EPUB. It is sized
/// for the widest position in the book, so it holds still while paging. Callers set the font.
struct EbookPagePosition: View {
    let reader: EbookReaderState
    let title: String
    let color: Color

    var body: some View {
        ZStack {
            Text("\(total)\u{2009}/\u{2009}\(total)").hidden().accessibilityHidden(true)
            position.foregroundStyle(color)
                .accessibilityIdentifier("ebook-page-position")
                .accessibilityLabel("阅读位置")
                .accessibilityValue(reader.totalPages > 0
                    ? "第\(reader.location ?? "1")页，共\(reader.totalPages)页"
                    : "\(reader.chapter ?? title)，章节第\(reader.chapterPage)页，共\(reader.chapterPages)页")
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
    }
    private var total: Int { reader.totalPages > 0 ? reader.totalPages : reader.chapterPages }
    /// Both numbers in full ink; only the slash recedes, so the separator never reads as part of either number.
    private var position: Text {
        let current = reader.totalPages > 0 ? reader.location ?? "1" : "\(reader.chapterPage)"
        guard total > 0 else { return Text(current) }
        let slash = Text("\u{2009}/\u{2009}").foregroundStyle(color.opacity(0.35))
        return Text("\(Text(current))\(slash)\(Text("\(total)"))")
    }
}
