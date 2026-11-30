import XCTest

/// issue-123 の確認用の一時的な UI テスト (break-check ブランチだけに置き、PR には入れない)。
///
/// CI の step が裏で動かす見張り (`.github/workflows/ci.yml` の Test の step) が、テストの置いた印のファイルを見つけると、
/// Simulator の runningboardd を印の秒数だけ止める (SIGSTOP)。アプリが終わったことが XCTest に届くのを遅らせ、
/// CI で起きた「Failed to terminate」の場面を作る。
final class TerminationDelayProbeTests: XCTestCase {
    /// 印のファイルを置き、見張りが拾って消すまで待つ。`seconds` は runningboardd を止める秒数。
    private func freezeRunningboardd(seconds: Int) {
        let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("issue123-freeze-\(seconds)")
        XCTAssertNoThrow(try Data().write(to: marker))
        let deadline = Date().addingTimeInterval(20)
        while FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "見張りが印を拾わなかった")
    }

    /// 次のテストのために、止めたアプリが終わったと分かるまで待つ。
    @MainActor
    private func waitPreviousAppNotRunning() {
        XCTAssertTrue(XCUIApplication().wait(for: .notRunning, timeout: 200))
    }

    /// 想定した失敗として包んだ UI 操作の失敗の後も、テストの続きが動く (直した起動がこの形に頼るため)。
    @MainActor
    func test0_想定した失敗として包んだUI操作の失敗の後も続きが動く() {
        let app = launchAppWithInMemoryStore()
        var reachedAfterFailure = false
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { _ in true }
        XCTExpectFailure("無い要素を押すと落ちるはず", options: options) {
            app.buttons["issue123_nonexistent"].tap()
        }
        reachedAfterFailure = true
        XCTAssertTrue(reachedAfterFailure)
        XCTAssertTrue(app.buttons["book_registration_entrance"].exists)
    }

    /// 直す前の起動 (`XCUIApplication().launch()` だけ) は、終わったことが 75 秒届かないと「Failed to terminate」で落ちる。
    @MainActor
    func test1_直す前の起動は終わったことが60秒を超えて届かないと落ちる() {
        _ = launchAppWithInMemoryStore()
        freezeRunningboardd(seconds: 75)
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { issue in issue.compactDescription.contains("Failed to terminate") }
        XCTExpectFailure("直す前の起動は落ちるはず", options: options) {
            let app = XCUIApplication()
            app.launchArguments.append("-uiTestInMemoryStore")
            app.launch()
        }
        waitPreviousAppNotRunning()
    }

    /// 直した起動 (`launchAppWithInMemoryStore()`) は、終わったことが 75 秒届かなくても起動する。
    @MainActor
    func test2_直した起動は終わったことが60秒を超えて届かなくても起動する() {
        _ = launchAppWithInMemoryStore()
        freezeRunningboardd(seconds: 75)
        XCTAssertTrue(launchAppWithInMemoryStore().buttons["book_registration_entrance"].waitForExistence(timeout: 30))
    }

    /// 直した起動でも、終わったことが待つ上限 (計 120 秒) を超えて届かない時は落ちる。
    @MainActor
    func test3_直した起動でも終わったことが上限を超えて届かないと落ちる() {
        _ = launchAppWithInMemoryStore()
        freezeRunningboardd(seconds: 150)
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { issue in
            issue.compactDescription.contains("前のテストのアプリが終わらなかった")
                || issue.compactDescription.contains("Failed to terminate")
        }
        XCTExpectFailure("上限を超えると落ちるはず", options: options) {
            _ = launchAppWithInMemoryStore()
        }
        waitPreviousAppNotRunning()
    }
}
