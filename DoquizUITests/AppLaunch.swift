import XCTest

/// 前のテストのアプリを終わらせる要求の後に、終わったことが XCTest に届くまで待つ上限 (秒)。
///
/// XCTest の `terminate()` は 60 秒で待つのをやめて「Failed to terminate」でテストを落とす。
/// CI で落ちた 2 回では、アプリは終わらせる要求から数秒で終わっていたのに、終わったことが XCTest に届いたのは要求から
/// 約 72 秒後 (run 46416306746 の attempt 1) と約 91 秒後 (run 44800826580 の attempt 1) だった。
/// `terminate()` の 60 秒に足して要求から 120 秒まで待てば、長い方の 91 秒にも約 30 秒の余りが残るため 60 秒にする。
let previousAppTerminationWaitTimeout: TimeInterval = 60

/// アプリを、端末に書き込まないメモリ内の保存先で起動して返す。
///
/// UI テストが端末の保存データに触れないよう、起動の引数 `-uiTestInMemoryStore` を渡す (`.claude/rules/swiftdata.md`)。
/// 保存先は起動のたびに空で始まるため、テストは前のテストの保存データに依らない。
/// 起動の前に、前のテストで起動したまま残っているアプリを `terminatePreviousApp(app:)` で終わらせる。
@MainActor
func launchAppWithInMemoryStore() -> XCUIApplication {
    let app = XCUIApplication()
    terminatePreviousApp(app: app)
    app.launchArguments.append("-uiTestInMemoryStore")
    app.launch()
    return app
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
