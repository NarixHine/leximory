import SwiftUI
import PhotosUI
import ImageIO
import LeximoryCore

/// Account and its preferences, presented as a settings sheet over whatever the reader is doing.
/// Grouped native rows follow the iOS Settings app: a profile card first, then values with
/// disclosure chevrons, and destructive actions last.
struct AccountView: View {
    let session: AccountSession
    @State private var details: AccountSettings?
    @State private var loading = false
    @State private var attemptedLoad = false
    @State private var busy = false
    @State private var failure: String?
    @State private var editor: AccountEditor.Field?
    @State private var showsPlans = false
    #if !targetEnvironment(macCatalyst)
    @State private var showsScreenAnnotation = false
    #endif
    @State private var confirmsSignOut = false
    @State private var photo: PhotosPickerItem?
    @State private var previewPurchaseStore = MembershipStore()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private var purchaseStore: MembershipStore {
        #if DEBUG && targetEnvironment(simulator)
        if fixtureMode { return previewPurchaseStore }
        #endif
        return session.membership
    }
    #if DEBUG && targetEnvironment(simulator)
    private var fixtureMode = false
    init(session: AccountSession, preview: AccountSettings? = nil) {
        self.session = session
        _details = State(initialValue: preview); fixtureMode = preview != nil
        _previewPurchaseStore = State(initialValue: MembershipStore(preview: preview != nil))
        _showsPlans = State(initialValue: preview != nil && ProcessInfo.processInfo.arguments.contains("--account-plans-preview"))
        _editor = State(initialValue: preview != nil && ProcessInfo.processInfo.arguments.contains("--account-editor-preview") ? .username : nil)
    }
    #else
    init(session: AccountSession) { self.session = session }
    #endif

