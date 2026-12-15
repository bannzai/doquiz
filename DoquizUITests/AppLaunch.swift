import XCTest

/// 前のテストのアプリを終わらせる要求の後に、終わったことが XCTest に届くまで待つ上限 (秒)。
///
/// XCTest の `terminate()` は 60 秒で待つのをやめて「Failed to terminate」でテストを落とす。
/// CI で落ちた 2 回では、アプリは終わらせる要求から数秒で終わっていたのに、終わったことが XCTest に届いたのは要求から
/// 約 72 秒後 (run 46416306746 の attempt 1) と約 91 秒後 (run 44800826580 の attempt 1) だった。
/// `terminate()` の 60 秒に足して要求から 120 秒まで待てば、長い方の 91 秒にも約 30 秒の余りが残るため 60 秒にする。
let previousAppTerminationWaitTimeout: TimeInterval = 60

/// アプリを起動させた後に、起動したことと画面の要素を読めるようになったことが XCTest に届くまで待つ上限 (秒)。
///
/// XCTest の `launch()` は、起動したことが届くのを待ちきれないと「does not have a process ID」などでテストを落とす。
/// CI で落ちた run では、アプリは起動の要求から数秒で起動していたのに、起動したことが XCTest に届いたのは要求から
/// 47〜147 秒後 (run 44465747452・44492318049・44800826580・45610433751・45812510125・49257552132・49330363031 の separated-ui-tests) で、
/// 一番遅い 1 回は約 377 秒後 (run 49330363031 の other-tests。`launch()` はそのうち約 200 秒で落ちた) だった。
/// `launch()` が落ちるまでの約 200 秒に足して 500 秒まで待てば、一番遅い 377 秒にも 2 分の余りが残るため 300 秒にする。
/// 遅れが無い時は届いた時点で待ち終わるため、テストの時間は延びない。
let delayedLaunchNotificationWaitTimeout: TimeInterval = 300

/// 起動したことか、画面の要素を読めるようになったことが XCTest に遅れて届いた時に、`launch()` が落とす失敗の文言。
///
/// - `does not have a process ID`: 起動したこと (アプリの pid) が届かなかった
/// - `has not loaded accessibility`: 画面の要素を読めるようになったこと (アクセシビリティの読み込み) が届かなかった
///   (run 49257552132 では、アプリの起動から約 100 秒後に届いた)
/// - `Timed out while launching application`: 起動の要求から起動したことが届くまでが長すぎた (run 44465747452)
/// - `Failed to get background assertion`: アプリの状態を XCTest に知らせる Simulator の runningboardd の応答が遅れた
///   (run 44034151500・44451564597・44671089717。手元の Simulator で runningboardd を止めると、`launch()` と要素の問い合わせがこの文言で落ちた)
let delayedLaunchNotificationIssueDescriptions = [
    "does not have a process ID",
    "has not loaded accessibility",
    "Timed out while launching application",
    "Failed to get background assertion",
]

/// アプリを、端末に書き込まないメモリ内の保存先で起動して返す。
///
/// UI テストが端末の保存データに触れないよう、起動の引数 `-uiTestInMemoryStore` を渡す (`.claude/rules/swiftdata.md`)。
/// 保存先は起動のたびに空で始まるため、テストは前のテストの保存データに依らない。
/// 起動の前に、前のテストで起動したまま残っているアプリを `terminatePreviousApp(app:)` で終わらせ、
/// `launchWaitingForDelayedNotifications(app:)` で起動する。
@MainActor
func launchAppWithInMemoryStore() -> XCUIApplication {
    let app = XCUIApplication()
    terminatePreviousApp(app: app)
    app.launchArguments.append("-uiTestInMemoryStore")
    launchWaitingForDelayedNotifications(app: app)
    return app
}

/// `app` を起動し、起動したことと画面の要素を読めるようになったことが XCTest に届くまで、`timeout` 秒まで待つ。
///
/// GitHub Actions の runner の Simulator では、アプリが起動していても、そのことが XCTest に届くのが `launch()` の待ちより遅れることがある
/// (`delayedLaunchNotificationWaitTimeout` の根拠の run)。その時の `launch()` の失敗
/// (`delayedLaunchNotificationIssueDescriptions` の文言) だけを想定した失敗として扱い、待ち続ける。
/// `timeout` 秒待っても届かない時は、アプリが本当に起動していないため、テストを落とす。
@MainActor
func launchWaitingForDelayedNotifications(app: XCUIApplication, timeout: TimeInterval = delayedLaunchNotificationWaitTimeout) {
    let options = XCTExpectedFailure.Options()
    // 遅れが無く `launch()` が落ちなかった時も、テストを落とさない。
    options.isStrict = false
    options.issueMatcher = { issue in
        delayedLaunchNotificationIssueDescriptions.contains { issue.compactDescription.contains($0) }
    }
    XCTExpectFailure("起動したことが XCTest に届くのが遅れると、アプリが起動していても launch() が落ちるため", options: options) {
        app.launch()
    }
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: timeout), "起動したアプリが前面で動いていることが届かなかった (状態: \(app.state.rawValue))")
    XCTExpectFailure("画面の要素を読めるようになったことが XCTest に届くのが遅れると、要素の問い合わせが落ちるため", options: options) {
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: timeout), "起動したアプリの画面の要素を読めなかった")
    }
}

/// 前のテストで起動したまま残っている `app` を終わらせ、終わったことが XCTest に届くまで待つ。
///
/// GitHub Actions の runner の Simulator では、アプリが終わってから、終わったことが XCTest に届くまでに 60 秒を超えることがある
/// (`previousAppTerminationWaitTimeout` の根拠の run)。その時の `terminate()` の「Failed to terminate」だけを想定した失敗として扱い、
/// 終わったと分かるまで `previousAppTerminationWaitTimeout` 秒まで待つ。待っても終わらない時は、アプリが本当に終わっていないため、テストを落とす。
@MainActor
func terminatePreviousApp(app: XCUIApplication) {
    let options = XCTExpectedFailure.Options()
    // アプリが 60 秒のうちに終わり「Failed to terminate」が出なかった時も、テストを落とさない。
    options.isStrict = false
    options.issueMatcher = { issue in issue.compactDescription.contains("Failed to terminate") }
    XCTExpectFailure("終わったことが XCTest に届くのが遅れると、アプリが終わっていても terminate() が 60 秒で落ちるため", options: options) {
        app.terminate()
    }
    XCTAssertTrue(
        app.wait(for: .notRunning, timeout: previousAppTerminationWaitTimeout),
        "前のテストのアプリが終わらなかった (状態: \(app.state.rawValue))"
    )
}
