import SwiftUI
import LeximoryCore

/// Every open resource as a sheet on the desk. Webpages, texts and ebooks lie as they last looked, the
/// one in front at full size, earlier ones piled to its left and the next peeking in from the right.
///
/// The page on screen shrinks into its sheet as the overview opens, and the chosen sheet grows back to
/// fill the screen as it closes. A sheet flicked up is closed; pulling past the first sheet closes all.
struct BrowserTabOverview: View {
    let workspace: BrowserWorkspaceModel
    /// The screen as it looked when the overview was asked for, so the zoom starts from what was there.
    /// Opened from a place rather than a tab, it is the desk itself: the place, blurred.
    let screen: UIImage?
    /// The tab that was on screen when it was taken. Kept as state: the view is rebuilt as tabs change.
    @State private var screenTab: String?
    /// Home's wallpaper, which the sheets lie on; nil when Home uses a solid color.
    let wallpaper: HomeWallpaper?
    /// Titles read as Home Screen labels over the wallpaper, whether it is the desk or Home was the place opened from.
    @State private var onWallpaper: Bool
    let dismiss: () -> Void
    /// Turns the page beneath into a new tab. It runs as the desk starts to leave, so the desk clears onto it.
    let newTab: () -> Void
    /// Puts Home beneath the desk while one tab is left, so lifting that sheet away uncovers it.
    let revealHome: (Bool) -> Void
    /// How far Home beneath has come into focus, shared so only Home redraws as a sheet is lifted.
    let homeFocus: HomeRevealFocus
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    /// The deck's scroll position; the sheet at its leading anchor is the one in front.
    @State private var position = ScrollPosition(idType: String.self)
    /// The sheet put in front as the overview opens: the tab on screen, or the newest.
    @State private var opening: String?
    @State private var flight: Flight?
    @State private var settled = false
    /// The overview is on its way out: the other sheets recede while the chosen one grows.
    @State private var leaving = false
    /// The chosen sheet fills the screen; the desk beneath it is gone.
    @State private var landed = false
    /// A picture that is not the live page fades into it once it fills the screen.
    @State private var heroFade = false
    /// Leaving without a sheet to grow, as for a new tab, the sheets sink away and then the desk clears.
    @State private var vanishing = false
    /// The wallpaper desk covers what lies beneath. Opened over a page it is there from the first frame,
    /// under the page that shrinks onto it.
    @State private var grounded: Bool
    /// The deck as it lay when the last tabs were closed, kept while it sinks away so the page beneath
    /// can already settle into what comes next.
    @State private var frozen: (tabs: [BrowserTab], snapshots: [String: Data])?
    @State private var lift: (id: String, offset: CGFloat)?
    /// A flick or a scroll ends with the same lift that would tap a sheet, so that tap is ignored.
    @State private var lifting = false
    @State private var scrolledAt = Date.distantPast
    @State private var scrolling = false
    @State private var overscroll: CGFloat = 0
    @State private var confirmingCloseAll = false
    @State private var closures = 0
    /// Home lies beneath as the desk itself, so leaving onto it only brings it into focus.
    @State private var homeBeneath = false
    @State private var homeRequest = 0
    @State private var frames = SheetFrames()
    @State private var images = SnapshotImages()
    @FocusState private var keyboardFocus: Bool

