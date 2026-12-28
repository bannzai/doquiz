import Foundation
import RevenueCat
import StoreKitTest
import Testing

@testable import Doquiz

/// StoreKit のテストの suite をすべて入れる親。
///
/// どのテストも StoreKit の購入の履歴と RevenueCat の今の利用者を作り直し、この 2 つはプロセスの中で共有されるため、別の suite のテストどうしも 1 件ずつ動かす。
@Suite(.serialized)
enum StoreKitTests {}

/// StoreKit のテスト 1 件が打ち切られるまでの時間。購入が返らずに止まった時に、job 全体の時間切れを待たずに失敗させるためのもの。
///
/// 実測で最も長いテストは約 17 秒 (https://github.com/bannzai/doquiz/actions/runs/52227621028 )。RevenueCat のサーバーの応答が遅い時の余りを持たせた値。
let storeKitTestTimeLimit: TimeLimitTrait.Duration = .minutes(2)

/// App Store の代わりに `Doquiz.storekit` の商品で購入を処理する、StoreKit のテストの session を始めて返す。購入の履歴は空で、購入の確認の画面は出さない。
///
/// 呼ぶ側は、返した session をテストが終わるまで残す (解放した後も StoreKit がこの設定で動くかは確かめていない)。
func startStoreKitTestSession() throws -> SKTestSession {
    let session = try SKTestSession(configurationFileNamed: "Doquiz")
    session.resetToDefaultState()
    session.clearTransactions()
    session.disableDialogs = true
    return session
}

/// RevenueCat の SDK を、アプリと同じ公開 SDK キーで初期化して、アプリを初めて入れた端末と同じ状態 (購入の履歴に結び付いていない匿名の利用者) にする。
///
/// 公開 SDK キーが無いビルド (`Secrets.xcconfig` が無い) ではテストを失敗させる。呼ぶたびに RevenueCat の project に利用者が 2 人増える。
/// 購入は Sandbox の扱いになり、売上のグラフには本番の購入だけが出る (https://www.revenuecat.com/docs/dashboard-and-metrics/charts )。
/// 利用者には Sandbox と本番の区別が無く、Overview の New Customers と Active Customers にはテストの利用者も数えられる (https://www.revenuecat.com/docs/test-and-launch/sandbox )。
func startAsNewRevenueCatCustomer() async throws {
    configureRevenueCat(
        publicAPIKey: try #require(
            revenueCatPublicAPIKey(infoDictionaryValue: Bundle.main.object(forInfoDictionaryKey: revenueCatPublicAPIKeyInfoDictionaryKey)),
            "RevenueCat の公開 SDK キーが無い。scripts/write-secrets-xcconfig.sh で Secrets.xcconfig を作ってからビルドする"
        ) as String
    )
    // SDK は、匿名の利用者のままでは logOut できず (`ErrorCode.logOutAnonymousUserError`)、logOut が新しい匿名の利用者を作るため、先に使い捨ての識別子で logIn する。
    _ = try await Purchases.shared.logIn("doquiz-storekit-test-\(UUID().uuidString)")
    _ = try await Purchases.shared.logOut()
}
