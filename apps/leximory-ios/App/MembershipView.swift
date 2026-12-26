import SwiftUI
import StoreKit
import LeximoryCore

struct MembershipView: View {
    let details: AccountSettings
    let session: AccountSession
    let store: MembershipStore
    @State private var selection: MembershipPlan = .bilingual
    @State private var showsManagement = false
    @State private var showsPrivacy = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if store.action == .success {
                    ContentUnavailableView {
                        Label(store.confirmedPlan.map { String(localized: "欢迎成为\($0.title)") } ?? String(localized: "会员权益已生效"), systemImage: "checkmark.seal")
                            .accessibilityIdentifier("membership-success")
                    } description: {
                        Text("会员权益已生效。")
                    } actions: {
                        Button("继续阅读") { dismiss() }.buttonStyle(.leximoryProminentText)
                    }
                } else if showsMembershipDetails {
                    ScrollView { currentMembership.padding(20) }
                        .manageSubscriptionsSheet(isPresented: $showsManagement)
                } else {
                    purchaseContent
                }
            }
            .navigationTitle(showsMembershipDetails ? "我的会员" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetCloseButton { dismiss() }
                        .disabled(store.action.isBusy).accessibilityIdentifier("membership-close")
                }
            }
            .foregroundStyle(LeximoryPalette.ink)
            .sheet(isPresented: $showsPrivacy) { privacy }
            .tint(LeximoryPalette.ink)
            .task { await store.load(settings: details) }
            .interactiveDismissDisabled(store.action.isBusy)
        }
        .leximorySheetStyle()
        .presentationDetents([.large])
        .presentationSizing(MembershipPresentationSizing())
    }

    private var showsMembershipDetails: Bool { details.hasPaidMembership || details.membership?.status == .billingRetry }
    private var scrollsPurchaseAction: Bool { typeSize.isAccessibilitySize || verticalSizeClass == .compact }

    private var purchaseContent: some View {
        ScrollView {
            VStack(spacing: 24) {
                introduction
                VStack(spacing: 20) {
                    planPicker
                    allowances
                    Text("电子书导入（上限 15 MB）")
                        .interfaceFont(.footnote).foregroundStyle(LeximoryPalette.muted)
                }
                if scrollsPurchaseAction { purchaseFooter }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !scrollsPurchaseAction {
                purchaseFooter.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
                    .frame(maxWidth: 560).frame(maxWidth: .infinity)
                    .background(.background)
            }
        }
    }

    private var introduction: some View {
        VStack(spacing: 8) {
            Text("Leximory").displayFont(.title)
            if !scrollsPurchaseAction, let artwork = UIImage(named: "membership-reading.png") {
                Image(uiImage: artwork).resizable().aspectRatio(2, contentMode: .fit)
                    .frame(maxWidth: 440).accessibilityHidden(true)
            }
            Text("畅学语言，畅行天下。")
                .displayFont(.title)
            Text("语言学地学语言")
                .interfaceFont(.subheadline)
                .foregroundStyle(LeximoryPalette.muted)
        }.multilineTextAlignment(.center)
    }

    private var planPicker: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            ForEach(MembershipPlan.allCases) { plan in
                Button { selection = plan } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(plan.title).interfaceFont(.body, semibold: true)
                            Spacer(minLength: 4)
                            Image(systemName: selection == plan ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18)).foregroundStyle(selection == plan ? LeximoryPalette.sage : LeximoryPalette.secondaryBorder)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(store.prices[plan] ?? "—").displayFont(.title3)
                            Text("/ 月").interfaceFont(.caption).foregroundStyle(LeximoryPalette.muted)
                        }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(selection == plan ? LeximoryPalette.cover : LeximoryPalette.paper, in: .rect(cornerRadius: 20))
                        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(selection == plan ? LeximoryPalette.sage : LeximoryPalette.secondaryBorder, lineWidth: selection == plan ? 1.5 : 0.5) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(plan.title)，每月\(store.prices[plan] ?? String(localized: "价格暂不可用"))")
                .accessibilityAddTraits(selection == plan ? .isSelected : [])
                .accessibilityIdentifier("membership-plan-\(plan.id)")
                .disabled(store.action.isBusy || store.action == .pending || store.action == .confirming)
            }
        }
    }

    @ViewBuilder private var allowances: some View {
        if let plan = details.subscriptionPlans.first(where: { $0.id == selection.rawValue }),
           let free = details.subscriptionPlans.first(where: { $0.id == "beginner" }),
           free.definitions > 0, free.audio > 0 {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            VStack(spacing: 8) {
                Text("相较免费方案")
                    .interfaceFont(.footnote).foregroundStyle(LeximoryPalette.muted)
                    .accessibilityAddTraits(.isHeader)
                layout {
                    allowance(plan.definitions / free.definitions, label: String(localized: "AI 注解每月额度"))
                    allowance(plan.audio / free.audio, label: String(localized: "AI 朗读每月额度"))
                }
            }
            .padding(.top, 2)
        }
    }

    private func allowance(_ ratio: Double, label: String) -> some View {
        let rounded = (ratio * 10).rounded() / 10
        let value = rounded.formatted(.number.precision(.fractionLength(0...1)))
        return VStack(spacing: 4) {
            Text(rounded == ratio ? String(localized: "\(value) 倍") : String(localized: "约 \(value) 倍"))
                .displayFont(.title).monospacedDigit()
            Text(label).interfaceFont(.caption2).foregroundStyle(LeximoryPalette.muted)
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    private var purchaseFooter: some View {
        VStack(spacing: 4) {
            if store.action == .pending {
                Text("正在等待购买批准，无需再次购买。")
                    .accessibilityIdentifier("membership-pending")
            } else if store.action == .confirming {
                Text("正在确认订阅，请勿重复购买。")
            } else if !store.action.isBusy, let notice = availabilityNotice {
                Text(notice).accessibilityIdentifier("membership-availability")
            }
            if case .purchaseFailed(let message) = store.action { Text(message) }
            if case .deliveryFailed(let message) = store.action { Text(message).accessibilityIdentifier("membership-error") }
            Button { Task { await store.purchase(selection, session: session) } } label: {
                HStack(spacing: 8) {
                    if store.action == .purchasing { ProgressView().tint(LeximoryPalette.paper) }
                    Text("订阅\(selection.title)")
                    if let price = store.prices[selection] {
                        Text("\(price) / 月").accessibilityIdentifier("membership-price")
                    }
                }.interfaceFont(.body).frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(LeximoryPalette.paper)
            }
            .buttonStyle(.leximoryProminentText(tint: LeximoryPalette.sage))
            .disabled(!store.canPurchase)
            .accessibilityIdentifier("membership-purchase")
            Text("按月自动续订，可随时在 App Store 中取消。")
                .padding(.top, 8)
                .accessibilityIdentifier("membership-renewal")
            HStack(spacing: 20) {
                Button { Task { await store.restore(session: session) } } label: {
                    HStack(spacing: 5) {
                        if store.action == .restoring { ProgressView() }
                        Text("恢复购买").underline().foregroundStyle(Color.primary)
                    }.frame(minHeight: 44)
                }.accessibilityIdentifier("membership-restore")
                    .disabled(store.action.isBusy || store.action == .pending || store.action == .confirming)
                Link(destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!) {
                    Text("条款").underline().foregroundStyle(Color.primary).frame(minHeight: 44)
                }
                Button { showsPrivacy = true } label: {
                    Text("隐私").underline().foregroundStyle(Color.primary).frame(minHeight: 44)
                }
            }
            if case .restoreFailed(let message) = store.action {
                Text(message).accessibilityIdentifier("membership-error")
                Link(destination: URL(string: "mailto:billing@leximory.com")!) { AccountSheetLinkLabel(String(localized: "联系支持")) }
            }
        }
        .interfaceFont(.footnote)
        .foregroundStyle(.secondary).multilineTextAlignment(.center)
    }

    private var availabilityNotice: String? {
        switch store.availability {
        case .unavailable: String(localized: "App Store 订阅暂未开放，你可以继续免费使用。")
        case .unreachable: String(localized: "暂时无法连接 App Store，连接网络后可订阅。")
        case .restricted: String(localized: "此设备不允许 App 内购买，可在「屏幕使用时间」中调整。")
        case .loading, .available: nil
        }
    }

    private var currentMembership: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(details.membership?.plan.flatMap(MembershipPlan.init(rawValue:))?.title ?? details.membershipTitle).displayFont(.title)
            if let notice = details.membershipNotice { Text(notice).foregroundStyle(.secondary) }
            if let date = details.membershipDate {
                let day = date.formatted(.dateTime.year().month().day())
                Text(details.membership?.status == .active && details.membership?.autoRenews == true ? String(localized: "下次续订：\(day)") : String(localized: "订阅到期：\(day)"))
                    .interfaceFont(.subheadline).foregroundStyle(.secondary)
            }
            if details.memberships?.contains(where: { $0.provider == .appStore }) == true || details.membership?.provider == .appStore {
                Button { showsManagement = true } label: {
                    AccountSheetLinkLabel(String(localized: "管理 App Store 订阅"))
                }
            }
            if details.membership?.provider == .legacy || (details.membership == nil && details.hasPaidMembership) {
                Text("已有会员权益可在此继续使用。如需确认原订阅或取消续订，请联系支持，避免重复订阅。")
                    .interfaceFont(.footnote).foregroundStyle(.secondary)
                Link(destination: URL(string: "mailto:billing@leximory.com")!) { AccountSheetLinkLabel(String(localized: "联系支持")) }
            }

        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(LeximoryPalette.cover, in: .rect(cornerRadius: 24))
    }

    private var privacy: some View { MembershipPrivacyView() }


}

