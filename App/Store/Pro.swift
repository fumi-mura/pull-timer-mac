import Foundation
import Observation
import StoreKit
import os

/// Pull Timer Pro(買い切り)。購入済みなら Pro の機能が使える。
/// Pro の機能はどれも `isPurchased` だけを見る(`Preferences` の `active…` を通す)。
/// 状態はメインスレッドでだけ変える。
@Observable
final class Pro: @unchecked Sendable {
    static let shared = Pro()
    /// App Store Connect の商品 ID(非消耗型)
    static let productID = "com.fumi.pulltimer.mac.pro"

    /// 購入済みか(試しの切り替えで決めていれば、そちら)
    var isPurchased: Bool {
        if canTry, let tryPurchased { return tryPurchased }
        return storePurchased
    }

    /// ストアで確かめた結果。起動してすぐ使えるよう、最後に確かめた結果を覚えておく
    private(set) var storePurchased: Bool {
        didSet { defaults.set(storePurchased, forKey: Self.purchasedKey) }
    }

    /// 試しの切り替え: 購入の状態をこの値にする(nil ならストアのとおり)。ペイウォールや鍵の出方を試すため。
    /// 効くのは `canTry` のときだけ
    var tryPurchased: Bool? {
        didSet {
            if let tryPurchased {
                defaults.set(tryPurchased, forKey: Self.tryPurchasedKey)
            } else {
                defaults.removeObject(forKey: Self.tryPurchasedKey)
            }
        }
    }
    private static let tryPurchasedKey = "debugProPurchased"

    /// 試しの切り替えが使えるか。Debug ビルドと、Xcode や TestFlight(本物のお金が動かない所)で動いているときだけ。
    /// App Store から入れたアプリでは使えないので、誰も無料で Pro を開けられない
    private(set) var canTry: Bool

    /// ストアの商品(値段の表示に使う)。読めていなければ nil
    private(set) var product: Product?
    /// 購入・復元の途中
    private(set) var isBusy = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var updates: Task<Void, Never>?
    private static let purchasedKey = "proPurchased"

    init(defaults: UserDefaults = .standard, purchased: Bool? = nil) {
        self.defaults = defaults
        storePurchased = purchased ?? defaults.bool(forKey: Self.purchasedKey)
        #if DEBUG
        canTry = true
        #else
        canTry = false
        #endif
        // 状態を決めて作ったとき(テスト)は、試しの切り替えを読まない
        if purchased == nil, defaults.object(forKey: Self.tryPurchasedKey) != nil {
            tryPurchased = defaults.bool(forKey: Self.tryPurchasedKey)
        }
    }

    /// 起動時に呼ぶ。今の権利を確かめ、ほかの Mac での購入や返金の知らせを待つ
    func start() {
        updates = Task { @MainActor [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { @MainActor [weak self] in
            await self?.checkCanTry()
            await self?.refresh()
            await self?.loadProduct()
        }
    }

    /// Xcode や TestFlight で動いているなら、試しの切り替えを使えるようにする
    @MainActor
    private func checkCanTry() async {
        guard !canTry else { return }
        if case .verified(let app) = try? await AppTransaction.shared, app.environment != .production {
            canTry = true
        }
    }

    @MainActor
    func loadProduct() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
        } catch {
            Log.app.error("load product: \(String(describing: error), privacy: .public)")
        }
    }

    /// 持っている権利から、購入済みかを決め直す(返金されたら外れる。家族共有も含む)
    @MainActor
    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        if owned != storePurchased { storePurchased = owned }
    }

    /// 買う。購入済みになったかを返す(取り消し・保留・失敗なら false)
    @MainActor
    @discardableResult
    func purchase() async -> Bool {
        guard !isBusy else { return isPurchased }
        isBusy = true
        defer { isBusy = false }
        if product == nil { await loadProduct() }
        guard let product else { return false }
        do {
            if case .success(let verification) = try await product.purchase(),
               case .verified(let transaction) = verification {
                await transaction.finish()
                storePurchased = true
                // 試しの切り替えで「無料」にしていても、買えたら買った流れを見せる
                tryPurchased = nil
            }
        } catch {
            Log.app.error("purchase: \(String(describing: error), privacy: .public)")
        }
        return isPurchased
    }

    /// 購入を復元する(App Store と同期して、権利を確かめ直す)
    @MainActor
    func restore() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await AppStore.sync()
        } catch {
            Log.app.error("restore: \(String(describing: error), privacy: .public)")
        }
        await refresh()
    }
}
