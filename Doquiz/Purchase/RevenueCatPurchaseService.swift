import Foundation
import RevenueCat

/// RevenueCat の公開 SDK キーを入れている、Info.plist のキー。
///
/// 値はビルド設定 `REVENUECAT_PUBLIC_API_KEY_IOS` (`Doquiz.xcconfig` と git 管理外の `Secrets.xcconfig`) からビルド時に入る。
let revenueCatPublicAPIKeyInfoDictionaryKey = "REVENUECAT_PUBLIC_API_KEY_IOS"

/// 購入した利用者に付く、RevenueCat の entitlement の識別子。RevenueCat のプロジェクトの設定と同じ値にする。
let revenueCatPremiumEntitlementIdentifier = "premium"

/// 利用者に出す商品をまとめた、RevenueCat の offering の識別子。RevenueCat のプロジェクトの設定と同じ値にする。
let revenueCatOfferingIdentifier = "default"

/// RevenueCat の SDK を初期化していない (公開 SDK キーが無い) のに、購入の処理を呼んだことを表す error。
struct RevenueCatNotConfiguredError: Error {}

/// Info.plist から読んだ値 `infoDictionaryValue` から、RevenueCat の公開 SDK キーを返す。
///
/// 値が無い時・文字列でない時・空の時 (`Secrets.xcconfig` が無いビルド) は nil を返す。
func revenueCatPublicAPIKey(infoDictionaryValue: Any?) -> String? {
    guard let publicAPIKey = infoDictionaryValue as? String, !publicAPIKey.isEmpty else {
        return nil
    }
    return publicAPIKey
}

/// アプリが、単体テストを動かすために起動されたかを、プロセスの環境変数 `environment` から返す。
///
/// 単体テストはアプリの中で動き、Xcode がその起動に環境変数 `XCTestConfigurationFilePath` を渡す
/// (渡されることは `DoquizTests/PurchaseTests.swift` の単体テストが、実際の環境変数で確かめている)。
func isLaunchedAsUnitTestHost(environment: [String: String]) -> Bool {
    environment["XCTestConfigurationFilePath"] != nil
}

/// RevenueCat の SDK を、公開 SDK キー `publicAPIKey` で初期化する。アプリの入口で呼ぶ。
///
/// `publicAPIKey` が nil の時は初期化しない (購入の画面は、商品を取得できない時の表示になる)。初期化済みの時は何もしないため、何度呼んでも結果は同じ。
/// 利用者の識別子は渡さず、SDK が端末の中に作る匿名の識別子を使う
/// (https://www.revenuecat.com/docs/customers/identifying-customers )。本・本文・問い・回答は SDK に渡さない。
func configureRevenueCat(publicAPIKey: String?) {
    guard let publicAPIKey, !Purchases.isConfigured else {
        return
    }
    Purchases.configure(withAPIKey: publicAPIKey)
}

/// RevenueCat の SDK の購入 `purchase` (購入の後の購入の状態を返す) を実行して、購入の後の購入の状態を返す。
///
/// `purchase` が、利用者が取り消した時の error (`ErrorCode.purchaseCancelledError`) を投げた時は、`state` で取得した今の状態を返す。
/// 購入が保留になった時の error (`ErrorCode.paymentPendingError`) を投げた時は `PurchasePendingError` を投げる。ほかの error はそのまま投げる。
/// SDK は error を `NSError` (SDK の `PublicError`) で投げる。SDK から切り離して、SDK が投げる形の error で単体テストを書けるよう、関数にしている。
func revenueCatPurchaseState(
    purchase: () async throws -> PurchaseState,
    state: () async throws -> PurchaseState
) async throws -> PurchaseState {
    do {
        return try await purchase()
    } catch ErrorCode.purchaseCancelledError {
        // 取り消した時に customerInfo を取得できないと、SDK はこの error を投げる。
        return try await state()
    } catch ErrorCode.paymentPendingError {
        // App Store が購入を保留にした時 (保護者の承認待ち等)、SDK はこの error を投げる
        // (SDK 5.103.2 の `StoreKit2TransactionListener` が `.pending` の結果で `ErrorUtils.paymentDeferredError()` を投げる)。
        throw PurchasePendingError()
    }
}

