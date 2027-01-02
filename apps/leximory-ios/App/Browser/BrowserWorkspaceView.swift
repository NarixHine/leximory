import SwiftUI
import UIKit.UIGestureRecognizerSubclass
import UniformTypeIdentifiers
import WebKit
import LeximoryCore

struct BrowserWorkspaceView: View {
    @ScaledMetric(relativeTo: .subheadline) private var addressTextSize = LeximoryTypography.addressSize
    let client: MobileClient
    let playback: PlaybackController
    var session: AccountSession?
    var guest: GuestSession?
    @Binding var pendingText: TextID?
    @Binding var pendingHome: Bool
    @Binding var pendingWebPage: URL?
    let incomingEbooks: IncomingEbookInbox?
    @State private var workspace: BrowserWorkspaceModel
    @State private var wallpapers: HomeWallpaperStore
    @State private var address = ""
    @State private var addressQuery = ""
    @AppStorage("browser.searchEngine") private var searchEngine = BrowserSearchEngine.regionalDefault
    @State private var editingAddress = false
    @State private var addressEditor = BrowserAddressEditor()
    @State private var choosingFile = false
    @State private var readingFile = false
    @State private var importRequest: BrowserImportRequest?
    @State private var importedText: (CatalogText, Bool)?
    @State private var extracting = false
    @State private var clipboardNotice: UUID?
    @State private var finding = false
    @State private var findRequest: UUID?
    @State private var findInteraction: UIFindInteraction?
    @State private var findDismissal: BrowserFindDismissal?
    @State private var editingText: CatalogText?
    @State private var editingPin: BrowserHomePin?
    @State private var activitySheet = false
    #if DEBUG && targetEnvironment(simulator)
    @State private var fixtureSettings = false
    @State private var fixtureSettingsSession: AccountSession?
    #endif
    @State private var externalURL: URL?
    @State private var chromeHeight: CGFloat = 64
    /// Reading collapses the bar into a compact address pill, as Safari does; see `collapsesChrome`.
    @State private var chromeMinimized = false
    @State private var showingTabs = false
    /// Home shows beneath the tab overview while its last tab can be lifted away.
    @State private var revealingHome = false
    @State private var homeFocus = HomeRevealFocus()
    /// The screen without its bar, taken as the overview opens so the page shrinks from what was there.
    @State private var tabsScreen: UIImage?
    @State private var capturingTabs = false
    @State private var window = WindowReference()
    /// The webpage tab on screen, so leaving it can record how it looked for the tab overview.
    @State private var shownWebTab: String?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var completionNotice = false
    @Environment(\.nativeSync) private var sync
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Namespace private var chromeNamespace

