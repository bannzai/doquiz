import Foundation
import RevenueCat
import StoreKitTest
import Testing

@testable import Doquiz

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
/// 公開 SDK キーが無いビルド (`Secrets.xcconfig` が無い) ではテストを失敗させる。RevenueCat のサーバーに Sandbox の利用者を作る。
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