    private static let space = "browser-tab-overview"
    /// The page shrinking onto its sheet: unhurried, with the faintest settle.
    private static let zoom = Animation.spring(response: 0.44, dampingFraction: 0.86)
    /// Leaving is quicker than arriving, and never overshoots the screen's edges.
    private static let expand = Animation.spring(response: 0.36, dampingFraction: 0.92)
    /// The rest of the desk steps back as one sheet is chosen.
    private static let recede = Animation.spring(response: 0.3, dampingFraction: 1)
    private static let closeAllDistance: CGFloat = 76
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84) }

    /// The sheet that fills the screen while it flies to or from its place on the desk.
    private struct Flight {
        let id: String
        var expanded: Bool
    }

    init(workspace: BrowserWorkspaceModel, screen: UIImage?, wallpaper: HomeWallpaper?,
         dismiss: @escaping () -> Void, newTab: @escaping () -> Void, revealHome: @escaping (Bool) -> Void,
         homeFocus: HomeRevealFocus) {
        self.workspace = workspace; self.screen = screen; self.wallpaper = wallpaper
        self.dismiss = dismiss; self.newTab = newTab; self.revealHome = revealHome; self.homeFocus = homeFocus
        let current = workspace.currentTabID
        _screenTab = State(initialValue: current)
        let fromHome = if case .home = workspace.current.resource { true } else { false }
        _onWallpaper = State(initialValue: wallpaper != nil && (current != nil || fromHome || screen == nil))
        let opening = current ?? workspace.tabs.last?.id
        _opening = State(initialValue: opening)
        // The deck is laid out at its place from the first frame, before any sheet is measured.
        _position = State(initialValue: opening.map { ScrollPosition(id: $0, anchor: .leading) } ?? ScrollPosition(idType: String.self))
        let flight = current.flatMap { UIAccessibility.isReduceMotionEnabled ? nil : Flight(id: $0, expanded: true) }
        _flight = State(initialValue: flight)
        // A place lies beneath as it was, so its picture is the desk from the first frame.
        _grounded = State(initialValue: flight != nil || (current == nil && screen != nil))
    }

    var body: some View {
        GeometryReader { geometry in
            let deck = Deck(size: geometry.size, insets: geometry.safeAreaInsets, regular: sizeClass == .regular,
                            accessible: typeSize.isAccessibilitySize)
            ZStack(alignment: .topLeading) {
                // The desk takes every touch, so nothing reaches the page beneath.
                Color.clear.contentShape(.rect)
                // It leaves at once when the chosen sheet has landed.
                ground.opacity(grounded && !landed && !homeBeneath ? 1 : 0)
                sheets(deck).opacity(landed ? 0 : 1)
                closeAllMark(deck)
                if let flight { hero(flight, deck: deck).opacity(heroFade ? 0 : 1) }
            }
            .onTapGesture {
                guard settled, !confirmingCloseAll, let tab = focusedTab else { return }
                open(tab)
            }
            .coordinateSpace(.named(Self.space))
            .overlay(alignment: .bottom) {
                let shown = settled && !leaving
                // The capsule rises in after the sheets, and sinks away first when leaving.
                toolbar.padding(.bottom, geometry.safeAreaInsets.bottom + BrowserChromeMetrics.fullBottom)
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.9, anchor: .bottom)
                    .offset(y: shown || reduceMotion ? 0 : 14)
                    .animation(leaving ? .easeOut(duration: 0.14) : .spring(response: 0.42, dampingFraction: 0.82).delay(0.12),
                               value: shown)
            }
            .ignoresSafeArea()
            .onAppear { arrive() }
        }
        .focusable().focused($keyboardFocus).focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.return) { if let tab = focusedTab { open(tab) }; return .handled }
        .onKeyPress(.delete) { if let tab = focusedTab { close([tab.id]) }; return .handled }
        .onKeyPress(.escape) { done(); return .handled }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: closures)
        .sensoryFeedback(trigger: overscroll >= Self.closeAllDistance) { _, armed in armed ? .impact(weight: .medium) : nil }
        .alert("关闭所有标签页？", isPresented: $confirmingCloseAll) {
            // Run once the alert has gone, or its dismissal swallows the sheets' departure.
            Button("关闭", role: .destructive) { Task { @MainActor in close(Set(workspace.tabs.map(\.id))) } }
            Button("取消", role: .cancel) { if workspace.tabs.count > 1 { showHome(false) } }
        }
        // Asking is a still moment; Home is built beneath then, ready for the sheets to leave onto.
        .onChange(of: confirmingCloseAll) { _, asking in if asking { showHome(true) } }
        .accessibilityAction(.escape, done)
        .onChange(of: workspace.tabs.isEmpty) { _, empty in if empty { depart() } }
        // Home is built while the desk is still, never under a moving sheet.
        .onChange(of: settled && !leaving && workspace.tabs.count == 1) { _, alone in if alone { showHome(true) } }
    }

    // MARK: Deck

    /// Sheets keep the shape of the screen they show, at a size that leaves the next one in view.
    private struct Deck {
        let full: CGSize
        let card: CGSize
        let leading: CGFloat
        let trailing: CGFloat
        let gap: CGFloat
        let top: CGFloat
        let title: CGFloat
        let radius: CGFloat
        var step: CGFloat { card.width + gap }
        var cardTop: CGFloat { top + title }

        init(size: CGSize, insets: EdgeInsets, regular: Bool, accessible: Bool) {
            full = CGSize(width: size.width + insets.leading + insets.trailing,
                          height: size.height + insets.top + insets.bottom)
            title = accessible ? 56 : 34
            gap = regular ? 22 : 14
            radius = regular ? 18 : 16
            let controls = BrowserChromeMetrics.fullHeight + BrowserChromeMetrics.fullBottom + 28
            let room = max(120, size.height - controls - title - 24)
            let scale = min(regular ? 0.62 : 0.7, room / max(1, full.height))
            card = CGSize(width: full.width * scale, height: full.height * scale)
            // The sheet in front sits a little left of center, leaving room for the pile and the next sheet.
            leading = max(LeximoryLayout.pageInset, (full.width - card.width) * 0.4)
            trailing = max(0, full.width - leading - card.width)
            top = insets.top + max(8, (size.height - controls - title - card.height) / 2)
        }

        /// How far left of the front a sheet lies once it has scrolled `behind` past it: sliding under the
        /// front quickly at first, then settling at the screen's edge.
        func piled(behind: CGFloat) -> (slid: CGFloat, scale: CGFloat) {
            guard behind > 0 else { return (behind, 1) }
            let edge: CGFloat = 10
            let slid = (leading - edge) * (1 - exp(-behind / (step * 0.8)))
            return (slid, 1 - 0.06 * min(1, behind / step))
        }
    }

    /// Opened from a place, the place itself is the desk; it stays beneath until the overview leaves.
    private var placeBeneath: Bool { screenTab == nil && screen != nil }

    /// Home's wallpaper softens and settles back as the sheets arrive, as if the desk drew away from the eye.
    /// Opened from a place, the place softens the same way where it is.
    @ViewBuilder private var ground: some View {
        let away = settled && !leaving
        if placeBeneath, let screen {
            PlaceBackdrop(screen: screen, away: away, focus: homeFocus)
        } else if let wallpaper {
            HomeWallpaperBackdrop(wallpaper: wallpaper, blurRadius: away ? 6 : 0)
                .overlay { (colorScheme == .dark ? Color.black : Color.white).opacity(away ? 0.06 : 0) }
                .scaleEffect(away || vanishing || reduceMotion || screenTab == nil ? 1 : 1.06)
        } else {
            LeximoryPalette.cover
        }
    }

    private func sheets(_ deck: Deck) -> some View {
        ScrollView(.horizontal) {
            // Earlier sheets stay visible in the pile even after their layout frames scroll offscreen.
            HStack(alignment: .top, spacing: deck.gap) {
                ForEach(Array(deckTabs.enumerated()), id: \.element.id) { index, tab in
                    sheet(tab, index: index, deck: deck).id(tab.id)
                        .transition(.asymmetric(insertion: .identity, removal: .scale(scale: 0.92).combined(with: .opacity)))
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.leading, deck.leading, for: .scrollContent)
        .contentMargins(.trailing, deck.trailing, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollPosition($position, anchor: .leading)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .scrollDisabled(flight != nil || leaving)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, -(geometry.contentOffset.x + geometry.contentInsets.leading)).rounded()
        } action: { _, distance in overscroll = distance }
        .onScrollPhaseChange { old, new in
            // Only a scroll the finger drives holds back a tap; the deck's own settling never does.
            scrolling = new == .interacting || new == .decelerating || new == .tracking; scrolledAt = .now
            // Letting go past the first sheet asks to close them all.
            if old == .interacting, new != .interacting, overscroll >= Self.closeAllDistance { confirmingCloseAll = true }
        }
        .frame(height: deck.title + deck.card.height)
        .offset(y: deck.top)
    }

    private func sheet(_ tab: BrowserTab, index: Int, deck: Deck) -> some View {
        let lifted = lift?.id == tab.id ? lift?.offset ?? 0 : 0
        let flying = flight?.id == tab.id
        let arriving = !settled && !flying
        // A thrown sheet finishes its own flight.
        let departing = ((leaving && !flying) || vanishing) && lift?.id != tab.id
        // Sheets move relative to the one that is chosen, or the one the page shrinks onto.
        let anchor = flight.flatMap { flight in deckTabs.firstIndex { $0.id == flight.id } } ?? focusedIndex
        let side: CGFloat = index < anchor ? -1 : 1
        let fromPage = screenTab != nil
        return VStack(alignment: .leading, spacing: 0) {
            // Titles read as Home Screen labels do over the same wallpaper.
            Label {
                Text(tab.title).lineLimit(1)
            } icon: {
                Image(systemName: symbol(tab))
            }
            .interfaceFont(.subheadline).labelStyle(.titleAndIcon)
            .modifier(HomeWallpaperLabel(onWallpaper: onWallpaper))
            .frame(width: deck.card.width, height: deck.title, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture { open(tab) }
            // The chosen sheet's title settles in after it lands, and goes first when it is chosen.
            .opacity(flying && !(settled && !leaving) ? 0 : 1)
            .offset(y: flying && !(settled && !leaving) && !reduceMotion ? 6 : 0)
            .animation(leaving ? .easeOut(duration: 0.12) : .easeOut(duration: 0.22).delay(0.18), value: settled && !leaving)
            // A title gives way as its sheet slides under the next.
            .visualEffect { content, proxy in
                // The scroll view's space starts at its leading margin, where the front sheet sits.
                let behind = -proxy.frame(in: .scrollView(axis: .horizontal)).minX
                return content.opacity(1 - min(1, max(0, behind) / 28))
            }
            Button { open(tab) } label: {
                TabThumbnail(tab: tab, image: image(tab), page: deck.full, radius: deck.radius, expanded: false)
                    .frame(width: deck.card.width, height: deck.card.height)
                    .contentShape(.rect)
            }
            .buttonStyle(TabSheetButtonStyle())
            .opacity(flight?.id == tab.id ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frames.rects[tab.id] = $0 }
        }
        // A lifted sheet stays solid and shrinks a little, as an app card does; it fades only on its way off.
        .scaleEffect(reduceMotion ? 1 : 1 - min(0.08, max(0, -lifted) / deck.full.height * 0.16))
        .offset(y: lifted)
        .opacity(1 - min(1, max(0, -lifted - deck.card.height * 0.5) / (deck.card.height * 0.6)))
        .visualEffect { content, proxy in
            let behind = -proxy.frame(in: .scrollView(axis: .horizontal)).minX
            let piled = deck.piled(behind: behind)
            return content.offset(x: behind - piled.slid).scaleEffect(piled.scale, anchor: .leading)
        }
        // Neighbours fan out from under the page as it settles onto its sheet; opened from Home, the deck
        // rises into place. Leaving, they step back away from the chosen sheet.
        .opacity(arriving || departing ? 0 : 1)
        .scaleEffect(reduceMotion ? 1 : departing ? 0.94 : arriving ? 0.96 : 1)
        // For a new tab there is no sheet to make way for; they all sink back into the desk.
        .offset(x: reduceMotion || vanishing ? 0 : departing ? side * 72 : arriving && fromPage ? -side * 44 : 0,
                y: reduceMotion ? 0 : vanishing ? 24 : arriving && !fromPage ? 36 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.86)
            .delay(0.05 + Double(min(abs(index - anchor), 6)) * 0.035), value: settled)
        .gesture(flick(tab, deck: deck))
        .contextMenu {
            Button("关闭标签页", systemImage: "xmark") { close([tab.id]) }
            if workspace.tabs.count > 1 {
                Button("关闭其他标签页", systemImage: "xmark.square") {
                    close(Set(workspace.tabs.map(\.id)).subtracting([tab.id]))
                }
                Button("关闭所有标签页", systemImage: "xmark.square.fill", role: .destructive) {
                    close(Set(workspace.tabs.map(\.id)))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tab.title)，\(kind(tab))")
        .accessibilityValue(byline(tab))
        .accessibilityAddTraits(tab.id == workspace.currentTabID ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open(tab) }
        .accessibilityAction(named: "关闭标签页") { close([tab.id]) }
        .accessibilityIdentifier("browser-tab-" + tab.id)
    }

    /// Flicking a sheet up closes it, as an app leaves the app switcher; a short lift settles back.
    private func flick(_ tab: BrowserTab, deck: Deck) -> SheetFlick {
        SheetFlick { y in
            guard !leaving, flight == nil else { return }
            // Pulled down, the sheet only gives a little.
            lift = (tab.id, y < 0 ? y : y / 6); lifting = true
            homeFocus.value = homeReveal(deck)
        } ended: { y, velocity in
            guard lift?.id == tab.id else { return }
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(120)); lifting = false }
            if y + velocity * 0.2 < -deck.card.height * 0.4 {
                // It leaves at the speed it was thrown, and the others close the gap while it is still in flight.
                let distance = -deck.full.height - y
                let thrown = Double(min(0, velocity) / min(-1, distance))
                // The last one leaves before Home is built beneath, so that work never stalls it mid-flight.
                let last = workspace.tabs.count == 1
                if last { withAnimation(.easeOut(duration: 0.14)) { leaving = true } }
                withAnimation(reduceMotion ? nil : .interpolatingSpring(mass: 1, stiffness: 300, damping: 34,
                                                                         initialVelocity: thrown)) {
                    lift = (tab.id, -deck.full.height)
                    homeFocus.value = homeReveal(deck)
                }
                guard last else { close([tab.id]); return }
                closures += 1
                // The sheet is out of sight long before its spring settles; the desk clears from then.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(200))
                    frozen = (workspace.tabs, workspace.tabSnapshots); vanishing = true
                    clear(closing: [tab.id], fading: false)
                }
            } else {
                withAnimation(.interpolatingSpring(mass: 1, stiffness: 320, damping: 26,
                                                   initialVelocity: Double(velocity / max(1, abs(y))))) {
                    lift = nil
                    homeFocus.value = 0
                }
            }
        }
    }

    /// Grows in the space opened by pulling past the first sheet, and turns red once letting go closes all.
    @ViewBuilder private func closeAllMark(_ deck: Deck) -> some View {
        if overscroll > 8 {
            let armed = overscroll >= Self.closeAllDistance
            let progress = min(1, overscroll / Self.closeAllDistance)
            Image(systemName: "xmark").font(.system(size: 19, weight: .semibold))
                .foregroundStyle(armed ? Color.white : Color.primary)
                .frame(width: 48, height: 48)
                .background { if armed { Circle().fill(Color.red) } }
                .glassEffect(.regular, in: .circle)
                .scaleEffect((0.5 + 0.5 * progress) * (armed ? 1.08 : 1))
                .opacity(progress)
                .animation(.spring(response: 0.28, dampingFraction: 0.6), value: armed)
                .position(x: (deck.leading + overscroll) / 2, y: deck.cardTop + deck.card.height / 2)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    // MARK: Zoom

    private func hero(_ flight: Flight, deck: Deck) -> some View {
        let rect = flight.expanded ? CGRect(origin: .zero, size: deck.full) : sheetRect(flight.id, deck: deck)
        return Group {
            if let tab = workspace.tabs.first(where: { $0.id == flight.id }) {
                TabThumbnail(tab: tab, image: image(tab), page: deck.full, radius: flight.expanded ? 0 : deck.radius,
                             expanded: flight.expanded)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
    }

    /// Where a sheet lies on the desk, piled if it has passed the front.
    private func sheetRect(_ id: String, deck: Deck) -> CGRect {
        let front = CGRect(x: deck.leading, y: deck.cardTop, width: deck.card.width, height: deck.card.height)
        guard id != focused, let laid = frames.rects[id] else { return front }
        let piled = deck.piled(behind: deck.leading - laid.minX)
        return CGRect(x: deck.leading - piled.slid, y: laid.midY - laid.height * piled.scale / 2,
                      width: laid.width * piled.scale, height: laid.height * piled.scale)
    }

    private func arrive() {
        keyboardFocus = true
        if let opening { position.scrollTo(id: opening, anchor: .leading) }
        // Over Home the same wallpaper is already there; the desk only has to clear Home's cards, quickly.
        if !grounded { withAnimation(.easeOut(duration: 0.2)) { grounded = true } }
        // Let the deck place the sheet before the page shrinks onto it.
        Task { @MainActor in
            await Task.yield()
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.zoom) {
                flight?.expanded = false; settled = true
            } completion: {
                flight = nil
            }
        }
    }

    private func open(_ tab: BrowserTab) {
        guard !leaving, !lifting, !scrolling, Date.now.timeIntervalSince(scrolledAt) > 0.15 else { return }
        workspace.selectTab(tab.id)
        close(zoomingInto: tab.id)
    }
    /// Closing the overview returns to the tab on screen, growing it back from its sheet.
    private func done() { close(zoomingInto: workspace.currentTabID) }
    private func close(zoomingInto id: String?) {
        guard !leaving else { return }
        showHome(false)
        guard !reduceMotion, let id, workspace.tabs.contains(where: { $0.id == id }) else { depart(); return }
        // The sheet lifts off the desk where it lies, on the same frame as the tap.
        flight = Flight(id: id, expanded: false)
        withAnimation(Self.recede) { leaving = true }
        // A picture of the live page waits until it fills the screen exactly. Any other picture fades into its
        // page anyway, so it starts as soon as it covers the screen, rather than waiting out the spring's tail.
        let seamless = id == screenTab && screen != nil
        Task { @MainActor in
            await Task.yield()
            withAnimation(Self.expand, completionCriteria: .logicallyComplete) {
                flight?.expanded = true
            } completion: {
                land(on: id)
            }
            guard !seamless else { return }
            try? await Task.sleep(for: .milliseconds(280))
            land(on: id)
        }
    }

    /// Once the sheet fills the screen the desk is gone. A picture of the live page hands over without a seam;
    /// any other picture fades briefly into the page it stands for.
    private func land(on id: String) {
        guard !landed else { return }
        landed = true
        guard id != screenTab || screen == nil else { dismiss(); return }
        withAnimation(.easeOut(duration: 0.16)) { heroFade = true } completion: { dismiss() }
    }

    /// Leaves without growing a sheet: the sheets sink away first, so what lies beneath never shows through
    /// one of them, and then the desk clears. Closed tabs go once the sheets are gone: Home is built beneath
    /// while nothing moves, and the desk clears after it has drawn.
    private func depart(closing ids: Set<String> = [], preparing prepare: () -> Void = {}) {
        guard !vanishing else { return }
        if !ids.isEmpty { frozen = (workspace.tabs, workspace.tabSnapshots) }
        // Closing every tab leaves onto Home; if it is not beneath yet, it is built before anything moves.
        let sink = {
            // Onto Home, the desk may start to clear while the sheets sink, since nothing else waits beneath.
            withAnimation(.easeOut(duration: 0.12)) { leaving = true; vanishing = true } completion: {
                if ids.isEmpty { clear(closing: ids) }
            }
            if !ids.isEmpty {
                withAnimation(.easeOut(duration: 0.26).delay(0.06)) { grounded = false; homeFocus.value = 1 } completion: {
                    clear(closing: ids, fading: false)
                }
            }
        }
        if !ids.isEmpty && !homeBeneath {
            showHome(true, then: sink)
        } else {
            sink()
        }
        prepare()
    }

    /// Home is built beneath while nothing moves; the desk then gives way to it.
    private func showHome(_ shown: Bool, then next: @escaping () -> Void = {}) {
        homeRequest += 1
        let request = homeRequest
        homeFocus.value = 0
        // A place opened from is already beneath, as it will be when the overview leaves.
        guard !placeBeneath else { if shown { next() }; return }
        guard shown else {
            withAnimation(.easeOut(duration: 0.12)) { homeBeneath = false } completion: {
                if homeRequest == request { revealHome(false) }
            }
            return
        }
        revealHome(true)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            guard homeRequest == request else { return }
            withAnimation(.easeOut(duration: 0.3)) { homeBeneath = true }
            next()
        }
    }

    /// Runs once no sheet is in sight: clears the desk onto the page beneath, unless the last sheet has already
    /// lifted it away, and only then closes the tabs. Tearing their pages down takes a moment, so it happens
    /// while nothing moves.
    private func clear(closing ids: Set<String>, fading: Bool = true) {
        let finish = {
            if !ids.isEmpty { workspace.closeTabs(ids) }
            dismiss()
        }
        guard fading else { finish(); return }
        withAnimation(.easeOut(duration: 0.22)) { grounded = false; homeFocus.value = 1 } completion: { finish() }
    }

    /// How far the last sheet has been lifted toward leaving, from 0 to 1.
    private func homeReveal(_ deck: Deck) -> CGFloat {
        guard deckTabs.count == 1, let lift, lift.id == deckTabs.first?.id else { return 0 }
        return min(1, max(0, -lift.offset) / (deck.card.height * 1.1))
    }

    // MARK: Controls

    /// One capsule, centered within reach on every screen: a new tab, and the close every Leximory surface has.
    private var toolbar: some View {
        HStack(spacing: 0) {
            Button { depart(preparing: newTab) } label: { toolbarIcon("plus") }
                .accessibilityLabel("新建标签页").accessibilityIdentifier("browser-tabs-new")
            Button(action: done) { toolbarIcon("xmark") }
                .accessibilityLabel("关闭")
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("browser-tabs-done")
        }
        .buttonStyle(.plain).tint(.primary)
        .padding(.horizontal, 6)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func toolbarIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 17, weight: .medium))
            .frame(width: 52, height: BrowserChromeMetrics.fullHeight).contentShape(.rect)
    }

    private func close(_ ids: Set<String>) {
        guard ids != Set(workspace.tabs.map(\.id)) else { closures += 1; depart(closing: ids); return }
        // The deck keeps its place, so the sheets after a closed one slide left into the gap; at the end
        // of the deck, the one before comes forward off the pile.
        let order = workspace.tabs.map(\.id)
        let index = focused.flatMap { order.firstIndex(of: $0) } ?? 0
        let rest = order.enumerated().filter { !ids.contains($0.element) }
        let next = (rest.first { $0.offset >= index } ?? rest.last)?.element
        closures += 1
        // The deck is told where to settle in the same transaction, or it would hold on to the sheet before.
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)) {
            workspace.closeTabs(ids)
            if let next { position.scrollTo(id: next, anchor: .leading) }
        } completion: {
            lift = nil
        }
    }

    private var focused: String? { position.viewID(type: String.self) ?? opening }
    private var focusedIndex: Int { deckTabs.firstIndex { $0.id == focused } ?? 0 }
    private var deckTabs: [BrowserTab] { frozen?.tabs ?? workspace.tabs }
    private var focusedTab: BrowserTab? { workspace.tabs.first { $0.id == focused } }
    private func step(_ offset: Int) {
        guard !workspace.tabs.isEmpty else { return }
        let index = min(max(0, focusedIndex + offset), workspace.tabs.count - 1)
        withAnimation(motion) { position.scrollTo(id: workspace.tabs[index].id, anchor: .leading) }
    }

    private func image(_ tab: BrowserTab) -> UIImage? {
        if tab.id == screenTab, let screen { return screen }
        return images.image(for: tab.id, data: frozen?.snapshots[tab.id] ?? workspace.tabSnapshots[tab.id])
    }

    private func symbol(_ tab: BrowserTab) -> String {
        guard case .document(let document) = tab.resource else { return "globe" }
        return document.text.format == "ebook" ? "book.closed" : "doc.text"
    }

    private func kind(_ tab: BrowserTab) -> String {
        guard case .document(let document) = tab.resource else { return String(localized: "网页") }
        return document.text.format == "ebook" ? String(localized: "电子书") : String(localized: "文章")
    }

    private func byline(_ tab: BrowserTab) -> String {
        switch tab.resource {
        case .web(let page): BrowserAddressDisplay.host(page.url) ?? page.url.absoluteString
        case .document(let document):
            workspace.recentLibraryName(for: document.text).isEmpty
                ? document.library.name : workspace.recentLibraryName(for: document.text)
        default: ""
        }
    }
}