    init(client: MobileClient, namespace: String, playback: PlaybackController, session: AccountSession? = nil, guest: GuestSession? = nil, pendingText: Binding<TextID?>, pendingHome: Binding<Bool> = .constant(false), pendingWebPage: Binding<URL?> = .constant(nil), incomingEbooks: IncomingEbookInbox? = nil, initialWorkspace: BrowserWorkspaceModel? = nil) {
        self.client = client; self.playback = playback; self.session = session; self.guest = guest; _pendingText = pendingText; _pendingHome = pendingHome
        _pendingWebPage = pendingWebPage
        self.incomingEbooks = incomingEbooks
        _workspace = State(initialValue: initialWorkspace ?? BrowserWorkspaceModel(client: client, namespace: namespace, localOnly: guest != nil))
        _wallpapers = State(initialValue: HomeWallpaperStore(namespace: namespace))
    }
    private var webBookmarkID: String? { if case .web(let page) = workspace.current.resource { page.bookmarkID } else { nil } }
    private var incomingFileID: UUID? {
        guard importRequest == nil, !choosingFile, !readingFile, editingText == nil, editingPin == nil,
              !activitySheet, externalURL == nil, workspace.error == nil,
              session?.entry == nil, session?.deletion.presented != true, session?.settingsPresented != true else { return nil }
        return incomingEbooks?.nextID
    }
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86) }
    private var pinIconTaskID: [String] {
        var values: [String] = [scenePhase == .active ? "active" : "inactive", sync?.online == false ? "offline" : "online"]
        for pin in workspace.homePins {
            values.append(pin.id.uuidString + (pin.iconURL?.absoluteString ?? ""))
        }
        return values
    }
    private var workspaceNavigation: some View {
        NavigationStack {
            GeometryReader { geometry in
                HomeWallpaperSurface(wallpaper: showsHome ? wallpapers[HomeWallpaperAppearance(colorScheme)] : nil,
                    usesSystemBackground: showsHome && wallpapers.choice(for: HomeWallpaperAppearance(colorScheme)) == .solid) {
                    ZStack {
                        TextBrowserScreen(client: client, bookmarkID: webBookmarkID, browser: workspace.browser)
                            .environment(\.openURL, openURL)
                            .id(ObjectIdentifier(workspace.browser))
                            .opacity(workspace.current.isWeb && !revealingHome ? 1 : 0)
                            .blur(radius: editingAddress ? 3 : 0)
                            .allowsHitTesting(workspace.current.isWeb && !editingAddress)
                            .accessibilityHidden(!workspace.current.isWeb)
                        retainedResources.blur(radius: editingAddress ? 3 : 0).allowsHitTesting(!editingAddress)
                            .opacity(revealingHome ? 0 : 1)
                        if editingAddress {
                            Color.black.opacity(0.18).ignoresSafeArea().onTapGesture { finishEditing() }
                        }
                        if editingAddress || showsHome {
                            BrowserHomeView(pins: workspace.homePins, pinImages: workspace.pinImages,
                                openPin: { pin in Task { await workspace.openPin(pin) } },
                                editPin: { editingPin = $0 }, deletePin: workspace.deletePin,
                                hiddenRecentTextIDs: workspace.hiddenHomeRecents.textIDs,
                                hiddenRecentWebURLs: workspace.hiddenHomeRecents.webpageURLs,
                                hideRecentText: workspace.hideRecentText, hideRecentWebpage: workspace.hideRecentWebpage,
                                compact: editingAddress, recent: workspace.recentTexts, recentImages: workspace.recentImages, libraryName: workspace.recentLibraryName,
                                browse: beginEditing, paste: openClipboard, recentWebpages: workspace.recentWebpages, openWebpage: { finishEditing(); workspace.openURL($0.url, bookmarkID: $0.bookmarkID) }, bookmarks: { finishEditing(); workspace.visit(.bookmarks) },
                                ebook: { finishEditing(); choosingFile = true }, review: { finishEditing(); workspace.visit(.review) },
                                activityAccount: session?.state.accountID.map { (client.webURL, $0) },
                                addressQuery: addressQuery, addressMatches: { workspace.addressMatches($0, limit: $1) },
                                openAddressMatch: { match in finishEditing(); Task { await workspace.openAddressMatch(match) } },
                                resume: { text in finishEditing(); Task { await workspace.open(text) } })
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                                .padding(.bottom, editingAddress ? chromeHeight + 12 : 0)
                        }
                        if workspace.opening { ReadingLoadingIndicator(String(localized: "正在打开"), background: LeximoryPalette.paper) }
                        else if extracting { ProgressView().padding(20).glassEffect(.regular, in: .circle).accessibilityLabel(workspace.browser.isPDF ? String(localized: "正在打开") : String(localized: "正在提取正文")) }
                    }
                }
                // Beneath the tab overview, Home is its desk: soft, sharpening as it is uncovered.
                .modifier(HomeRevealBlur(focus: homeFocus, active: revealingHome))
                .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { gesture in
                    guard !editingAddress, abs(gesture.translation.width) > abs(gesture.translation.height) * 1.5 else { return }
                    if gesture.startLocation.x < 20, gesture.translation.width > 60 {
                        guard workspace.canSwipe(-1) else { return }
                        if workspace.browser.canGoBack { return }
                        workspace.go(-1)
                    } else if gesture.startLocation.x > geometry.size.width - 20, gesture.translation.width < -60 {
                        guard workspace.canSwipe(1) else { return }
                        if workspace.browser.canGoForward { return }
                        workspace.go(1)
                    }
                })
            }
            .ignoresSafeArea(keepsReadingViewport || (workspace.current.isReviewLawn && !editingAddress) ? .keyboard : [], edges: .bottom)
            .background(LeximoryPalette.paper)
            .overlay(alignment: .top) {
                ZStack {
                    if completionNotice || clipboardNotice != nil {
                        Label(clipboardNotice != nil ? String(localized: "不是有效网页链接") : String(localized: "预注释已完成"), systemImage: clipboardNotice != nil ? "link" : "sparkles")
                            .interfaceFont(.subheadline).padding(.horizontal, 18).padding(.vertical, 12)
                            .glassEffect(.regular, in: .capsule).padding(.top, 16)
                            .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.94)))
                            .allowsHitTesting(false).accessibilityAddTraits(.updatesFrequently)
                    }
                }
                .animation(motion, value: completionNotice)
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
        }
    }
    private var workspacePresentation: some View {
        workspaceNavigation
        .ignoresSafeArea(keepsReadingViewport ? .keyboard : [], edges: .bottom)
        .overlay(alignment: .bottom) {
                controls.padding(.horizontal, BrowserWorkspaceMeasure.horizontalInset)
                    .padding(.bottom, minimized ? BrowserChromeMetrics.compactBottom : BrowserChromeMetrics.fullBottom)
                    .opacity(finding || showingTabs || capturingTabs ? 0 : 1).allowsHitTesting(!finding && !showingTabs)
                    .offset(y: showingTabs && !reduceMotion ? 10 : 0)
                    .accessibilityHidden(finding || showingTabs)
                    // Content keeps the full bar's clearance while it is collapsed, so pages, ebook
                    // pagination and floating reader controls never reflow as the bar steps aside.
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !minimized { chromeHeight = $0 } }
            }
        .overlay {
            if showingTabs {
                // The overview zooms its own cards; arriving and leaving only fade the live page beneath.
                BrowserTabOverview(workspace: workspace, screen: tabsScreen,
                                   wallpaper: wallpapers[HomeWallpaperAppearance(colorScheme)],
                                   dismiss: hideTabs, newTab: openNewTab, revealHome: { revealingHome = $0 }, homeFocus: homeFocus)
                    // The overview finishes its own exit; it leaves no fade behind.
                    .transition(.identity)
            }
        }
        .background {
            BrowserChromeScrollObserver(enabled: collapsesChrome && !showingTabs) { intent in setChromeMinimized(intent == .collapse) }
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .background { tabShortcuts }
        .background { WindowReader(reference: window).allowsHitTesting(false).accessibilityHidden(true) }
        .environment(\.browserWorkspace, workspace)
        .environment(\.browserChromeHeight, chromeHeight)
        .environment(\.openURL, OpenURLAction { url in
            guard TextBrowserModel.address(url.absoluteString) != nil else { externalURL = url; return .handled }
            finishEditing(); workspace.openURL(url)
            return .handled
        })
        .sheet(item: $editingText) { text in
            TextManagementSheet(text: text, workspace: workspace, playback: playback)
        }
        .sheet(item: $importRequest, onDismiss: {
            if let (text, annotating) = importedText { importedText = nil; Task { await workspace.imported(text, annotating: annotating) } }
        }) { request in
            BrowserImportSheet(request: request, workspace: workspace) { text, annotating in importedText = (text, annotating) }
        }
        .sheet(item: $editingPin) { pin in
            BrowserPinEditor(pin: pin) { workspace.savePin($0) }
        }
        .sheet(isPresented: $activitySheet) { BrowserAnnotationSheet(workspace: workspace) }
        .task { await wallpapers.load() }
        // 设定 is presented from the app root; it adjusts this workspace while it is on screen.
        .onAppear { session?.settingsWorkspace = settingsWorkspace }
        .onDisappear {
            if session?.settingsWorkspace?.owner == ObjectIdentifier(workspace) { session?.settingsWorkspace = nil }
        }
        #if DEBUG && targetEnvironment(simulator)
        .sheet(isPresented: $fixtureSettings) {
            if let fixtureSettingsSession { SettingsView(session: fixtureSettingsSession, workspace: settingsWorkspace) }
        }
        #endif
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.epub, .pdf]) { result in
            readingFile = true
            Task {
                defer { readingFile = false }
                do {
                    let file = try await BrowserEbookFile.read(result.get())
                    try openFile(file)
                }
                catch {
                    if (error as NSError).code == NSUserCancelledError { return }
                    workspace.error = .openFile(oversized: (error as? URLError)?.code == .dataLengthExceedsMaximum)
                }
            }
        }
        .alert(workspace.error?.title ?? String(localized: "操作未完成"), isPresented: Binding(get: { workspace.error != nil }, set: { if !$0 { workspace.error = nil } }), presenting: workspace.error) { failure in
            switch failure {
            case .openText(let text): Button("重试") { Task { await workspace.open(text) } }
            case .openArticle(let id): Button("重试") { pendingText = id }
            case .archiveFolder(let folder): Button("重试") { Task { await workspace.setArchived(folder) } }
            case .openFile, .guestEbookTooLarge: Button("重新选择") { choosingFile = true }
            case .savePDF(false): Button("重试") { Task { await extract() } }
            case .savePDF(true): EmptyView()
            }
            Button(failure.dismissal, role: .cancel) { }
        } message: { failure in Text(failure.message) }
        .modifier(ExternalLinkConfirmation(url: $externalURL))
    }
    private var workspaceCaching: some View {
        workspacePresentation
        .task(id: pinIconTaskID) {
            guard scenePhase == .active else { return }
            await workspace.cachePinIcons()
        }
        .task(id: recentArtworkTaskID) {
            guard scenePhase == .active else { return }
            await workspace.cacheRecentImages()
        }
        // Pins sync when the app becomes active, reconnects or changes a pin. Only unsent changes retry, with backoff.
        .task(id: "pins/\(scenePhase == .active)/\(sync?.online != false)/\(workspace.pinMutationRevision)") {
            guard scenePhase == .active, sync?.online != false else { return }
            for pause in [15, 30, 60, 120, 300] {
                if await workspace.syncPins() { return }
                do { try await Task.sleep(for: .seconds(pause)) } catch { return }
            }
            await workspace.syncPins()
        }
    }
    private var workspaceRequests: some View {
        workspaceCaching
        .task(id: incomingFileID) {
            guard incomingFileID != nil, let result = incomingEbooks?.takeNext() else { return }
            do { try openFile(result.get()) }
            catch { workspace.error = .openFile(oversized: (error as? URLError)?.code == .dataLengthExceedsMaximum) }
        }
        .task(id: sync?.revision) { await workspace.refresh(online: sync == nil) }
        .task(id: workspace.tabs.map(\.id) + ["\(sizeClass == .regular && verticalSizeClass != .compact)", "\(colorScheme)"]) {
            // Once the page has settled, so the overview opens as quickly the first time as every other.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            BrowserTabPreviews.prepare(workspace.tabs, wide: sizeClass == .regular && verticalSizeClass != .compact,
                                       printInk: colorScheme == .light)
        }
        .task(id: editingAddress ? workspace.addressSearchFolders.map(\.id) + [sync?.online == false ? "offline" : "online"] : []) {
            guard editingAddress else { return }
            await workspace.prepareAddressSearch(online: sync?.online != false)
        }
        // Annotation progress is checked only while an article is pending, on the schedule the workspace sets.
        .task(id: "annotations/\(scenePhase == .active)/\(sync?.online != false)/\(workspace.current.textID ?? "")/\(workspace.pendingActivityIDs)") {
            guard scenePhase == .active, sync?.online != false else { return }
            while !Task.isCancelled {
                await workspace.poll()
                guard let delay = workspace.nextPollDelay() else { return }
                do { try await Task.sleep(for: max(delay, .seconds(1))) } catch { return }
            }
        }
        .task(id: pendingText) {
            guard let id = pendingText else { return }
            if guest != nil { session?.entry = AccountEntryContext(purpose: .cloudLibrary); pendingText = nil; return }
            do {
                let document = try await client.documentDetails(textID: id.rawValue)
                guard !Task.isCancelled else { return }
                pendingText = nil
                await workspace.open(document.text)
            } catch { workspace.error = .openArticle(id); pendingText = nil }
        }
        .task(id: pendingHome) {
            guard pendingHome else { return }
            finishEditing()
            workspace.visit(.home)
            pendingHome = false
        }
        // Pages shared from other apps open here; a shared Leximory article opens natively for its owner.
        .task(id: pendingWebPage) {
            guard let page = pendingWebPage else { return }
            pendingWebPage = nil
            if guest == nil, let id = TextLink.textID(from: page, webURL: client.webURL) { pendingText = id; return }
            finishEditing()
            workspace.openURL(page)
        }
    }
    private func openFile(_ file: BrowserEbookFile) throws {
        finishEditing()
        if let guest {
            guard file.data.count <= EbookFileLimit.standardBytes else {
                workspace.error = .guestEbookTooLarge
                return
            }
            let input = try guest.openFile(file)
            workspace.recordDocument(input.document)
            workspace.visit(.document(input.document))
        } else { importRequest = BrowserImportRequest(source: .ebook(file)) }
    }
    private var workspaceFind: some View {
        workspaceRequests
        .task(id: findRequest) {
            guard let request = findRequest, let interaction = findInteraction else { return }
            // Let the menu finish dismissing before presenting UIKit's find controls.
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            if workspace.ebookReader?.format == "pdf", interaction === workspace.ebookReader?.findInteraction {
                await workspace.ebookReader?.prepareForFind?()
            }
            guard !Task.isCancelled, findRequest == request else { return }
            finding = true
            let dismissal = BrowserFindDismissal(interaction: interaction)
            findDismissal = dismissal
            defer { dismissal.stop(); if findRequest == request { findDismissal = nil } }
            interaction.presentFindNavigator(showingReplace: false)
            // UIKit does not publish navigator visibility changes. Observe only during this find session.
            repeat {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            } while interaction.isFindNavigatorVisible
            guard findRequest == request else { return }
            finding = false; findInteraction = nil
        }
    }
    var body: some View {
        workspaceFind
        .task(id: workspace.completionID) {
            guard workspace.completionID != nil else { return }
            completionNotice = true
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            completionNotice = false
        }

        .task(id: clipboardNotice) {
            guard let notice = clipboardNotice else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            if clipboardNotice == notice { withAnimation(motion) { clipboardNotice = nil } }
        }
        .sensoryFeedback(.success, trigger: workspace.completionID)
        .onChange(of: workspace.browser.title) { _, _ in workspace.refreshRecentWebpageTitle() }
        .onChange(of: workspace.canSwipe(-1) || workspace.canSwipe(1), initial: true) { _, enabled in
            workspace.browser.web.allowsBackForwardNavigationGestures = enabled
        }
        .onChange(of: workspace.browser.loading) { _, _ in workspace.refreshRecentWebpageTitle() }
        .onChange(of: visibleReaderID, initial: true) { _, id in
            workspace.captureLeavingReader = nil
            guard let id else { return }
            workspace.captureLeavingReader = { [weak workspace, weak window] leaving in
                guard leaving == id, let image = window?.readerSnapshot() else { return }
                workspace?.setSnapshot(image, for: id)
            }
        }
        .task(id: [visibleReaderID, colorScheme == .dark ? "dark" : "light", scenePhase == .active ? "active" : "inactive"]) {
            guard let id = visibleReaderID else { return }
            for _ in 0..<3 {
                do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
                guard !Task.isCancelled, id == visibleReaderID, scenePhase == .active else { return }
                if let image = window.readerSnapshot(), workspace.setSnapshot(image, for: id) { return }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .inactive, let id = visibleReaderID { workspace.captureLeavingReader?(id) }
            if phase == .background {
                workspace.rememberWebPosition()
                findInteraction?.dismissFindNavigator()
                findDismissal?.stop(); findDismissal = nil
                findRequest = nil; finding = false; findInteraction = nil
            }
        }
        .onChange(of: workspace.current.id) { _, _ in
            // The web view still shows the page being left until the next one commits.
            if let shownWebTab, shownWebTab != workspace.currentTabID || !workspace.current.isWeb { captureWebSnapshot(for: shownWebTab) }
            shownWebTab = workspace.current.isWeb ? workspace.currentTabID : nil
            chromeMinimized = false
            workspace.error = nil
            findDismissal?.stop(); findDismissal = nil
            workspace.browser.web.findInteraction?.dismissFindNavigator()
            findInteraction?.dismissFindNavigator()
            findRequest = nil; finding = false; findInteraction = nil
        }
        // A page that has settled records how it looks for the tab overview.
        .task(id: "\(workspace.browser.navigationID)/\(workspace.browser.loading)/\(workspace.currentTabID ?? "")/\(scenePhase == .active)") {
            guard scenePhase == .active, workspace.current.isWeb, !workspace.browser.loading else { return }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            captureWebSnapshot(for: workspace.currentTabID)
        }
        .onChange(of: workspace.browser.navigationID) {
            if case .savePDF = workspace.error { workspace.error = nil }
            if workspace.current.isWeb { setChromeMinimized(false) }
        }
        // Ebooks page rather than scroll: turning a page collapses the bar, and the reader's tools bring it back.
        .onChange(of: ebookChromeSignal) { previous, signal in
            guard let signal, previous?.reader == signal.reader else { return }
            if previous?.toolsVisible != signal.toolsVisible { setChromeMinimized(!signal.toolsVisible) }
            else if !signal.toolsVisible { setChromeMinimized(true) }
        }
    }
    private var ebookChromeSignal: EbookChromeSignal? {
        guard let reader = workspace.ebookReader, workspace.current.textID != nil,
              workspace.ebookTextID == workspace.current.textID else { return nil }
        return EbookChromeSignal(reader: ObjectIdentifier(reader), toolsVisible: reader.chromeVisible, pageTurns: reader.pageTurns)
    }
    /// Home and the review lawn are places to act rather than read, and VoiceOver users keep every control.
    /// iPhone and iPad collapse as Safari does on each; the Mac keeps a persistent toolbar like Safari there.
    private var collapsesChrome: Bool {
        !ProcessInfo.processInfo.isMacCatalystApp && !isHome && !editingAddress && !finding && !voiceOver && !workspace.current.isReviewLawn
    }
    private var minimized: Bool { chromeMinimized && collapsesChrome }
    private func setChromeMinimized(_ value: Bool) {
        guard chromeMinimized != value, !value || collapsesChrome else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.88)) { chromeMinimized = value }
    }
    private var recentArtworkTaskID: [String] {
        let state = [scenePhase == .active ? "active" : "inactive", sync?.online == false ? "offline" : "online"]
        let pages = workspace.recentWebpages.flatMap { page -> [String] in
            [page.url.absoluteString, page.iconURL?.absoluteString ?? "", page.previewImageURL?.absoluteString ?? ""]
        }
        return state + pages
    }
    private var keepsReadingViewport: Bool {
        !editingAddress && (workspace.current.isWeb ||
            (workspace.ebookReader != nil && workspace.current.textID == workspace.ebookTextID))
    }
    private func beginFind(_ interaction: UIFindInteraction?) {
        guard let interaction else { return }
        findInteraction = interaction
        findRequest = UUID()
    }
    private var isHome: Bool { if case .home = workspace.current.resource { true } else { false } }
    private var showsHome: Bool { isHome || revealingHome }
    /// Places in history and every open text keep their view, so returning to them is immediate.
    private var retainedEntries: [RetainedResource] {
        var ids = Set<String>()
        var retained: [RetainedResource] = []
        for resource in workspace.history.entries.map(\.resource) + workspace.tabs.filter({ !$0.needsDocumentLoad }).map(\.resource) {
            guard let key = RetainedResource.key(resource), ids.insert(key).inserted else { continue }
            let generation = if case .document(let document) = resource { workspace.readerGenerations[document.text.id] ?? 0 } else { 0 }
            retained.append(RetainedResource(id: "\(key)#\(generation)", key: key, resource: resource))
        }
        return retained
    }
    private func active(_ retained: RetainedResource) -> Bool {
        retained.key == RetainedResource.key(workspace.current.resource)
    }
    private var retainedResources: some View {
        ForEach(retainedEntries) { retained in
            resource(retained.resource).opacity(active(retained) ? 1 : 0).allowsHitTesting(active(retained))
                .accessibilityHidden(!active(retained)).environment(\.browserResourceActive, active(retained))
        }
    }
    @ViewBuilder private func resource(_ resource: BrowserResource) -> some View {
        switch resource {
        case .bookmarks:
            if guest != nil { GuestAccountPrompt(title: String(localized: "我的书签"), message: String(localized: "登录后查看你的文件夹和已保存内容。"), purpose: .cloudLibrary) }
            else { BrowserFoldersView(workspace: workspace, editText: { editingText = $0 }) }
        case .review:
            if guest != nil { GuestAccountPrompt(title: String(localized: "每日复习"), message: String(localized: "登录后复习你收藏的生词。"), purpose: .review) }
            else { ReviewTimelineView(client: client, progressOverrides: workspace.reviewProgress, open: workspace.openReview) }
        case .reviewSession(let model):
            ReviewSessionView(model: model, onProgress: { workspace.updateReview(model) })
        case .document(let document):
            if document.text.format == "ebook" {
                EbookScreen(article: document.text.preview, client: guest == nil ? client : nil,
                    language: document.library.preview.language, localInput: guest?.files[document.text.id])
            }
            else { ReaderScreen(article: document.text.preview, playback: playback, language: document.library.preview.language, client: client) }
        default: EmptyView()
        }
    }
    private var chromeGlass: Glass {
        if case .document(let document) = workspace.current.resource,
           document.text.format == "ebook", workspace.ebookReader?.format == "epub", !editingAddress {
            return .clear.interactive()
        }
        return .regular.interactive()
    }
    private var controls: some View {
        // More is split in two. Its glass face joins the container, so it morphs in and out of the address pill
        // exactly like its neighbours; the Menu itself is a clear target laid over that face from outside the
        // container, because a menu presented from inside it loses its lowest rows' taps to the bar's glass.
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                if editingAddress {
                    chromeButton(String(localized: "后退"), symbol: "chevron.left", action: finishEditing)
                } else if !minimized {
                    if workspace.history.canGoBack { chromeButton(String(localized: "后退"), symbol: "chevron.left") { workspace.go(-1) } }
                    if workspace.history.canGoForward { chromeButton(String(localized: "前进"), symbol: "chevron.right") { workspace.go(1) } }
                }
                addressControl.glassEffect(chromeGlass, in: .capsule)
                    .glassEffectID("workspace-address", in: chromeNamespace)
                if !editingAddress && !minimized {
                    if !isHome { chromeButton(String(localized: "首页"), symbol: "house") { workspace.visit(.home) } }
                    if workspace.current.isWeb {
                        Button { Task { await extract() } } label: {
                            Image(systemName: "bookmark.fill").font(.system(size: 17, weight: .medium))
                                .foregroundStyle(LinearGradient(colors: [
                                    Color(red: 188 / 255.0, green: 231 / 255.0, blue: 132 / 255.0),
                                    Color(red: 93 / 255.0, green: 211 / 255.0, blue: 158 / 255.0),
                                    Color(red: 52 / 255.0, green: 138 / 255.0, blue: 167 / 255.0)
                                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 48).contentShape(Circle()).glassEffect(chromeGlass, in: .circle)
                                .glassEffectID("browser-save", in: chromeNamespace)
                        }.buttonStyle(.plain).disabled(extracting || sync?.online == false || workspace.browser.loading || workspace.browser.error != nil)
                            .accessibilityLabel(workspace.browser.isPDF ? String(localized: "保存 PDF") : String(localized: "保存网页")).accessibilityIdentifier("browser-magic-save")
                    }
                    moreFace
                }
            }
        }
        .overlay(alignment: .trailing) {
            if !editingAddress && !minimized { more }
        }
        .frame(maxWidth: BrowserWorkspaceMeasure.maximumWidth).tint(.primary)
            .animation(motion, value: editingAddress)
    }
    private var addressControl: some View {
        HStack(spacing: 0) {
            if editingAddress {
                BrowserAddressField(address: address, editor: addressEditor, submit: submitAddress, search: { query in
                    finishEditing()
                    workspace.search(query, inCurrentTab: true)
                }, draftChanged: { addressQuery = $0 }, editingEnded: { editingAddress = false })
                    .frame(height: 48)
            } else {
                if showsTabsButton { tabsButton }
                // Collapsed, the first tap brings the controls back, as in Safari; the next one edits.
                // The button lies beneath the label so the page position stays its own element for VoiceOver.
                HStack(spacing: minimized ? 4 : 6) {
                    Group {
                        if case .document(let document) = workspace.current.resource { BrowserTextIcon(text: document.text) }
                        else if let id = webBookmarkID, let text = workspace.documents[id]?.text { BrowserTextIcon(text: text) }
                        else { Image(systemName: workspace.current.symbol) }
                    }.foregroundStyle(.secondary).scaleEffect(minimized ? 0.8 : 1).accessibilityHidden(true)
                    Text(LeximoryTypography.addressText(workspace.addressLabel, size: addressTextSize * (minimized ? 0.8 : 1)))
                        .lineLimit(1).truncationMode(.middle)
                        .contentTransition(.interpolate).accessibilityHidden(true)
                    if let reader = pageReader {
                        EbookPagePosition(reader: reader, title: workspace.addressLabel, color: .secondary)
                            .font(Font(LeximoryTypography.addressFace(addressTextSize * (minimized ? 0.8 : 1))))
                            .fixedSize().padding(.leading, minimized ? 2 : 4)
                            .transition(.opacity)
                    }
                }.allowsHitTesting(false)
                    .frame(maxWidth: minimized ? nil : .infinity, minHeight: minimized ? BrowserChromeMetrics.compactHeight : 48)
                    .padding(.leading, offersDarkMode && !showsTabsButton ? Self.accessoryWidth : 0)
                    .padding(.trailing, showsTabsButton && !offersDarkMode ? Self.accessoryWidth : 0)
                    .background {
                        Button { if minimized { setChromeMinimized(false) } else { beginEditing() } } label: {
                            Color.clear.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("地址").accessibilityIdentifier("browser-address")
                    }
                    .animation(motion, value: pageReader == nil)
                if offersDarkMode { darkModeSwitch }
            }
        }.addressFont().padding(.horizontal, minimized ? 14 : (showsTabsButton || offersDarkMode ? 0 : 12))
            .frame(maxWidth: minimized ? 260 : .infinity, minHeight: minimized ? BrowserChromeMetrics.compactHeight : 48)
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                guard !editingAddress else { return }
                // Swiping up on the address shows every tab, as in Safari.
                if value.translation.height < -40, abs(value.translation.height) > abs(value.translation.width) * 1.5 {
                    if !workspace.tabs.isEmpty { showTabs() }
                    return
                }
                guard abs(value.translation.width) > 60 else { return }
                let distance = value.translation.width > 0 ? -1 : 1
                guard workspace.canSwipe(distance) else { return }
                workspace.go(distance)
            })
    }
    /// The open ebook's reader once it knows its pages; its position joins the title in the address bar.
    private var pageReader: EbookReaderState? {
        guard case .document = workspace.current.resource, let reader = workspace.ebookReader, reader.ready,
              workspace.ebookTextID == workspace.current.textID,
              reader.totalPages > 0 || reader.chapterPages > 0 else { return nil }
        return reader
    }
    /// 网页深色模式 belongs to webpages, and shows only while the app is dark, where it takes effect.
    private var offersDarkMode: Bool { colorScheme == .dark && workspace.current.isWeb && !minimized && !editingAddress }
    private static let accessoryWidth: CGFloat = 44
    private var darkModeSwitch: some View {
        let browser = workspace.browser
        return Button { browser.setDarkMode(!browser.darkMode) } label: {
            Image(systemName: browser.darkMode ? "moon.fill" : "moon")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(browser.darkMode ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Self.accessoryWidth, height: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("网页深色模式")
            .accessibilityAddTraits(browser.darkMode ? [.isToggle, .isSelected] : .isToggle)
            .accessibilityIdentifier("browser-dark-mode")
    }
    private var more: some View {
        Menu {
            Section {
                if workspace.current.isWeb {
                    Button("在网页中查找", systemImage: "magnifyingglass") {
                        beginFind(workspace.browser.web.findInteraction)
                    }
                    if workspace.browser.recoveryURL != nil {
                        Button(workspace.browser.loading ? String(localized: "停止") : String(localized: "重新加载"), systemImage: workspace.browser.loading ? "xmark" : "arrow.clockwise") {
                            if workspace.browser.loading { workspace.browser.web.stopLoading() } else { workspace.browser.reload() }
                        }
                    }
                }
                if case .document(let document) = workspace.current.resource, document.library.owned && !document.library.shadow {
                    Button("编辑", systemImage: "pencil") { editingText = workspace.documents[document.text.id]?.text ?? document.text }
                        .disabled(sync?.online == false).accessibilityIdentifier("browser-edit-text")
                }
                if !workspace.current.isWeb, guest == nil, let pin = workspace.currentPin {
                    if let reader = workspace.ebookReader, workspace.ebookTextID == workspace.current.textID,
                       reader.format == "pdf", reader.canFind {
                        Button("在 PDF 中查找", systemImage: "magnifyingglass") { beginFind(reader.findInteraction) }
                    }
                    Button("固定到主页", systemImage: "pin") { editingPin = pin }
                }
            }
            Section {
                if workspace.current.isWeb, let pin = workspace.currentPin {
                    Button("固定到主页", systemImage: "pin") { editingPin = pin }
                }
                if workspace.current.isWeb, let url = workspace.browser.recoveryURL {
                    ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
                    Button("在 Safari 中打开", systemImage: "safari") { externalURL = url }
                }
                if case .document(let document) = workspace.current.resource, document.text.format == "ebook" {
                    if let reader = workspace.ebookReader, workspace.ebookTextID == document.text.id,
                       let file = reader.export(title: workspace.documents[document.text.id]?.text.title ?? document.text.title) {
                        ShareLink(item: file, preview: SharePreview(file.filename)) {
                            Label("导出电子书", systemImage: "square.and.arrow.up")
                        }.accessibilityIdentifier("browser-export-ebook")
                    } else {
                        Button("导出电子书", systemImage: "square.and.arrow.up") {}.disabled(true)
                    }
                }
            }
            Section {
                if guest == nil {
                    Button { activitySheet = true } label: {
                        Label { Text("文章注释队列") } icon: { annotationQueueIcon }
                    }
                    .accessibilityValue(annotationActivityValue)
                }
                // Preferences, the account and browsing data live in 设定, never among page actions.
                Button("设定", systemImage: "gear") {
                    finishEditing()
                    if let session { session.settingsPresented = true } else { openFixtureSettings() }
                }
                .accessibilityIdentifier("browser-settings")
            }
        } label: { moreLabel }
        .menuOrder(.fixed)
        .buttonStyle(.plain).accessibilityLabel("更多")
            .accessibilityIdentifier("browser-more")
            .accessibilityValue(annotationActivityValue)
    }
    private var settingsWorkspace: SettingsWorkspace {
        SettingsWorkspace(owner: ObjectIdentifier(workspace), wallpapers: wallpapers,
            webPage: { [workspace] in workspace.current.isWeb ? workspace.browser : nil },
            clearHistory: { [workspace] in workspace.clearHistory() })
    }
    private func openFixtureSettings() {
        #if DEBUG && targetEnvironment(simulator)
        // Workspace fixtures run without an account; they open 设定 as a guest would.
        if fixtureSettingsSession == nil {
            fixtureSettingsSession = AccountSession(configuration: AppConfiguration(apiURL: URL(string: "https://settings-fixture.invalid")!,
                supabaseURL: URL(string: "https://settings-fixture.invalid")!, anonKey: "preview"))
        }
        fixtureSettingsSession?.settingsPath = []
        fixtureSettings = true
        #endif
    }
    /// The Menu's own label is only a hit target; ``moreFace`` draws the button inside the glass container.
    private var moreLabel: some View {
        Color.clear.frame(width: BrowserChromeMetrics.moreWidth, height: BrowserChromeMetrics.fullHeight).contentShape(Circle())
    }
    private var moreFace: some View {
        Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium))
            .frame(width: BrowserChromeMetrics.moreWidth, height: BrowserChromeMetrics.fullHeight)
            .glassEffect(chromeGlass, in: .circle).glassEffectID("browser-more", in: chromeNamespace)
            .overlay(alignment: .topTrailing) { annotationBadge }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
    private var annotationActivityValue: String {
        workspace.readyCount > 0 ? String(localized: "\(workspace.readyCount) 篇预注释已完成") : workspace.hasPending ? String(localized: "正在预注释") : ""
    }
    private var annotationQueueIcon: Image {
        guard workspace.readyCount > 0 || workspace.hasPending else { return Image(systemName: "tray") }
        let renderer = ImageRenderer(content:
            Image(systemName: "tray")
                .font(.system(size: 22)).foregroundStyle(.primary)
                .frame(width: 34, height: 32, alignment: .bottomLeading)
                .overlay(alignment: .topTrailing) { annotationBadge.fixedSize() }
                .environment(\.colorScheme, colorScheme)
        )
        renderer.scale = displayScale
        guard let image = renderer.uiImage else { return Image(systemName: "tray") }
        return Image(uiImage: image).renderingMode(.original)
    }
    @ViewBuilder private var annotationBadge: some View {
        if workspace.readyCount > 0 {
            Text(workspace.readyCount > 99 ? "99+" : "\(workspace.readyCount)").interfaceFont(.caption2, semibold: true)
                .foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(.red, in: .capsule)
        } else if workspace.hasPending {
            Circle().fill(.red).frame(width: 8, height: 8).padding(3)
        }
    }
    private var showsTabsButton: Bool { !editingAddress && !minimized && !workspace.tabs.isEmpty }
    private var tabsButton: some View {
        let count = workspace.tabs.count
        return Button(action: showTabs) {
            Text(count > 99 ? "99+" : "\(count)").interfaceFont(.caption2, semibold: true)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText(value: Double(count)))
                .padding(.horizontal, 3).frame(minWidth: 20, minHeight: 20)
                .overlay { RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(lineWidth: 1.6) }
                // A new tab lands with a small hop, as Safari's tab button does.
                .keyframeAnimator(initialValue: CGFloat(1), trigger: count) { content, scale in
                    content.scaleEffect(reduceMotion ? 1 : scale)
                } keyframes: { _ in
                    SpringKeyframe(1.22, duration: 0.14, spring: .snappy)
                    SpringKeyframe(1, duration: 0.34, spring: .bouncy)
                }
                .animation(motion, value: count)
                .foregroundStyle(.primary)
                .frame(width: Self.accessoryWidth, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("标签页").accessibilityValue(String(localized: "\(count) 个"))
            .accessibilityIdentifier("browser-tabs")
    }
    /// Keyboard commands for tabs, as Safari has them on iPad.
    private var tabShortcuts: some View {
        Group {
            Button("所有标签页") { showingTabs ? hideTabs() : showTabs() }
                .keyboardShortcut("\\", modifiers: [.command, .shift])
            Button("下一个标签页") { workspace.selectAdjacentTab(1) }.keyboardShortcut(.tab, modifiers: .control)
            Button("上一个标签页") { workspace.selectAdjacentTab(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
            // On the Mac, Command-W closes the window.
            if !ProcessInfo.processInfo.isMacCatalystApp, let id = workspace.currentTabID {
                Button("关闭标签页") { workspace.closeTab(id) }.keyboardShortcut("w", modifiers: .command)
            }
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
    private var visibleReaderID: String? {
        guard !showingTabs, !capturingTabs, !editingAddress, !revealingHome,
              case .document(let details) = workspace.current.resource else { return nil }
        if details.text.format == "ebook" {
            guard workspace.ebookTextID == details.text.id, workspace.ebookReader?.ready == true else { return nil }
        }
        return workspace.currentTabID
    }

    private func showTabs() {
        guard !workspace.tabs.isEmpty, !showingTabs, !capturingTabs else { return }
        finishEditing()
        tabsScreen = nil
        let id = workspace.currentTabID
        // A tab is taken to shrink into its sheet; a place is taken to lie beneath the sheets as their desk.
        guard let window = window.window, id == nil || !reduceMotion else { showingTabs = true; return }
        // The bar steps aside for one frame, so the screen is taken as it reads.
        capturingTabs = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
            format.scale = min(2, displayScale)
            var drawn = false
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            if drawn, id == workspace.currentTabID {
                if let id {
                    if workspace.setSnapshot(image, for: id) { tabsScreen = image }
                } else {
                    tabsScreen = image
                }
            }
            showingTabs = true; capturingTabs = false
        }
    }
    private func hideTabs() {
        // The bar returns once the page is back, rising slightly into place.
        revealingHome = false
        withAnimation(.easeOut(duration: 0.24)) { showingTabs = false } completion: { tabsScreen = nil }
    }
    /// Home is the new tab page; it opens ready for an address, as Safari's new tab does. The overview asks for it
    /// as it starts to leave, so the keyboard rises while the desk clears.
    private func openNewTab() {
        if !isHome { workspace.visit(.home) }
        beginEditing()
    }
    private func captureWebSnapshot(for id: String?, then finish: (() -> Void)? = nil) {
        let browser = workspace.browser
        guard let id, browser.hasCommittedPage, browser.error == nil, !browser.concealsPreviousPage,
              browser.web.window != nil, browser.web.bounds.width > 0 else { finish?(); return }
        let configuration = WKSnapshotConfiguration()
        // About two pixels per point of the overview's widest sheet.
        configuration.snapshotWidth = NSNumber(value: Double(BrowserWorkspaceModel.snapshotPixels / max(1, displayScale)))
        configuration.afterScreenUpdates = true
        let navigation = browser.navigationID
        Task { [workspace] in
            defer { finish?() }
            for attempt in 0...1 {
                if attempt > 0 {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard workspace.currentTabID == id else { return }
                }
                guard browser.navigationID == navigation, browser === workspace.browser else { return }
                let image = try? await browser.web.takeSnapshot(configuration: configuration)
                guard browser.navigationID == navigation, browser === workspace.browser else { return }
                if let image, workspace.setSnapshot(image, for: id) { return }
            }
        }
    }
    private func chromeButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(width: 44, height: 48).contentShape(Circle()).glassEffect(chromeGlass, in: .circle).glassEffectID(title, in: chromeNamespace) }
            .buttonStyle(.plain).accessibilityLabel(title)
    }
    private func beginEditing() {
        if let id = visibleReaderID { workspace.captureLeavingReader?(id) }
        if case .web(let page) = workspace.current.resource { address = BrowserAddressDisplay.editable(page.url) } else { address = "" }
        addressQuery = address
        withAnimation(motion) { editingAddress = true }
    }
    private func finishEditing() {
        let field = addressEditor.field
        field?.wantsFocus = false
        field?.resignFirstResponder()
        editingAddress = false
    }
    private func openClipboard() {
        let input = UIPasteboard.general.string ?? UIPasteboard.general.url?.absoluteString
        guard let input, let url = TextBrowserModel.address(input), let host = url.host,
              host.contains(".") || host == "localhost" || host.contains(":") else {
            withAnimation(motion) { clipboardNotice = UUID() }
            UIAccessibility.post(notification: .announcement, argument: String(localized: "不是有效网页链接"))
            return
        }
        clipboardNotice = nil
        finishEditing(); workspace.openURL(url)
    }
    private func submitAddress() {
        guard let url = TextBrowserModel.destination(addressEditor.field?.text ?? address, engine: searchEngine) else { return }
        finishEditing(); workspace.openURL(url, inCurrentTab: true)
    }
    private func extract() async {
        guard guest == nil else { session?.entry = AccountEntryContext(purpose: .cloudLibrary); return }
        workspace.error = nil
        extracting = true
        defer { extracting = false }
        let resourceID = workspace.current.id
        let navigationID = workspace.browser.navigationID
        let pdf = workspace.browser.isPDF
        do {
            if pdf {
                let file = try await workspace.browser.pdfFile()
                guard workspace.current.id == resourceID, workspace.browser.navigationID == navigationID else { return }
                importRequest = BrowserImportRequest(source: .pdf(file))
                return
            }
            var draft = try await workspace.browser.extractArticle()
            guard workspace.current.id == resourceID, workspace.browser.navigationID == navigationID else { return }
            if let id = webBookmarkID { draft.sourceFolderID = workspace.documents[id]?.library.id }
            importRequest = BrowserImportRequest(source: .article(draft))
        }
        catch {
            guard workspace.current.id == resourceID, workspace.browser.navigationID == navigationID,
                  !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            if pdf { workspace.error = .savePDF(oversized: (error as? URLError)?.code == .dataLengthExceedsMaximum) }
            else if let url = workspace.browser.url {
                var draft = BrowserArticleDraft(url: url, title: workspace.browser.title.isEmpty ? url.host ?? String(localized: "网页") : workspace.browser.title,
                    content: "", extractionFailed: true)
                if let id = webBookmarkID { draft.sourceFolderID = workspace.documents[id]?.library.id }
                importRequest = BrowserImportRequest(source: .article(draft))
            }
        }
    }
}

private struct BrowserAnnotationSheet: View {
    let workspace: BrowserWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(workspace.activities) { activity in
                    HStack {
                        BrowserResourceRow(text: activity.text) { dismiss(); Task { await workspace.open(activity.text) } }
                        switch activity.state {
                        case .pending: ProgressView().accessibilityLabel("正在预注释")
                        case .ready: Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).accessibilityLabel("已完成")
                        case .failed: Button("重试") { workspace.retry(activity.id) }
                        }
                    }
                }
            }.overlay { if workspace.activities.isEmpty { LeximoryUnavailableView(String(localized: "暂无预注释文章"), systemImage: "sparkles") } }
                .navigationTitle("文章注释队列").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        LeximorySheetCloseButton { dismiss() }.accessibilityIdentifier("annotation-activity-close")
                    }
                }
        }.leximorySheetStyle().presentationDetents([.medium, .large])
    }
}