    private var editingUnavailable: Bool { busy || session.sync?.online == false }
    private var failurePresented: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    }

    var body: some View {
        NavigationStack {
            Form {
                if let details { sections(details) }
            }
            .overlay { if details == nil { placeholder } }
            .navigationTitle("账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetCloseButton { dismiss() }.accessibilityIdentifier("account-close")
                }
            }
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .pdfOutlineUsageChanged)) { _ in Task { await load() } }
            .onReceive(NotificationCenter.default.publisher(for: .ebookPreannotationUsageChanged)) { _ in Task { await load() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await load() } } }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                perform {
                    defer { photo = nil }
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let encoded = await Self.avatarJPEG(data), encoded.count <= 1_048_576 else {
                        throw AccountActionError(message: "请上传小于 1MB 的图片。")
                    }
                    // The new photo appears in the profile card; no separate confirmation.
                    try await session.updateAvatar(encoded)
                }
            }
            .sheet(item: $editor, onDismiss: { Task { await load() } }) { field in
                AccountEditor(field: field, session: session, username: details?.username ?? "")
            }
            .sheet(isPresented: $showsPlans, onDismiss: { Task { await load() } }) {
                if let details { MembershipView(details: details, session: session, store: purchaseStore) }
            }
            #if !targetEnvironment(macCatalyst)
            .sheet(isPresented: $showsScreenAnnotation) { ScreenAnnotationGuide() }
            #endif
            .alert("退出登录？", isPresented: $confirmsSignOut) {
                Button("退出登录", role: .destructive) { Task { await session.signOut() } }
                Button("取消", role: .cancel) { }
            }
            .alert("操作未完成", isPresented: failurePresented) {
                Button("好", role: .cancel) { failure = nil }
            } message: { Text(failure ?? "") }
        }
        .leximorySheetStyle()
    }

    @ViewBuilder private var placeholder: some View {
        if attemptedLoad && !loading {
            LeximoryUnavailableView("暂时无法打开账号", systemImage: "person.crop.circle.badge.exclamationmark") {
                Button("重试") { Task { await load() } }.buttonStyle(.leximoryProminentText)
            }
        } else {
            ProgressView("正在打开账号")
        }
    }

    @ViewBuilder private func sections(_ value: AccountSettings) -> some View {
        Section { profile(value) }
        Section {
            Button { showsPlans = true } label: {
                AccountRow("订阅计划", value: value.membershipTitle)
            }
            .disabled(editingUnavailable)
            .accessibilityLabel("订阅计划，\(value.membershipTitle)")
            .accessibilityHint(value.hasPaidMembership ? "管理当前订阅" : "查看会员方案")
            .accessibilityIdentifier("account-subscription")
        } footer: {
            if let notice = value.membershipNotice {
                Text(notice).interfaceFont(13, style: .footnote).foregroundStyle(.secondary)
            }
        }
        Section {
            AccountQuotaRow(title: "AI 注解", allowance: value.definitions, tint: LeximoryPalette.quotaDefinitions)
                .accessibilityIdentifier("account-quota-summary-definitions")
            AccountQuotaRow(title: "AI 朗读", allowance: value.audio, tint: LeximoryPalette.quotaAudio)
                .accessibilityIdentifier("account-quota-summary-audio")
        } header: {
            LeximorySectionHeader("可用额度")
        }
        Section {
            Picker("英语偏好", selection: Binding(get: { details?.accent ?? "AmE" }, set: { accent in
                perform { try await session.client.setAccountAccent(accent) }
            })) {
                Text("美式英语").tag("AmE")
                Text("英式英语").tag("BrE")
            }
            .pickerStyle(.menu).tint(.secondary).disabled(editingUnavailable)
            #if !targetEnvironment(macCatalyst)
            Button { showsScreenAnnotation = true } label: { AccountRow("随时随地猫忆查") }
                .accessibilityIdentifier("account-screen-annotation")
            #endif
        }
        Section {
            editRow("用户名", value: value.username, field: .username)
            PhotosPicker(selection: $photo, matching: .images) { AccountRow("头像") }
                .disabled(editingUnavailable)
            editRow("邮箱", value: value.email, field: .email)
            editRow("密码", value: nil, field: .password)
            ShareLink(item: session.client.webURL.appending(path: "profile/\(value.userId)"), subject: Text("Leximory"), message: Text("我在 Leximory 上学语言")) {
                AccountRow("分享学习进度", accessory: "square.and.arrow.up")
            }
        }
        Section {
            Button("退出登录", role: .destructive) { confirmsSignOut = true }.disabled(busy)
            Button("删除账号", role: .destructive) {
                session.deletion.prepare(userID: value.userId)
                session.deletion.presented = true
            }
            .disabled(editingUnavailable)
        }
    }

    private func profile(_ value: AccountSettings) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                if let image = session.avatar.image(for: value.image.flatMap(URL.init(string:))) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
                }
            }
            .frame(width: 64, height: 64).clipShape(Circle())
            .overlay(Circle().strokeBorder(LeximoryPalette.secondaryBorder, lineWidth: 1))
            .accessibilityHidden(true)
            .task(id: value.image) {
                await session.avatar.load(url: value.image.flatMap(URL.init(string:)), store: session.client.localStore)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(value.username ?? "你好 👋").editorialFont(26, relativeTo: .title, language: "Chinese")
                    .fixedSize(horizontal: false, vertical: true)
                if let date = joinedDate(value.createdAt) {
                    Text("\(date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN")))) 加入")
                        .interfaceFont(15, style: .subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func editRow(_ title: String, value: String?, field: AccountEditor.Field) -> some View {
        Button { editor = field } label: { AccountRow(title, value: value) }
            .disabled(editingUnavailable)
    }

    private func joinedDate(_ value: String) -> Date? {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private static func avatarJPEG(_ data: Data) async -> Data? {
        await Task.detached {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85)
        }.value
    }

    private func load() async {
        #if DEBUG && targetEnvironment(simulator)
        if fixtureMode { return }
        #endif
        guard !loading else { return }
        loading = true
        defer { loading = false; attemptedLoad = true }
        if details == nil, let cached = await session.client.localStore?.value(AccountSettings.self, for: "account-settings"), cached.userId == session.state.accountID {
            await session.avatar.restore(url: cached.image.flatMap(URL.init(string:)), store: session.client.localStore)
            guard !Task.isCancelled, cached.userId == session.state.accountID else { return }
            details = cached
        }
        do {
            let result = try await session.client.accountSettings()
            guard !Task.isCancelled, result.userId == session.state.accountID else { return }
            await session.avatar.restore(url: result.image.flatMap(URL.init(string:)), store: session.client.localStore)
            guard !Task.isCancelled, result.userId == session.state.accountID else { return }
            details = result
        } catch { }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        #if DEBUG && targetEnvironment(simulator)
        if fixtureMode { return }
        #endif
        guard !editingUnavailable else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action(); await load() }
            catch { failure = (error as? AccountActionError)?.message ?? "操作未完成，请稍后重试。" }
        }
    }
}