/// Where each sheet was laid out, read when one starts to fly; kept out of view updates while scrolling.
private final class SheetFrames {
    var rects: [String: CGRect] = [:]
}

/// Decoded snapshots, so a sheet is not decoded again each time the overview updates.
private final class SnapshotImages {
    private var decoded: [String: (data: Data, image: UIImage)] = [:]
    func image(for id: String, data: Data?) -> UIImage? {
        guard let data else { return nil }
        if let entry = decoded[id], entry.data == data { return entry.image }
        guard let image = UIImage(data: data) else { return nil }
        decoded[id] = (data, image)
        return image
    }
}

/// The place the overview was opened from, as it looked then: soft while the sheets lie on it, and coming into
/// focus as the last sheet is lifted or the overview leaves, so it hands over to the live place without a seam.
private struct PlaceBackdrop: View {
    let screen: UIImage
    let away: Bool
    let focus: HomeRevealFocus
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        Image(uiImage: screen).resizable()
            .blur(radius: away ? 6 * (1 - focus.value) : 0, opaque: true)
            .overlay { (colorScheme == .dark ? Color.black : Color.white).opacity(away ? 0.06 : 0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A tab as its sheet shows it, or filling the screen while it flies to or from the desk.
private struct TabThumbnail: View {
    let tab: BrowserTab
    let image: UIImage?
    /// The screen the sheet stands for; pages are laid out at this size and scaled onto the sheet.
    let page: CGSize
    let radius: CGFloat
    let expanded: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            // A hairline edge, not a shadow, separates the sheet from the desk.
            .overlay { shape.strokeBorder(Color(uiColor: .separator), lineWidth: 0.5).opacity(expanded ? 0 : 1) }
    }

    @ViewBuilder private var content: some View {
        if let image {
            LeximoryPalette.paper.overlay(alignment: .top) {
                Image(uiImage: image).resizable().scaledToFill()
            }
            .clipped()
        } else if case .document(let document) = tab.resource {
            // A text not yet seen this session shows the page it opens on, set as the reader sets it.
            GeometryReader { geometry in
                ReaderPagePreview(document: document)
                    .frame(width: page.width, height: page.height, alignment: .top)
                    .scaleEffect(geometry.size.width / max(1, page.width), anchor: .topLeading)
            }
            .background(LeximoryPalette.paper)
            .clipped()
        } else {
            LeximoryPalette.paper.overlay {
                VStack(spacing: 8) {
                    Text(tab.title).interfaceFont(.body).fontWeight(.semibold).lineLimit(4)
                    if case .web(let page) = tab.resource {
                        let host = BrowserAddressDisplay.host(page.url)
                        let detail = host == tab.title ? page.url.path(percentEncoded: false) : host
                        if let detail, !detail.isEmpty, detail != "/" {
                            Text(detail).interfaceFont(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .padding()
            }
        }
    }
}

/// The page a text opens on: the reader's heading band, then its opening prose in the reader's own setting.
/// Ebooks, whose pages come from the book itself, open on a title page made from the same cover and title.
private struct ReaderPagePreview: View {
    let document: RemoteDocument
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let article = document.text.preview
        let language = document.library.preview.language
        if document.text.format == "ebook" {
            titlePage(article, language: language)
        } else {
            VStack(spacing: 0) {
                ArticleReadingHeader(article: article, language: language, animatedCover: false)
                if let text = OpeningProse.text(for: document, wide: sizeClass == .regular && verticalSizeClass != .compact,
                                                printInk: colorScheme == .light) {
                    GeometryReader { geometry in
                        let side = max(22, (geometry.size.width - LeximoryLayout.readingMeasure) / 2)
                        ReaderProse(text: text).padding(.horizontal, side).padding(.top, 28)
                    }
                }
            }
            .background(LeximoryPalette.paper)
        }
    }

    private func titlePage(_ article: FixtureArticle, language: String) -> some View {
        GeometryReader { geometry in
            VStack(spacing: 28) {
                CoverArt(motif: article.cover, identity: article.id.rawValue, emoji: article.coverEmoji, cornerRadius: 0)
                    .frame(width: geometry.size.width * 0.46, height: geometry.size.width * 0.46 * 1.32)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(spacing: 10) {
                    Text(article.title).displayFont(.largeTitle, language: language)
                        .multilineTextAlignment(.center).foregroundStyle(LeximoryPalette.ink)
                    CatalogFlowLayout(spacing: 10) {
                        ForEach(Array(article.topics.prefix(3)), id: \.self) { topic in
                            Text(topic).interfaceFont(.footnote).foregroundStyle(LeximoryPalette.muted)
                        }
                    }
                }
                .padding(.horizontal, 40)
            }
            // A title page sits a little above the middle, as printed ones do.
            .frame(width: geometry.size.width, height: geometry.size.height * 0.9)
        }
        .background(LeximoryPalette.paper)
    }
}

/// A text's opening, set once per text, revision and setting rather than on every layout pass.
@MainActor private enum OpeningProse {
    private static var cache: [String: NSAttributedString] = [:]
    static func text(for document: RemoteDocument, wide: Bool, printInk: Bool) -> NSAttributedString? {
        guard document.text.format != "ebook", let reading = document.document else { return nil }
        let language = document.library.preview.language
        let key = "\(document.text.id)|\(reading.revision)|\(language)|\(wide)|\(printInk)|\(UIApplication.shared.preferredContentSizeCategory.rawValue)"
        if let text = cache[key] { return text }
        let text = ReaderAttributes.build(layout: ReaderLayout(document: reading.opening(14),
                                                               openingTitleInHeader: document.text.preview.title,
                                                               showsNotices: false),
                                          language: language, wide: wide, printInk: printInk)
        if cache.count > 64 { cache.removeAll() }
        cache[key] = text
        return text
    }
}

/// Sets the opening of every text on the desk ahead of time. The first layout of a script or emoji makes the
/// text system load its fonts, which takes long enough to delay the overview; doing it away from the main
/// thread leaves only the quick part for when the overview is asked for.
@MainActor enum BrowserTabPreviews {
    static func prepare(_ tabs: [BrowserTab], wide: Bool, printInk: Bool) {
        let texts = tabs.compactMap { tab -> UncheckedText? in
            guard case .document(let document) = tab.resource else { return nil }
            return OpeningProse.text(for: document, wide: wide, printInk: printInk).map(UncheckedText.init)
        }
        guard !texts.isEmpty else { return }
        let width = LeximoryLayout.readingMeasure
        Task.detached(priority: .utility) {
            for text in texts {
                _ = text.value.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
        }
    }

    /// Attributed strings are immutable once built, so reading one from another thread is safe.
    private struct UncheckedText: @unchecked Sendable { let value: NSAttributedString }
}

private struct ReaderProse: UIViewRepresentable {
    let text: NSAttributedString

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        if label.attributedText != text { label.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
        let width = proposal.width ?? LeximoryLayout.readingMeasure
        let fitted = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        // Runs past the page's foot like the reader's own prose; the sheet's edge cuts it.
        return CGSize(width: width, height: fitted.height)
    }
}

/// An upward pan on a sheet. It starts only when the finger moves more up than sideways, so sideways
/// drags still scroll the deck, and once it starts the sheet's tap is cancelled.
private struct SheetFlick: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let y = pan.translation(in: pan.view).y
        switch pan.state {
        case .changed: changed(y)
        case .ended, .cancelled, .failed: ended(y, pan.velocity(in: pan.view).y)
        default: break
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.y < 0 && abs(velocity.y) > abs(velocity.x) * 1.2
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }
    }
}

/// Sheets give under the finger and settle back with a spring.
private struct TabSheetButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