@MainActor private final class BrowserFindDismissal {
    private let backdrop = UIControl()

    init(interaction: UIFindInteraction) {
        guard let window = interaction.view?.window else { return }
        backdrop.frame = window.bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.18)
        backdrop.isAccessibilityElement = true
        backdrop.accessibilityTraits = .button
        backdrop.accessibilityLabel = String(localized: "关闭查找")
        backdrop.accessibilityIdentifier = "browser-find-backdrop"
        backdrop.addAction(UIAction { [weak interaction] _ in interaction?.dismissFindNavigator() }, for: .touchUpInside)
        window.addSubview(backdrop)
    }
    func stop() { backdrop.removeFromSuperview() }
}

private struct RetainedResource: Identifiable {
    let id: String
    let key: String
    let resource: BrowserResource
    static func key(_ resource: BrowserResource) -> String? {
        switch resource {
        case .bookmarks: "bookmarks"
        case .review: "review"
        case .reviewSession(let model): "review/" + model.selection.id
        case .document(let document): "text/" + document.text.id
        default: nil
        }
    }
}

private struct EbookChromeSignal: Equatable {
    let reader: ObjectIdentifier
    let toolsVisible: Bool
    let pageTurns: Int
}

enum BrowserChromeScrollIntent { case collapse, expand }

