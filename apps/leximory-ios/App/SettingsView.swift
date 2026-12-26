import SwiftUI
import LeximoryCore

/// What 设定 changes in the workspace behind it.
@MainActor struct SettingsWorkspace {
    let owner: ObjectIdentifier
    let wallpapers: HomeWallpaperStore
    /// The webpage open now, so 网页广告拦截 can offer that site's switch.
    let webPage: () -> TextBrowserModel?
    let clearHistory: () -> Void
}

enum SettingsPage: Hashable {
    case account, wallpaper, vocabularyLevel
    #if !targetEnvironment(macCatalyst)
    case screenAnnotation
    #endif
}

/// 设定, after the iOS Settings app: the account card first, then grouped rows that each carry a
/// colored symbol tile. A chevron opens a page or a sheet; clearing data comes last.
struct SettingsView: View {
    @Bindable var session: AccountSession
    let workspace: SettingsWorkspace?
    @State private var account: AccountSettingsModel
    @State private var showsPlans = false
    @State private var confirmsClearing = false
    @State private var clearing = false
    @AppStorage("browser.searchEngine") private var searchEngine = BrowserSearchEngine.regionalDefault
    @AppStorage(ScribbleLookupPreference.key) private var scribbleLookup = true
    @AppStorage(ReaderLocale.glossPreferenceKey, store: ReaderLocale.preferences) private var glossLanguage = ""
    /// Kept with the account's reading data, so it loads with the account.
    @State private var ebookPreannotation = true
    /// A 网页广告拦截 choice still compiling its rules; the switches show it meanwhile.
    @State private var adBlockingChoice: BrowserBlockingPreferences?
    /// The 网页广告拦截 switch changed last, and whether that change failed, for its note.
    @State private var adBlockingNote: (site: Bool, failed: Bool)?
    /// What was in force before the first change, so a change undone needs no reload.
    @State private var adBlockingBaseline: BrowserBlockingPreferences?
    @State private var adBlockingChange: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    init(session: AccountSession, workspace: SettingsWorkspace?, preview: AccountSettings? = nil) {
        self.session = session
        self.workspace = workspace
        _account = State(initialValue: AccountSettingsModel(session: session, preview: preview))
        #if DEBUG && targetEnvironment(simulator)
        _showsPlans = State(initialValue: preview != nil && ProcessInfo.processInfo.arguments.contains("--account-plans-preview"))
        #endif
    }

    private var signedIn: Bool { account.preview || session.state.isSignedIn }
    private var failurePresented: Binding<Bool> {
        Binding(get: { account.failure != nil }, set: { if !$0 { account.failure = nil } })
    }