private struct MembershipPresentationSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: 560, height: 820)
    }
}

private struct MembershipPrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("账号与学习内容").interfaceFont(.body, semibold: true)
                    Text("Leximory 使用你的账号资料提供登录和个人资料功能，并保存书签、词汇与学习记录。使用 AI 注解或朗读时，相关文本会发送到服务端处理。")
                    Text("订阅与付款").interfaceFont(.body, semibold: true)
                    Text("App Store 购买由 Apple 处理。Leximory 需要购买记录来确认会员权益，不会收到你的银行卡信息。")
                    Text("如需了解或处理个人数据，请联系隐私支持。")
                    Link(destination: URL(string: "mailto:privacy@leximory.com")!) { AccountSheetLinkLabel(String(localized: "联系隐私支持")) }
                }.padding(24).frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
                .navigationTitle("隐私说明").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        LeximorySheetCloseButton { dismiss() }.accessibilityIdentifier("membership-privacy-close")
                    }
                }
        }
        .leximorySheetStyle()
    }
}

struct EbookUpgradePrompt: View {
    let message: String
    let upgraded: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(message)
                .interfaceFont(.footnote).foregroundStyle(.secondary)
                .accessibilityAddTraits(.updatesFrequently)
            UpgradeButton(role: .footnote, upgraded: upgraded)
        }
    }
}

