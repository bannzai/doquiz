import SwiftData
import SwiftUI

/// doquiz のアプリ本体の入口。
@main
struct DoquizApp: App {
    /// アプリで 1 つだけ作る、端末内の保存先。
    private let modelContainer: ModelContainer
    /// アプリの設定 (同意済みか等) を読み書きする UserDefaults。画面の `@AppStorage` は全部これを使う。
    private let userDefaults: UserDefaults
    /// これまでに無料で始めた読書の回数。画面には environment で渡す。
    private let freeReadingStartCount: FreeReadingStartCount
    /// 開発者メニューで保存する、問いを作るモデルの API キーの保存先。
    private let quizModelAPIKeyStore: QuizModelAPIKeyStore
    /// フィードバックの動画を置くディレクトリ。画面には environment で渡す。
    private let feedbackRecordingsDirectoryURL: URL

    /// 端末内の保存先を開いてアプリを始める。
    ///
    /// 保存先を開けない時は、本も読書の記録も読み書きできず続けられないため、エラーの内容を残してアプリを止める。
    init() {
        let isStoredInMemoryOnly = isModelContainerStoredInMemoryOnly(launchArguments: ProcessInfo.processInfo.arguments)
        userDefaults = makeAppUserDefaults(isStoredInMemoryOnly: isStoredInMemoryOnly)
        #if DEBUG
            // UI テストの起動では、端末内のモデルが使えるかを実物で確かめず、偽物の「使える」から始める。
            // GitHub Actions の iOS Simulator で実物が何を返すかを確かめておらず、使えないと返ると「読書を始める」を押す UI テストが全部落ちるため。
            // 使えない状態は、UI テストが開発者メニューで切り替えて作る。
            if isStoredInMemoryOnly {
                userDefaults.set(DeveloperMenuQuizAvailability.available.rawValue, forKey: developerMenuQuizAvailabilityKey)
            }
        #endif
        // UI テストの起動 (メモリ内の保存先の起動) と単体テストの起動では、RevenueCat の SDK を初期化しない。
        // テストが RevenueCat と通信せず、購入の画面を偽の購入だけで確かめるため。
        if !isStoredInMemoryOnly, !isLaunchedAsUnitTestHost(environment: ProcessInfo.processInfo.environment) {
            configureRevenueCat(
                publicAPIKey: revenueCatPublicAPIKey(
                    infoDictionaryValue: Bundle.main.object(forInfoDictionaryKey: revenueCatPublicAPIKeyInfoDictionaryKey)
                )
            )
        }
        // UI テストの起動と単体テストの起動では、端末の Keychain に触れず、0 回から始まるメモリ内の保存先を使う
        // (UI テストが起動のたびに同じ回数から始まり、端末に回数を残さないため。保存データと UserDefaults と同じ扱い)。
        freeReadingStartCount = FreeReadingStartCount(
            store: isStoredInMemoryOnly || isLaunchedAsUnitTestHost(environment: ProcessInfo.processInfo.environment)
                ? makeInMemoryFreeReadingStartCountStore()
                : makeAppFreeReadingStartCountStore(userDefaults: userDefaults)
        )
        // UI テストの起動と単体テストの起動では、端末の Keychain に触れず、キーの無いメモリ内の保存先を使う
        // (CI の Simulator のアプリは Keychain を使えず、errSecMissingEntitlement (-34018) を返すため。無料の回数の保存先と同じ扱い)。
        quizModelAPIKeyStore =
            isStoredInMemoryOnly || isLaunchedAsUnitTestHost(environment: ProcessInfo.processInfo.environment)
            ? makeInMemoryQuizModelAPIKeyStore()
            : makeKeychainQuizModelAPIKeyStore(keychainService: quizModelAPIKeyKeychainService)
        // UI テストの起動と単体テストの起動では、端末の Application Support に触れず、起動ごとの一時ディレクトリに動画を置く
        // (UI テストが起動のたびに動画の無い状態から始まり、端末に動画を残さないため。保存データと同じ扱い)。
        feedbackRecordingsDirectoryURL =
            isStoredInMemoryOnly || isLaunchedAsUnitTestHost(environment: ProcessInfo.processInfo.environment)
            ? makeTestLaunchFeedbackRecordingsDirectoryURL()
            : appFeedbackRecordingsDirectoryURL
        do {
            modelContainer = try makeModelContainer(isStoredInMemoryOnly: isStoredInMemoryOnly)
        } catch {
            fatalError("端末内の保存先を開けませんでした: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                // App Store のスクリーンショットを撮る起動では、アプリの画面の代わりにスクリーンショットの画面を出す。
                // 開発者メニューではなく起動の引数で切り替えるのは、起動した直後の最初の画面をスクリーンショットの画面にするため。
                if let page = appStoreScreenshotPage(launchArguments: ProcessInfo.processInfo.arguments) {
                    AppStoreScreenshotView(page: page)
                } else {
                    appContent
                }
            #else
                appContent
            #endif
        }
        .modelContainer(modelContainer)
    }

    /// アプリの画面。アプリの設定と無料で始めた読書の回数を渡した `ContentView`。
    private var appContent: some View {
        ContentView()
            .defaultAppStorage(userDefaults)
            .environment(freeReadingStartCount)
            .environment(quizModelAPIKeyStore)
            .environment(\.feedbackRecordingsDirectoryURL, feedbackRecordingsDirectoryURL)
    }
}