    var body: some View {
        NavigationStack(path: $session.settingsPath) {
            Form {
                accountSection
                if signedIn, let details = account.details { membership(details) }
                learning
                if signedIn { preannotation }
                if ScribbleLookupPreference.isSupported { scribble }
                browser
                if workspace != nil {
                    Section {
                        Button(role: .destructive) { confirmsClearing = true } label: {
                            HStack {
                                Text("清除浏览数据")
                                Spacer(minLength: 0)
                                if clearing { ProgressView() }
                            }
                            .contentShape(.rect)
                        }
                        .disabled(clearing)
                        .accessibilityIdentifier("settings-clear-browsing-data")
                        // Anchored to the row, so on iPad its popover points at what was tapped.
                        .confirmationDialog("清除所有浏览数据？", isPresented: $confirmsClearing, titleVisibility: .visible) {
                            Button("清除浏览数据", role: .destructive, action: clearBrowsingData)
                            Button("取消", role: .cancel) {}
                        } message: { Text("将清除浏览记录、Cookie 和网站数据，并退出网站登录。书签和词汇会保留。") }
                    }
                }
            }
            .navigationTitle("设定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetCloseButton { dismiss() }.accessibilityIdentifier("settings-close")
                }
            }
            .navigationDestination(for: SettingsPage.self) { page in
                switch page {
                case .account: AccountView(model: account)
                case .vocabularyLevel: VocabularyLevelPage(account: account)
                case .wallpaper:
                    if let workspace { HomeWallpaperEditor(store: workspace.wallpapers, appearance: HomeWallpaperAppearance(colorScheme)) }
                #if !targetEnvironment(macCatalyst)
                case .screenAnnotation: ScreenAnnotationGuide()
                #endif
                }
            }
        }
        .task(id: session.state.accountID) {
            ebookPreannotation = await session.client.ebookPreannotationEnabled()
            await account.load()
        }
        .onReceive(NotificationCenter.default.publisher(for: .pdfOutlineUsageChanged)) { _ in Task { await account.load() } }
        .onReceive(NotificationCenter.default.publisher(for: .ebookPreannotationUsageChanged)) { _ in Task { await account.load() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await account.load() } } }
        .sheet(isPresented: $showsPlans, onDismiss: { Task { await account.load() } }) {
            if let details = account.details { MembershipView(details: details, session: session, store: account.purchaseStore) }
        }
        .alert("操作未完成", isPresented: failurePresented) {
            Button("好", role: .cancel) { account.failure = nil }
        } message: { Text(account.failure ?? "") }
        .leximorySheetStyle()
    }

    // MARK: Account

    @ViewBuilder private var accountSection: some View {
        Section {
            if !signedIn {
                Button { session.entry = AccountEntryContext() } label: {
                    SettingsProfileCard(title: String(localized: "登录 Leximory"), subtitle: String(localized: "同步书签、词汇和复习进度"), chevron: true) {
                        Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(Color(uiColor: .systemGray3))
                    }
                }
                .accessibilityIdentifier("settings-sign-in")
                if session.deletion.accepted {
                    Button { session.deletion.presented = true } label: {
                        SettingsRow(String(localized: "账号删除状态"), symbol: "person.crop.circle.badge.xmark", color: .gray)
                    }
                }
            } else if let details = account.details {
                NavigationLink(value: SettingsPage.account) {
                    SettingsProfileCard(title: details.username ?? String(localized: "你好 👋"), subtitle: String(localized: "个人资料、邮箱与密码")) {
                        AccountAvatar(session: session, image: details.image)
                    }
                }
                .accessibilityIdentifier("settings-account")
            } else if account.attemptedLoad && !account.loading {
                Button { Task { await account.load() } } label: {
                    SettingsProfileCard(title: String(localized: "账号暂时无法载入"), subtitle: String(localized: "轻点重试")) {
                        Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(Color(uiColor: .systemGray3))
                    }
                }
            } else {
                SettingsProfileCard(title: String(localized: "正在载入账号"), subtitle: " ", loading: true) {
                    Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(Color(uiColor: .systemGray3))
                }
            }
        }
    }

    /// The plan is an ordinary row; a free plan's value carries an orange 升级 badge, and a problem
    /// with the subscription shows beneath the group.
    private func membership(_ details: AccountSettings) -> some View {
        Section {
            Button { showsPlans = true } label: {
                SettingsRow(String(localized: "订阅计划"), symbol: "crown.fill", color: .orange) {
                    HStack(spacing: 8) {
                        Text(details.membershipTitle)
                        if !details.hasPaidMembership { SettingsBadge(String(localized: "升级")) }
                    }
                }
            }
            .disabled(account.editingUnavailable)
            .accessibilityLabel("订阅计划，\(details.membershipTitle)")
            .accessibilityHint(details.hasPaidMembership ? String(localized: "管理当前订阅") : String(localized: "升级以获得更多 AI 额度"))
            .accessibilityIdentifier("account-subscription")
            SettingsQuotaRow(title: String(localized: "AI 注解"), symbol: "character.book.closed.fill", color: .green,
                             allowance: details.definitions, tint: LeximoryPalette.quotaDefinitions)
                .accessibilityIdentifier("account-quota-summary-definitions")
            SettingsQuotaRow(title: String(localized: "AI 朗读"), symbol: "speaker.wave.2.fill", color: .blue,
                             allowance: details.audio, tint: LeximoryPalette.quotaAudio)
                .accessibilityIdentifier("account-quota-summary-audio")
        } footer: {
            if let notice = details.membershipNotice {
                Text(notice).interfaceFont(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Learning and browsing

    /// 注解语言, 英语偏好, 注解词汇难度 and 随时随地猫忆查 need an account.
    @ViewBuilder private var learning: some View {
        if signedIn {
            Section {
                // Language names stay in their own language, as in the system's language list.
                Picker(selection: $glossLanguage) {
                    Text("跟随系统").tag("")
                    Text(verbatim: "简体中文").tag("zh-Hans")
                    Text(verbatim: "日本語").tag("ja")
                    Text(verbatim: "English").tag("en")
                } label: {
                    SettingsLabel(String(localized: "注解语言"), symbol: "character.bubble.fill", color: .purple)
                }
                .pickerStyle(.menu).tint(.secondary)
                .accessibilityIdentifier("settings-gloss-language")
                if account.details != nil {
                    Picker(selection: account.accentSelection) {
                        Text("美式英语").tag("AmE")
                        Text("英式英语").tag("BrE")
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            SettingsLabel(String(localized: "英语偏好"), symbol: "globe", color: .blue)
                            if !account.preview && session.englishPreference.failed {
                                Text("未能保存，请重新选择").interfaceFont(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .pickerStyle(.menu).tint(.secondary).disabled(account.editingUnavailable)
                    .accessibilityIdentifier("settings-accent")
                }
                NavigationLink(value: SettingsPage.vocabularyLevel) {
                    SettingsLabel(String(localized: "注解词汇难度"), symbol: "gauge.with.dots.needle.33percent", color: .teal)
                }
                .accessibilityIdentifier("settings-vocabulary-level")
                #if !targetEnvironment(macCatalyst)
                NavigationLink(value: SettingsPage.screenAnnotation) {
                    SettingsLabel(String(localized: "随时随地猫忆查"), symbol: "pawprint.fill", color: LeximoryPalette.brandTile)
                }
                .accessibilityIdentifier("account-screen-annotation")
                #endif
            }
        }
    }

    /// Applies to every saved ebook, including one open behind 设定, with its explanation as the
    /// group's footer.
    private var preannotation: some View {
        Section {
            Toggle(isOn: Binding(get: { ebookPreannotation }, set: { enabled in
                ebookPreannotation = enabled
                Task {
                    await session.client.setEbookPreannotationEnabled(enabled)
                    NotificationCenter.default.post(name: .ebookPreannotationPreferenceChanged, object: nil)
                }
            })) {
                SettingsLabel(String(localized: "电子书预注释"), symbol: "text.badge.checkmark", color: .indigo)
            }
            .accessibilityIdentifier("settings-ebook-preannotation")
        } footer: {
            Text("阅读电子书时提前注释接下来的段落，已注释的语块显示下划线。")
                .interfaceFont(.footnote).foregroundStyle(.secondary)
        }
    }

    /// A small Apple Pencil assist for every iPad reader, wherever there is text to read, with its
    /// explanation as the group's footer.
    private var scribble: some View {
        Section {
            Toggle(isOn: $scribbleLookup) {
                SettingsLabel(String(localized: "圈选查词"), symbol: "applepencil.and.scribble", color: .gray)
            }
            .accessibilityIdentifier("settings-scribble-lookup")
        } footer: {
            Text("用 Apple Pencil 圈出文章、电子书或网页中的字词即可查询。")
                .interfaceFont(.footnote).foregroundStyle(.secondary)
        }
    }

    private var browser: some View {
        Section {
            Picker(selection: $searchEngine) {
                ForEach(BrowserSearchEngine.offered(keeping: searchEngine)) { engine in Text(engine.name).tag(engine) }
            } label: {
                SettingsLabel(String(localized: "搜索引擎"), symbol: "magnifyingglass", color: .gray)
            }
            .pickerStyle(.menu).tint(.secondary)
            .accessibilityIdentifier("settings-search-engine")
            adBlocking
            if workspace != nil {
                NavigationLink(value: SettingsPage.wallpaper) {
                    SettingsLabel(String(localized: "主页壁纸"), symbol: "photo.fill", color: .cyan)
                }
                .accessibilityIdentifier("settings-wallpaper")
            }
        }
        .onDisappear { adBlockingChange?.cancel() }
    }

    // MARK: Ad blocking

    private var blockingChoice: BrowserBlockingPreferences { adBlockingChoice ?? BrowserAdBlocker.shared.preferences }
    private var webHost: String? { workspace?.webPage()?.url.flatMap(BrowserBlockingPreferences.host) }

    /// Each switch applies at once; the open webpage picks the change up on its next load. Over a
    /// webpage, that site's own switch follows while blocking is on.
    /// Each switch applies at once and the open webpage picks it up on its next load, which the
    /// changed switch notes beneath its title. Over a webpage, that site's switch follows while
    /// blocking is on.
    @ViewBuilder private var adBlocking: some View {
        Toggle(isOn: Binding(get: { blockingChoice.enabled }, set: { enabled in
            changeBlocking(site: false) { $0.enabled = enabled }
        })) {
            SettingsSwitchLabel(String(localized: "网页广告拦截"), detail: adBlockingDetail(site: false), symbol: "hand.raised.fill", color: .blue)
        }
        .accessibilityIdentifier("settings-ad-blocking")
        if let host = webHost, blockingChoice.enabled {
            Toggle(isOn: Binding(get: { !blockingChoice.excludedHosts.contains(host) }, set: { blocks in
                changeBlocking(site: true) { if blocks { $0.excludedHosts.remove(host) } else { $0.excludedHosts.insert(host) } }
            })) {
                SettingsSwitchLabel(String(localized: "在此网站拦截"), detail: [host, adBlockingDetail(site: true)].compactMap(\.self).joined(separator: " · "),
                                    symbol: "network", color: .blue)
            }
            .accessibilityIdentifier("settings-ad-blocking-site")
        }
    }

    private func adBlockingDetail(site: Bool) -> String? {
        guard let note = adBlockingNote, note.site == site else { return nil }
        if note.failed { return String(localized: "未能更改，请重试") }
        return webHost != nil && blockingChoice != adBlockingBaseline ? String(localized: "重新载入后生效") : nil
    }

    private func changeBlocking(site: Bool, _ change: (inout BrowserBlockingPreferences) -> Void) {
        var choice = blockingChoice
        if adBlockingBaseline == nil { adBlockingBaseline = choice }
        change(&choice)
        adBlockingChoice = choice
        adBlockingNote = (site, false)
        adBlockingChange?.cancel()
        adBlockingChange = Task {
            do {
                try await BrowserAdBlocker.shared.apply(choice)
                if adBlockingChoice == choice { adBlockingChoice = nil }
            } catch is CancellationError {
                // Superseded by a newer switch, or changed elsewhere: show what is in force.
                if !Task.isCancelled { adBlockingChoice = nil }
            } catch {
                guard !Task.isCancelled else { return }
                adBlockingChoice = nil
                adBlockingNote = (site, true)
            }
        }
    }

    private func clearBrowsingData() {
        clearing = true
        Task {
            defer { clearing = false }
            await TextBrowserModel.clearBrowsingData()
            workspace?.clearHistory()
        }
    }
}

// MARK: - Shared model

/// Owned by the session so reopening Settings shares the same ordered writer.
@MainActor @Observable final class EnglishPreference {
    private var confirmed: String?
    private var pending: String?
    private(set) var failed = false
    private(set) var revision = 0
    private(set) var writer: Task<Void, Never>?
    var selection: String? { pending ?? confirmed }

    func receive(_ accent: String, revision: Int) {
        guard revision == self.revision, pending == nil else { return }
        confirmed = accent
        failed = false
    }

    func select(_ accent: String, current: String, save: @escaping @MainActor (String) async throws -> Void) {
        guard accent != (selection ?? current) else { return }
        if confirmed == nil { confirmed = current }
        pending = accent
        failed = false
        revision += 1
        guard writer == nil else { return }
        writer = Task {
            defer { writer = nil }
            while let choice = pending, !Task.isCancelled {
                do {
                    try await save(choice)
                    confirmed = choice
                } catch {
                    if pending == choice { failed = true }
                }
                if pending == choice { pending = nil }
                revision += 1
            }
        }
    }

    func cancel() { writer?.cancel() }
}

/// Account details shared by 设定 and its 账号 page.
@MainActor @Observable final class AccountSettingsModel {
    let session: AccountSession
    var details: AccountSettings?
    private(set) var loading = false
    private(set) var attemptedLoad = false
    private(set) var busy = false
    var failure: String?
    /// Fixture details never load or write.
    let preview: Bool
    let purchaseStore: MembershipStore

    init(session: AccountSession, preview: AccountSettings? = nil) {
        self.session = session
        details = preview
        self.preview = preview != nil
        #if DEBUG && targetEnvironment(simulator)
        purchaseStore = preview != nil ? MembershipStore(preview: true) : session.membership
        #else
        purchaseStore = session.membership
        #endif
    }

    var editingUnavailable: Bool { busy || session.sync?.online == false }

    var accentSelection: Binding<String> {
        Binding {
            let current = self.details?.accent ?? "AmE"
            return self.preview ? current : self.session.englishPreference.selection ?? current
        } set: { accent in
            guard !self.preview, !self.editingUnavailable, let details = self.details,
                  details.userId == self.session.state.accountID else { return }
            let client = self.session.client
            self.session.englishPreference.select(accent, current: details.accent) {
                try await client.setAccountAccent($0)
            }
        }
    }

    func load() async {
        guard !preview, session.state.isSignedIn, !loading else { return }
        loading = true
        defer { loading = false; attemptedLoad = true }
        if details?.userId != session.state.accountID { details = nil }
        if details == nil, let cached = await session.client.localStore?.value(AccountSettings.self, for: "account-settings"), cached.userId == session.state.accountID {
            await session.avatar.restore(url: cached.image.flatMap(URL.init(string:)), store: session.client.localStore)
            guard !Task.isCancelled, cached.userId == session.state.accountID else { return }
            details = cached
        }
        do {
            let preference = session.englishPreference
            let revision = preference.revision
            let result = try await session.client.accountSettings()
            guard !Task.isCancelled, result.userId == session.state.accountID else { return }
            await session.avatar.restore(url: result.image.flatMap(URL.init(string:)), store: session.client.localStore)
            guard !Task.isCancelled, result.userId == session.state.accountID else { return }
            preference.receive(result.accent, revision: revision)
            details = result
        } catch { }
    }

    func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !preview, !editingUnavailable else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action(); await load() }
            catch { failure = (error as? AccountActionError)?.message ?? String(localized: "操作未完成，请稍后重试。") }
        }
    }
}

struct AccountActionError: Error { let message: String }

// MARK: - Rows

/// A Settings icon, measured from iOS Settings: a 28pt continuous tile of a system color, lit
/// from above with a hairline rim, and a white medium-weight symbol about 60% of its side.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    @ScaledMetric private var side: CGFloat

    init(_ symbol: String, color: Color, size: CGFloat = 28) {
        self.symbol = symbol; self.color = color
        _side = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: side * 0.6, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(color.gradient, in: tile)
            .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0), .white.opacity(0.18)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// A row title with its icon; separators start at the title, as in Settings.
struct SettingsLabel: View {
    let title: String
    let symbol: String
    let color: Color
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, symbol: String, color: Color) {
        self.title = title; self.symbol = symbol; self.color = color
    }

    var body: some View {
        // Not a Label: in a list, Label rescales its icon and sets its own gap.
        HStack(spacing: 15) {
            SettingsIcon(symbol, color: color)
            Text(title).foregroundStyle(isEnabled ? .primary : .secondary)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        // Settings sets its tiles 14 pt into the group; a form row starts content at 16.
        .padding(.leading, -2)
        .accessibilityElement(children: .combine)
    }
}

/// A switch's title with its icon and a secondary line beneath, when there is one.
struct SettingsSwitchLabel: View {
    let title: String
    let detail: String?
    let symbol: String
    let color: Color

    init(_ title: String, detail: String?, symbol: String, color: Color) {
        self.title = title; self.detail = detail; self.symbol = symbol; self.color = color
    }

    var body: some View {
        if let detail {
            HStack(spacing: 15) {
                SettingsIcon(symbol, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).interfaceFont(.footnote).foregroundStyle(.secondary)
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            .padding(.leading, -2)
            .accessibilityElement(children: .combine)
        } else {
            SettingsLabel(title, symbol: symbol, color: color)
        }
    }
}

/// A row that opens a sheet or acts: the label, an optional value, and a trailing chevron or symbol.
struct SettingsRow<Value: View>: View {
    let title: String
    let symbol: String
    let color: Color
    let accessory: String?
    let value: Value
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, symbol: String, color: Color, accessory: String? = "chevron.forward", @ViewBuilder value: () -> Value) {
        self.title = title; self.symbol = symbol; self.color = color; self.accessory = accessory; self.value = value()
    }

    var body: some View {
        HStack(spacing: 8) {
            LabeledContent {
                value.foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            } label: {
                SettingsLabel(title, symbol: symbol, color: color)
            }
            if accessory == "chevron.forward" { SettingsChevron() }
            else if let accessory {
                Image(systemName: accessory)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
    }
}

/// The disclosure chevron of a row that opens a sheet, drawn to match the one navigation links show.
struct SettingsChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.body.weight(.semibold)).imageScale(.small)
            .foregroundStyle(Color(uiColor: .tertiaryLabel))
            .padding(.trailing, 1.5)
            .accessibilityHidden(true)
    }
}

extension SettingsRow where Value == EmptyView {
    init(_ title: String, symbol: String, color: Color, accessory: String? = "chevron.forward") {
        self.init(title, symbol: symbol, color: color, accessory: accessory) { EmptyView() }
    }
}

/// The account card that leads 设定, as the Apple Account card leads Settings.
private struct SettingsProfileCard<Avatar: View>: View {
    let title: String
    let subtitle: String
    var chevron = false
    var loading = false
    @ViewBuilder let avatar: Avatar

    var body: some View {
        HStack(spacing: 14) {
            avatar.frame(width: 60, height: 60).clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).displayFont(.title3)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle).interfaceFont(.footnote).foregroundStyle(.secondary)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer(minLength: 0)
            if loading { ProgressView() }
            if chevron { SettingsChevron() }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The account's photo, or the system placeholder until it loads.
struct AccountAvatar: View {
    let session: AccountSession
    let image: String?

    var body: some View {
        Group {
            if let image = session.avatar.image(for: image.flatMap(URL.init(string:))) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(Color(uiColor: .systemGray3))
            }
        }
        .overlay(Circle().strokeBorder(LeximoryPalette.secondaryBorder, lineWidth: 1))
        .task(id: image) {
            await session.avatar.load(url: image.flatMap(URL.init(string:)), store: session.client.localStore)
        }
    }
}

/// A small filled capsule beside a row's value, for what the row invites next.
struct SettingsBadge: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .interfaceFont(.footnote, semibold: true)
            .foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Color.orange, in: .capsule)
    }
}

/// An allowance in the manner of iCloud storage: the name and its reset, a bar of what remains, and the share left.
private struct SettingsQuotaRow: View {
    let title: String
    let symbol: String
    let color: Color
    let allowance: Account.Allowance
    let tint: Color
    @Environment(\.dynamicTypeSize) private var typeSize

    private var available: Double {
        guard allowance.limit > 0 else { return 0 }
        return min(max(1 - allowance.used / allowance.limit, 0), 1)
    }
    private var reset: String? { allowance.resetDescription }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 15) {
                SettingsIcon(symbol, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let reset { Text(reset).interfaceFont(.footnote).foregroundStyle(.secondary) }
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            .padding(.leading, -2)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 10) {
                ProgressView(value: available).tint(tint)
                    .frame(width: typeSize.isAccessibilitySize ? nil : 64)
                    .accessibilityHidden(true)
                Text("剩余 \(available.formatted(.percent.precision(.fractionLength(0))))")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)可用额度")
        .accessibilityValue([available.formatted(.percent.precision(.fractionLength(0))), reset].compactMap { $0 }.joined(separator: String(localized: "，")))
    }
}
