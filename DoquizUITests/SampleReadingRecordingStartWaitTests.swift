import XCTest
import notify

/// 見本の読書の画面が、録画の始まりの合図が来ない時は上限の秒数まで待ってから、合図が来た時は上限より前に待ち終えることを確かめる UI テスト。
///
/// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) は `SampleReadingTests` だけを動かすため、このテストは録画の workflow の外の CI でだけ動く。
/// 合図はこのテストが自分で送る時だけ届く。
final class SampleReadingRecordingStartWaitTests: XCTestCase {
    /// 画面を開いてから、まだ待っていることを確かめるまでの秒数。
    ///
    /// 10 秒は、アプリが合図を待つ上限 (`sampleReadingRecordingStartedTimeout` の 20 秒) の半分で、
    /// 待たずにすぐ待ち終える作りなら値が変わり切っており、画面を開くまでの遅れ (runner で数秒) があっても上限の前に読めるため。
    private let stillWaitingCheckSeconds: UInt32 = 10

    /// 合図を送った後に、待ち終えた値に変わるまで待つ上限の秒数。
    ///
    /// 12 秒は、runner で合図を送り始めてから待ち終えた値を読めるまでにかかった約 6 秒 (run 47807922468) の 2 倍で、
    /// 画面を開いてから送り始めるまでの 1 秒ほどを足しても、アプリが合図を待つ上限 (`sampleReadingRecordingStartedTimeout` の 20 秒) より 7 秒ほど短く、
    /// 合図を受けずに上限で待ち終える作りなら届かない長さ。
    private let finishedAfterSignalTimeout: TimeInterval = 12

    /// アプリを起動して見本の読書の画面 (設定の画面で選ばれている本) を開き、ページ番号の文字が出たアプリを返す。
    @MainActor
    private func openSampleReading() -> XCUIApplication {
        let app = launchAppAndOpenSampleReadingSettings()
        XCTAssertTrue(app.buttons["sample_reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 開始のボタンは設定の一覧の下の方にあり、画面の外に出ることがあるため、出るまで送る (回数は開発者メニューと同じ)
        for _ in 0..<10 where !app.buttons["sample_reading_start"].isHittable {
            app.swipeUp()
        }
        app.buttons["sample_reading_start"].tap()
        XCTAssertTrue(app.staticTexts["sample_reading_page_number"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        return app
    }

    /// 合図が来ない時、見本の読書の画面は開いた直後と 10 秒後には待っている値を出し、上限を過ぎると待ち終えた値に変わる。
    @MainActor
    func test録画の合図が来ない時は上限まで待ってから待ち終える() {
        let app = openSampleReading()
        let pageNumberText = app.staticTexts["sample_reading_page_number"]
        // 値の文字列は `Doquiz/DeveloperMenu/SampleReadingView.swift` の `sampleReadingRecordingStartWaitingValue` と同じ (UI テストはアプリの定義を読めないため)
        XCTAssertEqual(pageNumberText.value as? String, "waiting-for-recording-start")
        sleep(stillWaitingCheckSeconds)
        XCTAssertEqual(pageNumberText.value as? String, "waiting-for-recording-start")
        waitForRecordingStart(app: app)
    }

    /// 合図が来た時、見本の読書の画面は上限 (20 秒) を待たずに、合図を送り始めてから 12 秒のうちに待ち終えた値に変わる。
    ///
    /// 合図は、録画の workflow が `notifyutil -p` で送るのと同じ Darwin notification を、同じ iOS Simulator の中で動く UI テストから送る。
    /// 画面が合図を受け取り始める前に送ると取りこぼすため、待ち終えるまで 1 秒ごとに送り直す。
    @MainActor
    func test録画の合図が来たら上限より前に待ち終える() {
        let pageNumberText = openSampleReading().staticTexts["sample_reading_page_number"]
        XCTAssertEqual(pageNumberText.value as? String, "waiting-for-recording-start")
        // 名前は `Doquiz/DeveloperMenu/SampleReadingRecordingStartedSignal.swift` の `sampleReadingRecordingStartedNotificationName` と同じ (UI テストはアプリの定義を読めないため)
        let deadline = Date().addingTimeInterval(finishedAfterSignalTimeout)
        var waiterResult = XCTWaiter.Result.timedOut
        while waiterResult != .completed && Date() < deadline {
            notify_post("app.bannzai.doquiz.sample-reading.recording-started")
            // XCTest は 1 つの expectation を 1 回しか待てないため、送るたびに作る
            waiterResult = XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "recording-start-wait-finished"), object: pageNumberText)],
                timeout: 1
            )
        }
        XCTAssertEqual(waiterResult, .completed, "合図を送ってから \(finishedAfterSignalTimeout) 秒のうちに待ち終えなかった (ページ番号の値: \(String(describing: pageNumberText.value)))")
    }
}