/// RevenueCat の SDK を呼ぶ、実物の `PurchaseService`。
///
/// SDK を初期化していない時 (`configureRevenueCat(publicAPIKey:)` に nil を渡した時) は、どの処理も SDK を呼ばない。
///
/// 自分の中に状態を持たず (持たないことは `DoquizTests/PurchaseTests.swift` の単体テストが確かめている)、どの処理も `Purchases.shared` に問い合わせるため、
/// 画面ごとに作っても、購入の状態はアプリの中で 1 つになる。SDK 5.103.2 の `Purchases.shared` は、`Purchases.configure` が作った 1 つのインスタンス
/// (`private static let purchases`) を返し
/// (https://github.com/RevenueCat/purchases-ios-spm/blob/5.103.2/Sources/Purchasing/Purchases/Purchases.swift#L63-L79 )、
/// `configureRevenueCat(publicAPIKey:)` は初期化済みの時に作り直さない。ある画面での購入・復元の結果は、SDK 5.103.2 の
/// `PurchasesOrchestrator.handlePostReceiptResult` が端末の中の購入の情報 (`CustomerInfoManager.cache(customerInfo:appUserID:)`) に書き、
/// ほかの画面の `state()` は、SDK の既定の取り方 (`CacheFetchPolicy.cachedOrFetched`) で、その情報を読む。
struct RevenueCatPurchaseService: PurchaseService {
    /// RevenueCat の offering `revenueCatOfferingIdentifier` の商品を、offering の並びのまま返す。その offering が無い時は空の配列を返す。
    /// SDK を初期化していない時は `RevenueCatNotConfiguredError` を投げる。
    func packages() async throws -> [Package] {
        guard Purchases.isConfigured else {
            throw RevenueCatNotConfiguredError()
        }
        // offering が無い時に出す商品は無いため、空の配列にする (画面は商品を取得できない時の表示になる)。
        return try await Purchases.shared.offerings().offering(identifier: revenueCatOfferingIdentifier)?.availablePackages ?? []
    }

    /// SDK を初期化していない時は、どの商品も確かめられないため空の辞書を返す。
    func introEligibilityStatuses(packages: [Package]) async -> [Package: IntroEligibilityStatus] {
        guard Purchases.isConfigured else {
            return [:]
        }
        return await Purchases.shared.checkTrialOrIntroDiscountEligibility(packages: packages).mapValues(\.status)
    }

    /// SDK を初期化していない時は `RevenueCatNotConfiguredError` を、購入が保留になった時は `PurchasePendingError` を投げる。
    func purchase(package: Package) async throws -> PurchaseState {
        guard Purchases.isConfigured else {
            throw RevenueCatNotConfiguredError()
        }
        return try await revenueCatPurchaseState(
            purchase: {
                // 利用者が取り消した時、SDK は購入の前と同じ customerInfo を返すため、返す状態は変わらない。
                purchaseState(
                    premiumEntitlementInfo: try await Purchases.shared.purchase(package: package).customerInfo
                        .entitlements[revenueCatPremiumEntitlementIdentifier]
                )
            },
            state: state
        )
    }

    /// SDK を初期化していない時は `RevenueCatNotConfiguredError` を投げる。
    func restore() async throws -> PurchaseState {
        guard Purchases.isConfigured else {
            throw RevenueCatNotConfiguredError()
        }
        return purchaseState(
            premiumEntitlementInfo: try await Purchases.shared.restorePurchases().entitlements[revenueCatPremiumEntitlementIdentifier]
        )
    }

    /// SDK を初期化していない時は `RevenueCatNotConfiguredError` を投げる。
    func state() async throws -> PurchaseState {
        guard Purchases.isConfigured else {
            throw RevenueCatNotConfiguredError()
        }
        // 取り方は SDK の既定 (端末に持っている状態があれば古くても返す `CacheFetchPolicy.cachedOrFetched`) のままにする。
        // 毎回取り直す `.fetchCurrent` は、取り直しの結果だけを返し (SDK 5.103.2 の `CustomerInfoManager`)、
        // 通信できない時に、購入済みの利用者の状態を返せなくなるため。
        return purchaseState(
            premiumEntitlementInfo: try await Purchases.shared.customerInfo().entitlements[revenueCatPremiumEntitlementIdentifier]
        )
    }

    /// SDK が購入の情報を取り直すたびに (`Purchases.customerInfoStream`)、その時の購入の状態を流す。
    /// 受け取る側が受け取るのをやめると、SDK から受け取るのもやめる。SDK を初期化していない時は、何も流さずに終わる stream を返す。
    ///
    /// 初めに流れるのは、受け取り始めた時点で SDK が知っているいちばん新しい情報の状態。SDK 5.103.2 の `CustomerInfoManager.customerInfoStream` は
    /// 最後に知らせた情報 (`lastSentCustomerInfo`) を初めに流し、その情報は、`Purchases` が初期化の時に登録する監視があるため、
    /// このアプリが受け取っていない間も更新される。
    func stateUpdates() -> AsyncStream<PurchaseState> {
        guard Purchases.isConfigured else {
            return AsyncStream { $0.finish() }
        }
        return AsyncStream { continuation in
            let task = Task {
                for await customerInfo in Purchases.shared.customerInfoStream {
                    continuation.yield(purchaseState(premiumEntitlementInfo: customerInfo.entitlements[revenueCatPremiumEntitlementIdentifier]))
                }
                continuation.finish()
            }
            continuation.onTermination = { [task] _ in task.cancel() }
        }
    }
}
