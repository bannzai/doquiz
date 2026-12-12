import StoreKit
import SwiftUI

/// このアプリがどの配り方で入っているか。開発者メニューの入口と、フィードバックの動画を残すかを決めるのに使う。
///
/// 配り方は起動のたびに App Store の署名した情報から見分け、保存しない (TestFlight のビルドの上に App Store のビルドを入れた時に、
/// 前の見分けの結果を引き継がないため)。
nonisolated enum AppDistribution {
    /// 開発用のビルド (DEBUG)。Xcode から入れたビルドと、CI と iOS Simulator のビルド。
    case development
    /// TestFlight で配ったビルド。
    case testFlight
    /// App Store で配ったビルド。配り方を見分けられなかった時と、見分けている途中もこれとして扱う。
    case appStore
}

/// このビルドが開発用のビルド (`hasDeveloperMenu`) か `isDevelopmentBuild` と、App Store が署名したアプリの情報の環境 `appTransactionEnvironment` から、配り方を返す。
///
/// - DEBUG のビルドは、署名の環境によらず開発用のビルド
/// - 署名の環境が sandbox の時は TestFlight。TestFlight で入れたアプリは常に sandbox で動く
///   (出典: https://developer.apple.com/documentation/storekit/testing-at-all-stages-of-development-with-xcode-and-the-sandbox の
///   「Apps that you download from TestFlight always run in the sandbox environment.」)
/// - 署名の環境が production の時と、ほかの値 (Xcode の StoreKit のテスト) の時と、署名の情報を取れなかった時 (nil) は App Store。
///   見分けられない時は開発者メニューを出さない側に倒す (issue https://github.com/bannzai/doquiz/issues/187 の「手段を選ぶ時の制約」)
func appDistribution(isDevelopmentBuild: Bool, appTransactionEnvironment: AppStore.Environment?) -> AppDistribution {
    if isDevelopmentBuild {
        return .development
    }
    return appTransactionEnvironment == .sandbox ? .testFlight : .appStore
}

/// 配り方 `appDistribution` で、開発者メニューの入口を出すか。App Store で配ったビルドだけ出さない。
func showsDeveloperMenu(appDistribution: AppDistribution) -> Bool {
    appDistribution != .appStore
}

/// 起動した直後の、見分ける前の配り方。DEBUG のビルドは見分けを待たずに開発用のビルド、ほかは見分けるまで App Store として扱う。
///
/// DEBUG のビルドで見分けを待たないのは、起動した直後の最初の画面から開発者メニューの入口を出すため (UI テストが起動の直後に入口を押す)。
let appDistributionBeforeLoading = appDistribution(isDevelopmentBuild: hasDeveloperMenu, appTransactionEnvironment: nil)

/// このアプリの配り方を、App Store が署名したアプリの情報 (`AppTransaction.shared`) から見分けて返す。
///
/// 署名の情報を取れない時 (App Store にサインインしていない・通信できない等。出典: https://developer.apple.com/documentation/storekit/apptransaction/shared ) と、
/// 署名を確かめられなかった時は、App Store として扱う (`appDistribution`)。DEBUG のビルドでは署名の情報を取らない。
func loadAppDistribution() async -> AppDistribution {
    guard !hasDeveloperMenu else {
        return .development
    }
    guard case .verified(let appTransaction) = try? await AppTransaction.shared else {
        return appDistribution(isDevelopmentBuild: false, appTransactionEnvironment: nil)
    }
    return appDistribution(isDevelopmentBuild: false, appTransactionEnvironment: appTransaction.environment)
}

extension EnvironmentValues {
    /// このアプリの配り方。アプリの入口の画面 (`ContentView`) が見分けて中の画面に渡す。
    /// 既定を App Store にしているのは、見分けていない画面で開発者メニューとフィードバックを出さない側に倒すため。
    @Entry var appDistribution = AppDistribution.appStore
}
