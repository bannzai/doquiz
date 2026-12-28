import RevenueCat
import StoreKitTest
import Testing

@testable import Doquiz

extension StoreKitTests {
    /// 配るアプリが購入に使う `RevenueCatPurchaseService` で、商品の取得とトライアルの対象かを確かめる。
    ///
    /// iOS 27.3 より前の iOS Simulator では、アプリを入れた後の最初のプロセスで購入が返らずに止まる
    /// (iOS 27.2 で実測: https://github.com/bannzai/doquiz/actions/runs/52222047153 。
    /// 27.3 のリリースノートに、`SKTestSession` を使うアプリの最初の起動で StoreKit Test の呼び出しが止まる不具合を直したとある: https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27_3-release-notes )。
    /// 購入をしないこの suite を先に別のプロセスで動かすと、`StoreKitPurchaseTests` の購入が止まらない。
    @Suite(.timeLimit(storeKitTestTimeLimit))
    struct StoreKitProductTests {
        /// 利用者に出す商品の、値段の表示とトライアルの長さが、`Doquiz.storekit` の内容と同じ。
        @Test
        func 三つの商品を値段とトライアルつきで取得できる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()

            let packages = try await RevenueCatPurchaseService().packages()

            #expect(
                packages.map(\.storeProduct.productIdentifier) == [
                    "doquiz_premium_monthly_500yen", "doquiz_premium_annual_5000yen", "doquiz_premium_lifetime_20000yen",
                ])
            #expect(packages.map(\.storeProduct.localizedPriceString) == ["¥500", "¥5,000", "¥20,000"])
            #expect(packages.map(\.storeProduct.introductoryDiscount?.paymentMode) == [.freeTrial, .freeTrial, nil])
            #expect(
                packages.map(\.storeProduct.introductoryDiscount?.subscriptionPeriod) == [
                    SubscriptionPeriod(value: 1, unit: .week), SubscriptionPeriod(value: 1, unit: .week), nil,
                ])
        }

        /// トライアルが付かない買い切りは、対象外ではなく、トライアルが無い商品と判定される。
        @Test
        func まだ購入していない利用者は月額と年額のトライアルの対象になる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()

            let packages = try await RevenueCatPurchaseService().packages()

            let introEligibilityStatuses = await RevenueCatPurchaseService().introEligibilityStatuses(packages: packages)
            #expect(packages.map { introEligibilityStatuses[$0] } == [.eligible, .eligible, .noIntroOfferExists])
        }
    }
}