/// The two AI allowances, named as 设定 names them.
enum AIAllowanceKind {
    case definitions, audio

    var title: String {
        switch self {
        case .definitions: String(localized: "AI 注解")
        case .audio: String(localized: "AI 朗读")
        }
    }
    func allowance(in settings: AccountSettings) -> Account.Allowance {
        switch self {
        case .definitions: settings.definitions
        case .audio: settings.audio
        }
    }
    /// What ran out and when it renews, as one sentence.
    func exhaustedMessage(_ allowance: Account.Allowance?) -> String {
        guard let allowance, allowance.resetsIn > 0 else { return String(localized: "本期 \(title)额度已用完。") }
        return allowance.resetsIn >= 86_400
            ? String(localized: "本期 \(title)额度已用完，\(allowance.resetDays)天后重置。")
            : String(localized: "本期 \(title)额度已用完，1天内重置。")
    }
    /// The current allowance with a fresh reset time; nil when it cannot be read.
    @MainActor func currentAllowance(session: AccountSession?) async -> Account.Allowance? {
        guard let session, session.state.isSignedIn,
              let settings = try? await session.client.accountSettings() else { return nil }
        return allowance(in: settings)
    }
}

extension Account.Allowance {
    /// When the allowance renews, in whole days as 设定 shows it.
    var resetDescription: String? {
        guard resetsIn > 0 else { return nil }
        return resetsIn >= 86_400 ? String(localized: "\(resetDays)天后重置") : String(localized: "1天内重置")
    }
    /// Whole days until the allowance renews, counting a part day as one.
    var resetDays: Int { Int((resetsIn - 1) / 86_400 + 1) }
}