/// Follows whichever vertical scroll view the reader drags, as Safari does: scrolling down through content
/// collapses the bar, scrolling back up or reaching either end restores it. It watches the window passively,
/// so webpages, articles, PDFs and SwiftUI lists all qualify without adopting anything, and it never takes a
/// touch from them. Programmatic scrolling, such as restoring a position, zooming and presented sheets are ignored.
struct BrowserChromeScrollObserver: UIViewRepresentable {
    let enabled: Bool
    let changed: (BrowserChromeScrollIntent) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }
    func updateUIView(_ view: Probe, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.changed = changed
    }
    static func dismantleUIView(_ view: Probe, coordinator: Coordinator) { coordinator.detach() }

    final class Probe: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: window)
        }
    }

    @MainActor final class Coordinator: NSObject {
        var enabled = true
        var changed: (BrowserChromeScrollIntent) -> Void = { _ in }
        private var recognizer: TouchDownObserver?
        private weak var scrollView: UIScrollView?
        private var observation: NSKeyValueObservation?
        private var lastOffset: CGFloat = 0
        private var travel: CGFloat = 0

        func attach(to window: UIWindow?) {
            if let window, recognizer?.view === window { return }
            detach()
            guard let window else { return }
            let recognizer = TouchDownObserver { [weak self] touch in self?.touchBegan(touch) }
            window.addGestureRecognizer(recognizer)
            self.recognizer = recognizer
        }
        func detach() {
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            observation?.invalidate(); observation = nil
            scrollView = nil
        }

        private func touchBegan(_ touch: UITouch) {
            // Sheets and popovers scroll their own content; the bar behind them stays as it is.
            guard enabled, let window = touch.window, window.rootViewController?.presentedViewController == nil else { return }
            var view = touch.view
            while let current = view {
                if let scroll = current as? UIScrollView, Self.scrollsVertically(scroll) { follow(scroll); return }
                view = current.superview
            }
        }
        private func follow(_ scroll: UIScrollView) {
            lastOffset = scroll.contentOffset.y
            travel = 0
            guard scroll !== scrollView else { return }
            observation?.invalidate()
            scrollView = scroll
            observation = scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.scrolled(scroll) }
            }
        }
        private func scrolled(_ scroll: UIScrollView) {
            let offset = scroll.contentOffset.y
            let delta = offset - lastOffset
            lastOffset = offset
            guard enabled, scroll.window != nil, scroll.isTracking || scroll.isDecelerating,
                  !scroll.isZooming, !scroll.isZoomBouncing, Self.scrollsVertically(scroll) else { travel = 0; return }
            let top = -scroll.adjustedContentInset.top
            let bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            if offset <= top + 4 || offset >= bottom - 4 { travel = 0; changed(.expand); return }
            guard delta != 0 else { return }
            if (delta > 0) != (travel > 0) { travel = 0 }
            travel += delta
            if travel > 16, offset > top + 44 { changed(.collapse) }
            else if travel < -24 { changed(.expand) }
        }
        private static func scrollsVertically(_ scroll: UIScrollView) -> Bool {
            scroll.isScrollEnabled && scroll.contentSize.height + scroll.adjustedContentInset.top
                + scroll.adjustedContentInset.bottom > scroll.bounds.height + 44
        }
    }

    /// Reports where each touch begins, then fails at once so it never delays or cancels another gesture.
    final class TouchDownObserver: UIGestureRecognizer {
        private let began: (UITouch) -> Void
        init(began: @escaping (UITouch) -> Void) {
            self.began = began
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if state == .possible, let touch = touches.first { began(touch) }
            state = .failed
        }
    }
}

