import Foundation
import Observation
import StoreKit
import LeximoryCore

enum MembershipPlan: String, CaseIterable, Identifiable {
    case bilingual, polyglot
    var id: String { rawValue }
    var title: String { self == .bilingual ? String(localized: "双语者") : String(localized: "语言学人") }
}

@MainActor @Observable final class MembershipStore {
    /// `unavailable`: checkout is not offered. `unreachable`: offered, but the App Store has not answered yet;
    /// loading keeps retrying while the plans are on screen. `restricted`: this device disallows purchases.
    enum Availability: Equatable { case loading, available, unavailable, unreachable, restricted }
    enum Action: Equatable {
        case idle, purchasing, restoring, confirming, pending, success, purchaseFailed(String), restoreFailed(String), deliveryFailed(String)
        var isBusy: Bool { self == .purchasing || self == .restoring }
    }
    private(set) var availability: Availability = .loading
    private(set) var prices: [MembershipPlan: String] = [:]
    private(set) var action: Action = .idle
    private(set) var confirmedPlan: MembershipPlan?
    private var products: [MembershipPlan: Product] = [:]
    private var enabled = false
    private var eligible = false
    private var accountID: String?
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored private var deliveries: [UInt64: (id: UUID, task: Task<Void, Error>)] = [:]
    /// Transactions the server permanently declined. Background recovery skips them until the person
    /// retries, so an unowned transaction never turns into a request every 30 seconds.
    @ObservationIgnored private var declined: Set<UInt64> = []