/// An AI allowance that stopped a request: what ran out, when it renews, and on the free plan
/// the one inline 升级 action. Every surface that meets `quota_exceeded` uses this wording.
struct AllowanceExhaustedNotice: View {
    let kind: AIAllowanceKind
    var role: InterfaceRole = .footnote
    var upgraded: () -> Void = {}
    @Environment(\.accountSession) private var session
    @State private var allowance: Account.Allowance?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(kind.exhaustedMessage(allowance))
                .interfaceFont(role).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.updatesFrequently)
            UpgradeButton(role: role, upgraded: upgraded)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("allowance-exhausted-\(kind)")
        .task { allowance = await kind.currentAllowance(session: session) }
    }
}

/// One 升级 action for a free account. It opens the membership sheet and reports an upgrade
/// when the sheet closes. The container stays in place so the sheet survives the plan change.
struct UpgradeButton: View {
    var role: InterfaceRole = .footnote
    var prominentTitle: LocalizedStringKey?
    let upgraded: () -> Void
    @Environment(\.accountSession) private var session
    @State private var showsPlans = false

    private var freePlan: Bool {
        if let session, case .signedIn(let account) = session.state { return account.plan == "beginner" }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if freePlan {
                Group {
                    if let prominentTitle {
                        Button(prominentTitle) { showsPlans = true }
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .interfaceFont(.body, semibold: true)
                            .buttonStyle(.leximoryProminentText)
                    } else {
                        Button("升级") { showsPlans = true }
                            .interfaceFont(role, semibold: true)
                            .frame(minHeight: 44)
                            .buttonStyle(.borderless)
                    }
                }
                .accessibilityHint("查看会员方案")
                .accessibilityIdentifier("upgrade-plan")
            }
        }
        .sheet(isPresented: $showsPlans, onDismiss: {
            if let session, case .signedIn(let account) = session.state, account.plan != "beginner" {
                upgraded()
            }
        }) {
            if let session { MembershipSheet(session: session) }
        }
    }
}

private struct MembershipSheet: View {
    let session: AccountSession
    @Environment(\.dismiss) private var dismiss
    @State private var settings: AccountSettings?
    @State private var failed = false

    var body: some View {
        if let settings {
            MembershipView(details: settings, session: session, store: session.membership)
        } else {
            NavigationStack {
                Group {
                    if failed {
                        LeximoryUnavailableView(String(localized: "暂时无法查看"), systemImage: "person.crop.circle.badge.exclamationmark") {
                            Button("重试") { Task { await load() } }
                        }
                    } else {
                        ReadingLoadingIndicator(String(localized: "正在打开会员方案"))
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { LeximorySheetCloseButton { dismiss() } }
                }
            }
            .leximorySheetStyle()
            .presentationDetents([.large])
            .presentationSizing(MembershipPresentationSizing())
            .task { await load() }
        }
    }

    private func load() async {
        failed = false
        do {
            settings = try await MutationRetry.run { try await session.client.accountSettings() }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