enum BrowserChromeMetrics {
    static let moreWidth: CGFloat = 44
    static let fullHeight: CGFloat = 48
    static let compactHeight: CGFloat = 34
    static let fullBottom: CGFloat = 8
    /// Like Safari's, the collapsed pill settles a little lower than the full bar.
    static let compactBottom: CGFloat = 2
}

/// The window the workspace sits in, for taking the screen as the tab overview opens.
final class WindowReference {
    weak var window: UIWindow?

    @MainActor func readerSnapshot() -> UIImage? {
        guard let window, !window.bounds.isEmpty, window.rootViewController?.presentedViewController == nil else { return nil }
        let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
        format.scale = min(2, BrowserWorkspaceModel.snapshotPixels / window.bounds.width)
        var drawn = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return drawn ? image : nil
    }
}

private struct WindowReader: UIViewRepresentable {
    let reference: WindowReference
    func makeUIView(context: Context) -> Probe {
        let probe = Probe(); probe.reference = reference; probe.isUserInteractionEnabled = false
        return probe
    }
    func updateUIView(_ probe: Probe, context: Context) { probe.reference = reference }

    final class Probe: UIView {
        weak var reference: WindowReference?
        override func didMoveToWindow() { super.didMoveToWindow(); reference?.window = window }
    }
}