/// A settings row: the label, an optional value in secondary text, and a trailing accessory.
private struct AccountRow: View {
    let title: String
    let value: String?
    let accessory: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, value: String? = nil, accessory: String = "chevron.forward") {
        self.title = title; self.value = value; self.accessory = accessory
    }

    var body: some View {
        HStack(spacing: 8) {
            LabeledContent {
                if let value {
                    Text(value).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                }
            } label: {
                Text(title).foregroundStyle(isEnabled ? .primary : .secondary)
            }
            Image(systemName: accessory)
                .font(accessory == "chevron.forward" ? .footnote.weight(.semibold) : .subheadline.weight(.medium))
                .imageScale(accessory == "chevron.forward" ? .small : .medium)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}

/// An allowance in the manner of iCloud storage: the name, its reset, a bar of what remains and the percentage.
private struct AccountQuotaRow: View {
    let title: String
    let allowance: Account.Allowance
    let tint: Color
    @Environment(\.dynamicTypeSize) private var typeSize

    private var available: Double {
        guard allowance.limit > 0 else { return 0 }
        return min(max(1 - allowance.used / allowance.limit, 0), 1)
    }
    private var reset: String? {
        guard allowance.resetsIn > 0 else { return nil }
        return allowance.resetsIn >= 86_400 ? "\((allowance.resetsIn - 1) / 86_400 + 1)天后重置" : "1天内重置"
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let reset { Text(reset).interfaceFont(13, style: .footnote).foregroundStyle(.secondary) }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 10) {
                ProgressView(value: available).tint(tint)
                    .frame(width: typeSize.isAccessibilitySize ? nil : 72)
                    .accessibilityHidden(true)
                Text(available, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)可用额度")
        .accessibilityValue([available.formatted(.percent.precision(.fractionLength(0))), reset].compactMap { $0 }.joined(separator: "，"))
    }
}

private struct AccountActionError: Error { let message: String }

private struct AccountEditor: View {
    enum Field: String, Identifiable {
        case username, email, password
        var id: String { rawValue }
        var title: String { switch self { case .username: "用户名"; case .email: "邮箱"; case .password: "密码" } }
    }
    let field: Field
    let session: AccountSession
    @State private var value: String
    @State private var confirmation = ""
    @State private var saving = false
    @State private var message: String?
    @State private var emailUpdated = false
    @Environment(\.dismiss) private var dismiss
    init(field: Field, session: AccountSession, username: String) {
        self.field = field; self.session = session
        _value = State(initialValue: field == .username ? username : "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if field == .password {
                        SecureField("新密码", text: $value).tint(.blue).textContentType(.newPassword)
                        SecureField("确认密码", text: $confirmation).tint(.blue).textContentType(.newPassword)
                    } else {
                        TextField(field == .email ? "电子邮箱地址" : "你的用户名", text: $value).tint(.blue)
                            .textContentType(field == .email ? .emailAddress : .nickname)
                            .keyboardType(field == .email ? .emailAddress : .default)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                if let message { Section { Text(message).foregroundStyle(.red) } }
            }
            .interfaceFont(17).navigationTitle(field.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    LeximorySheetCloseButton("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetConfirmButton("保存", busy: saving, action: save)
                        .disabled(saving || session.sync?.online == false || value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (field == .password && value != confirmation))
                }.sharedBackgroundVisibility(.hidden)
            }
            .interactiveDismissDisabled(saving)
            .alert("请确认新邮箱", isPresented: $emailUpdated) { Button("好") { dismiss() } } message: { Text("请查看邮箱中的确认邮件，完成邮箱更新。") }
        }.leximorySheetStyle().presentationDetents([.medium, .large])
    }
    private func save() {
        saving = true; message = nil
        Task {
            defer { saving = false }
            do {
                switch field {
                case .username: try await session.tokens.updateUsername(value.trimmingCharacters(in: .whitespacesAndNewlines))
                case .email: try await session.tokens.updateEmail(value.trimmingCharacters(in: .whitespacesAndNewlines))
                case .password: try await session.tokens.updatePassword(value)
                }
                value = ""; confirmation = ""
                if field == .email { emailUpdated = true } else { dismiss() }
            } catch { message = "更新失败，请检查填写内容后重试。" }
        }
    }
}

struct AccountSheetLinkLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).underline()
            Image(systemName: "arrow.up.right")
                .font(.system(size: 11)).accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