    private var hasUndeliveredPurchase: Bool { if case .deliveryFailed = action { return true }; return false }
    static var localTesting: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["LEXIMORY_STOREKIT_LOCAL"] == "1"
        #else
        return false
        #endif
    }
    var canPurchase: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if preview { return availability == .available && !action.isBusy && action != .pending && action != .success && action != .confirming && !hasUndeliveredPurchase }
        #endif
        return enabled && eligible && availability == .available && !action.isBusy && action != .pending && action != .success && action != .confirming && !hasUndeliveredPurchase
    }
    #if DEBUG && targetEnvironment(simulator)
    private var preview = false
    init(preview: Bool = false) { self.preview = preview }
    #endif

    func start(session: AccountSession) {
        guard let id = session.state.accountID, accountID != id else { return }
        stop(); accountID = id
        listener = Task { [weak self, weak session] in
            for await result in Transaction.updates {
                guard !Task.isCancelled, let self, let session, self.accountID == id else { return }
                // Background delivery retains unfinished transactions and stays silent while retrying.
                try? await self.deliver(result, session: session, userInitiated: false)
            }
        }
        recovery = Task { [weak self, weak session] in
            while !Task.isCancelled {
                guard let self, let session, self.accountID == id else { return }
                for await result in Transaction.unfinished {
                    guard !Task.isCancelled else { return }
                    try? await self.deliver(result, session: session, userInitiated: false)
                }
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
    }
    func stop() {
        listener?.cancel(); recovery?.cancel()
        listener = nil; recovery = nil; accountID = nil
        for delivery in deliveries.values { delivery.task.cancel() }
        deliveries.removeAll(); declined.removeAll()
        products = [:]; prices = [:]; enabled = false; eligible = false
        availability = .loading; action = .idle; confirmedPlan = nil
    }

    func load(settings: AccountSettings? = nil) async {
        #if DEBUG && targetEnvironment(simulator)
        if preview {
            prices = [.bilingual: "US$4.49", .polyglot: "US$6.00"]
            let arguments = ProcessInfo.processInfo.arguments
            availability = arguments.contains("--purchase-unavailable") ? .unavailable : arguments.contains("--purchase-unreachable") ? .unreachable : .available
            return
        }
        #endif
        if action == .success || action == .pending { action = .idle }
        enabled = settings?.appleBilling?.enabled == true || Self.localTesting
        eligible = settings?.appleBilling?.purchaseEligible == true || Self.localTesting
        var catalog = settings?.appleBilling?.products.map { ($0.plan, $0.productId) } ?? []
        #if DEBUG && targetEnvironment(simulator)
        if Self.localTesting {
            catalog = [("bilingual", "com.leximory.reader.bilingual.monthly"), ("polyglot", "com.leximory.reader.polyglot.monthly")]
        }
        #endif
        guard enabled, !catalog.isEmpty else { availability = .unavailable; return }
        guard AppStore.canMakePayments else { availability = .restricted; return }
        if products.isEmpty { availability = .loading }
        // Retry silently while the plans are on screen; the view's task cancels this loop on dismissal.
        for attempt in 0... {
            do {
                let fetched = try await Product.products(for: catalog.map(\.1))
                try Task.checkCancellation()
                var valid: [MembershipPlan: Product] = [:]
                for (name, id) in catalog {
                    guard let plan = MembershipPlan(rawValue: name), let product = fetched.first(where: { $0.id == id }),
                          product.type == .autoRenewable, let period = product.subscription?.subscriptionPeriod,
                          period.value == 1, period.unit == .month else { continue }
                    valid[plan] = product
                }
                products = valid; prices = valid.mapValues(\.displayPrice)
                availability = valid.isEmpty ? .unavailable : .available
                return
            } catch {
                guard !Task.isCancelled else { return }
                // Known prices stay usable; StoreKit reports purchase failures at checkout.
                if !products.isEmpty { availability = .available; return }
                // Explain only once the App Store stays unreachable past the quick retries.
                if attempt >= 2 { availability = .unreachable }
                do { try await Task.sleep(for: .milliseconds(min(30_000, 400 << min(attempt, 7)))) } catch { return }
            }
        }
    }

    func purchase(_ plan: MembershipPlan, session: AccountSession? = nil) async {
        guard canPurchase, prices[plan] != nil else { return }
        #if DEBUG && targetEnvironment(simulator)
        if preview {
            action = .purchasing
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { action = .idle; return }
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--purchase-pending") { action = .pending }
            else if arguments.contains("--purchase-cancelled") { action = .idle }
            else if arguments.contains("--purchase-failure") { action = .purchaseFailed(String(localized: "购买未完成，请重试。你也可以继续使用免费计划。")) }
            else { confirmedPlan = plan; action = .success }
            return
        }
        #endif
        guard let session, let userId = session.state.accountID, let token = UUID(uuidString: userId), let product = products[plan] else { return }
        let generation = session.generation
        action = .purchasing
        do {
            if !Self.localTesting {
                let current = try await session.client.accountSettings()
                guard session.generation == generation else { return }
                guard current.appleBilling?.enabled == true, current.appleBilling?.purchaseEligible == true else {
                    action = .purchaseFailed(String(localized: "你的账号已有会员或订阅，无需再次购买。"))
                    return
                }
            }
            // One subscription chain per App Store account and group. A purchase on a chain that
            // another Leximory account owns would be charged but never delivered, so stop before paying.
            switch await existingSubscription(for: token) {
            case .otherAccount:
                guard session.generation == generation else { return }
                action = .purchaseFailed(String(localized: "此 App Store 账号的订阅属于另一个 Leximory 账号，请登录该账号后续订，或更换 App Store 账号。"))
                return
            case .active(let existing):
                // Already paid for this account: confirm it instead of asking the App Store again.
                guard session.generation == generation else { return }
                action = .confirming
                try await deliver(existing, session: session, userInitiated: true)
                guard session.generation == generation else { return }
                action = .success
                return
            case .none: break
            }
            guard session.generation == generation else { return }
            let result = try await product.purchase(options: [.appAccountToken(token)])
            guard session.generation == generation else { return }
            switch result {
            case .success(let result):
                action = .confirming
                try await deliver(result, session: session, userInitiated: true)
                guard session.generation == generation else { return }
                action = .success
            case .pending: action = .pending
            case .userCancelled: action = .idle
            @unknown default: action = .purchaseFailed(String(localized: "购买未完成，请重试。"))
            }
        } catch {
            guard session.generation == generation, !Task.isCancelled else { return }
            if action != .confirming, Self.cancelled(error) { action = .idle; return }
            action = action == .confirming ? .deliveryFailed(Self.purchaseMessage(error)) : .purchaseFailed(Self.checkoutMessage(error, otherwise: String(localized: "购买未完成，请重试。")))
        }
    }

    func restore(session: AccountSession? = nil) async {
        guard !action.isBusy, action != .confirming else { return }
        #if DEBUG && targetEnvironment(simulator)
        if preview {
            action = .restoring
            try? await Task.sleep(for: .milliseconds(350))
            action = .restoreFailed(String(localized: "没有找到可恢复的订阅。请确认当前 App Store 账号与你购买时一致。"))
            return
        }
        #endif
        guard let session else {
            action = .restoreFailed(String(localized: "暂时无法恢复购买，请稍后重试。如有已付款但未生效的订阅，请联系我们。"))
            return
        }
        let generation = session.generation
        action = .restoring
        do {
            try await AppStore.sync()
            var found = false
            for await result in Transaction.currentEntitlements {
                // One unverifiable entitlement must not hide a valid subscription.
                guard case .verified(let transaction) = result, transaction.productType == .autoRenewable else { continue }
                action = .confirming
                try await deliver(result, session: session, userInitiated: true)
                found = true
            }
            guard session.generation == generation else { return }
            action = found ? .success : .restoreFailed(String(localized: "没有找到可恢复的订阅。请确认当前 App Store 账号与你购买时一致。"))
        } catch {
            guard session.generation == generation, !Task.isCancelled else { return }
            action = action == .confirming ? .deliveryFailed(Self.purchaseMessage(error)) : .restoreFailed(Self.checkoutMessage(error, otherwise: String(localized: "暂时无法恢复购买，请稍后重试。")))
        }
    }

    private func deliver(_ result: VerificationResult<Transaction>, session: AccountSession, userInitiated: Bool) async throws {
        guard case .verified(let transaction) = result, transaction.productType == .autoRenewable else { throw PurchaseFailure.unverified }
        guard let id = session.state.accountID, let token = UUID(uuidString: id), transaction.appAccountToken == token else { throw PurchaseFailure.owner }
        if transaction.environment == .xcode {
            guard Self.localTesting else { throw PurchaseFailure.unverified }
            // Local StoreKit exercises the purchase UI only. It never writes production entitlements.
            confirmedPlan = products.first(where: { $0.value.id == transaction.productID })?.key
            await transaction.finish()
            return
        }
        if userInitiated { declined.remove(transaction.id) } else if declined.contains(transaction.id) { return }
        if let existing = deliveries[transaction.id] { return try await existing.task.value }
        let generation = session.generation
        let client = session.client
        let task = Task { @MainActor [weak session] in
            for attempt in 0..<5 {
                try Task.checkCancellation()
                guard let session, session.generation == generation, session.state.accountID == id else { throw CancellationError() }
                do {
                    let acknowledged = try await client.deliverAppleTransaction(result.jwsRepresentation)
                    guard acknowledged.acknowledgedTransactionId == String(transaction.id) else { throw PurchaseFailure.unverified }
                    guard session.generation == generation, session.state.accountID == id else { throw CancellationError() }
                    await transaction.finish()
                    await session.refreshAccount()
                    return
                } catch {
                    let failure = MobileClient.cause(of: error) as? MobileFailure
                    if failure?.error.retryable == false || attempt == 4 { throw error }
                    try await Task.sleep(for: .seconds(1 << attempt))
                }
            }
        }
        let deliveryID = UUID()
        deliveries[transaction.id] = (deliveryID, task)
        defer { if deliveries[transaction.id]?.id == deliveryID { deliveries[transaction.id] = nil } }
        do { try await task.value } catch {
            if (MobileClient.cause(of: error) as? MobileFailure)?.error.retryable == false { declined.insert(transaction.id) }
            throw error
        }
        if session.generation == generation, case .signedIn(let account) = session.state { confirmedPlan = MembershipPlan(rawValue: account.plan) }
        if !userInitiated && (action == .pending || action == .confirming || hasUndeliveredPurchase) { action = .success }
    }
    private enum PurchaseFailure: Error { case owner, unverified }
    private enum ExistingSubscription { case none, active(VerificationResult<Transaction>), otherAccount }
    /// The newest verified transaction this App Store account has in the membership group.
    private func existingSubscription(for token: UUID) async -> ExistingSubscription {
        var newest: (result: VerificationResult<Transaction>, transaction: Transaction)?
        for product in products.values {
            guard let result = await Transaction.latest(for: product.id), case .verified(let transaction) = result else { continue }
            if newest.map({ transaction.purchaseDate > $0.transaction.purchaseDate }) ?? true { newest = (result, transaction) }
        }
        guard let newest else { return .none }
        let transaction = newest.transaction
        if let owner = transaction.appAccountToken, owner != token { return .otherAccount }
        if transaction.appAccountToken == token, transaction.revocationDate == nil, !transaction.isUpgraded,
           (transaction.expirationDate ?? .distantPast) > .now { return .active(newest.result) }
        return .none
    }
    private static func cancelled(_ error: any Error) -> Bool {
        if case .userCancelled? = error as? StoreKitError { return true }
        return error is CancellationError
    }
    /// Failures before the App Store charged anything: say what to do next, never imply a payment.
    private static func checkoutMessage(_ error: any Error, otherwise fallback: String) -> String {
        if case .purchaseNotAllowed? = error as? Product.PurchaseError { return String(localized: "此设备不允许 App 内购买，可在「屏幕使用时间」中调整。") }
        if case .notAvailableInStorefront? = error as? StoreKitError { return String(localized: "当前 App Store 地区暂不提供此订阅。") }
        if case .networkError? = error as? StoreKitError { return String(localized: "暂时无法连接，请检查网络后重试。") }
        if MobileClient.isConnectionFailure(error) { return String(localized: "暂时无法连接，请检查网络后重试。") }
        if case PurchaseFailure.owner = error { return purchaseMessage(error) }
        if let failure = MobileClient.cause(of: error) as? MobileFailure, failure.error.code == "purchase_account_mismatch" { return failure.error.message }
        return fallback
    }
    private static func purchaseMessage(_ error: any Error) -> String {
        if case PurchaseFailure.owner = error { return String(localized: "此订阅属于另一个 Leximory 账号，请登录购买时使用的账号后恢复。") }
        if let failure = MobileClient.cause(of: error) as? MobileFailure, failure.error.code == "purchase_account_mismatch" { return failure.error.message }
        return String(localized: "暂时无法确认订阅。如已付款，请勿重复购买；稍后会自动恢复，也可点按恢复购买。")
    }
}

extension AccountSettings {
    var membershipTitle: String {
        switch plan {
        case "beginner": String(localized: "初学者")
        case "bilingual": String(localized: "双语者")
        case "polyglot": String(localized: "语言学人")
        default: planLabel
        }
    }
    var hasPaidMembership: Bool { plan != "beginner" }
    var membershipNotice: String? {
        guard let membership else { return nil }
        switch membership.status {
        case .active: return membership.autoRenews == false ? String(localized: "已取消续订，到期前仍可使用") : nil
        case .gracePeriod: return String(localized: "请更新付款方式，宽限期内权益仍可使用")
        case .billingRetry: return String(localized: "续订未完成，请检查付款方式")
        case .expired: return String(localized: "订阅已到期，可继续使用免费计划")
        case .revoked: return String(localized: "订阅已结束，可继续使用免费计划")
        }
    }
    var membershipDate: Date? {
        guard let raw = membership?.expiresAt else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}
