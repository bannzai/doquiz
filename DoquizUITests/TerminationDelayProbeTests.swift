import XCTest

/// issue-123 の確認用の一時的な UI テスト (break-check ブランチだけに置き、PR には入れない)。
///
/// SIGTERM を受けてから `<秒>` 後に終わるアプリを起動しておき、次の起動が「Failed to terminate」で落ちるかを確かめる。
/// 期待どおりに落ちる確認は XCTExpectFailure (strict) で包み、期待どおりなら通る形にする。
final class TerminationDelayProbeTests: XCTestCase {
    /// SIGTERM の後 `seconds` 秒で終わるアプリを起動し、画面が出るまで待つ。
    @MainActor
    private func launchDelayedExitApp(seconds: Int) {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestInMemoryStore", "-issue123DelayExitOnSIGTERM", String(seconds)]
        app.launch()
        XCTAssertTrue(app.buttons["book_registration_entrance"].waitForExistence(timeout: 30))
    }

    /// 直す前の起動 (`XCUIApplication().launch()` だけ) は、70 秒後に終わるアプリの後で「Failed to terminate」で落ちる。
    @MainActor
    func test1_直す前の起動は終わるのが60秒を超えると落ちる() {
        launchDelayedExitApp(seconds: 70)
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { issue in issue.compactDescription.contains("Failed to terminate") }
        XCTExpectFailure("直す前の起動は落ちるはず", options: options) {
            let app = XCUIApplication()
            app.launchArguments.append("-uiTestInMemoryStore")
            app.launch()
        }
        // 次のテストのために、70 秒後のアプリが終わるのを待つ。
        XCTAssertTrue(XCUIApplication().wait(for: .notRunning, timeout: 60))
    }

    /// 直した起動 (`launchAppWithInMemoryStore()`) は、70 秒後に終わるアプリの後でも落ちずに起動する。
    @MainActor
    func test2_直した起動は終わるのが60秒を超えても起動する() {
        launchDelayedExitApp(seconds: 70)
        XCTAssertTrue(launchAppWithInMemoryStore().buttons["book_registration_entrance"].waitForExistence(timeout: 30))
    }

    /// 直した起動でも、終わらないアプリの後では落ちる (待つ上限で落ちる)。
    @MainActor
    func test3_直した起動でも終わらないアプリの後では落ちる() {
        launchDelayedExitApp(seconds: 100_000)
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { issue in issue.compactDescription.contains("前のテストのアプリが終わらなかった") }
        XCTExpectFailure("終わらないアプリの後では落ちるはず", options: options) {
            _ = launchAppWithInMemoryStore()
        }
    }
}
