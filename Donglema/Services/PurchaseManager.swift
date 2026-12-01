import Foundation
import StoreKit

@MainActor
final class PurchaseManager: ObservableObject {
    private static let usedFreeSavesKey = "donglema.usedFreeLockScreenSaves"
    private static let cachedUnlockKey = "donglema.cachedUnlockForever"

    @Published private(set) var usedFreeSaves: Int
    @Published private(set) var isUnlockedForever: Bool
    @Published private(set) var unlockProduct: Product?
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false

    private var updatesTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        self.usedFreeSaves = defaults.integer(forKey: Self.usedFreeSavesKey)
        self.isUnlockedForever = AppConfig.personalUnlimitedMode || defaults.bool(forKey: Self.cachedUnlockKey)
        self.updatesTask = Task { [weak self] in
            await self?.listenForTransactions()
        }
        Task { [weak self] in
            await self?.loadProducts()
            await self?.refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    var remainingFreeSaves: Int {
        max(0, AppConfig.freeLockScreenSaveLimit - usedFreeSaves)
    }

    var canSaveLockScreen: Bool {
        isUnlockedForever || remainingFreeSaves > 0
    }

    var formattedUnlockPrice: String {
        unlockProduct?.displayPrice ?? "¥18.00"
    }

    func recordSuccessfulLockScreenSave() {
        guard !isUnlockedForever else { return }
        usedFreeSaves = min(AppConfig.freeLockScreenSaveLimit, usedFreeSaves + 1)
        UserDefaults.standard.set(usedFreeSaves, forKey: Self.usedFreeSavesKey)
    }

    func loadProducts() async {
        do {
            let products = try await Product.products(for: [AppConfig.unlockForeverProductID])
            if let first = products.first {
                self.unlockProduct = first
            }
        } catch {
            // Keep default placeholder price until StoreKit responds
        }
    }

    func refreshEntitlements() async {
        if AppConfig.personalUnlimitedMode {
            setUnlocked(true)
            return
        }
        var entitled = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == AppConfig.unlockForeverProductID,
               transaction.revocationDate == nil {
                entitled = true
                break
            }
        }
        setUnlocked(entitled)
    }

    func purchaseUnlockForever() async throws {
        if unlockProduct == nil {
            await loadProducts()
        }
        guard let product = unlockProduct else {
            throw PurchaseError.productUnavailable
        }
        isPurchasing = true
        defer { isPurchasing = false }

        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            let transaction = try verify(verification)
            setUnlocked(true)
            await transaction.finish()
        case .userCancelled:
            throw PurchaseError.cancelled
        case .pending:
            throw PurchaseError.pending
        @unknown default:
            throw PurchaseError.unknown
        }
    }

    func restorePurchases() async throws {
        isRestoring = true
        defer { isRestoring = false }

        try await AppStore.sync()
        await refreshEntitlements()
        if !isUnlockedForever {
            throw PurchaseError.noPurchaseFound
        }
    }

    private func listenForTransactions() async {
        for await result in Transaction.updates {
            if case .verified(let transaction) = result,
               transaction.productID == AppConfig.unlockForeverProductID {
                setUnlocked(transaction.revocationDate == nil)
                await transaction.finish()
            }
        }
    }

    private func setUnlocked(_ unlocked: Bool) {
        self.isUnlockedForever = unlocked
        UserDefaults.standard.set(unlocked, forKey: Self.cachedUnlockKey)
    }

    private func verify<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let safe):
            return safe
        case .unverified:
            throw PurchaseError.failedVerification
        }
    }
}

enum PurchaseError: LocalizedError {
    case productUnavailable
    case cancelled
    case pending
    case failedVerification
    case noPurchaseFound
    case unknown

    var errorDescription: String? {
        switch self {
        case .productUnavailable:
            return "商品信息暂时无法加载，请检查网络后重试。"
        case .cancelled:
            return "Request Canceled"
        case .pending:
            return "购买正在等待系统确认，请稍候查看。"
        case .failedVerification:
            return "购买凭证校验失败。"
        case .noPurchaseFound:
            return "当前 Apple 账户下未找到永久解锁记录。"
        case .unknown:
            return "发生未知购买错误，请稍后重试。"
        }
    }
}
