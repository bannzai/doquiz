import XCTest

/// 見本の読書の画面が、録画の始まりの合図が来ない時 (録画の workflow の外) に、上限の秒数まで待ってから待ち終えることを確かめる UI テスト。
///
/// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) は `SampleReadingTests` だけを動かすため、このテストは合図の来ない CI でだけ動く。
final class SampleReadingRecordingStartWaitTests: XCTestCase {
    /// 画面を開いてから、まだ待っていることを確かめるまでの秒数。
    ///
    /// 10 秒は、アプリが合図を待つ上限 (`sampleReadingRecordingStartedTimeout` の 20 秒) の半分で、
    /// 待たずにすぐ待ち終える作りなら値が変わり切っており、画面を開くまでの遅れ (runner で数秒) があっても上限の前に読めるため。
    private let stillWaitingCheckSeconds: UInt32 = 10

    /// 合図が来ない時、見本の読書の画面は開いた直後と 10 秒後には待っている値を出し、上限を過ぎると待ち終えた値に変わる。
    @MainActor
    func test録画の合図が来ない時は上限まで待ってから待ち終える() {
        let app = launchAppAndOpenSampleReadingSettings()
        XCTAssertTrue(app.buttons["sample_reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 開始のボタンは設定の一覧の下の方にあり、画面の外に出ることがあるため、出るまで送る (回数は開発者メニューと同じ)
        for _ in 0..<10 where !app.buttons["sample_reading_start"].isHittable {
            app.swipeUp()
        }
        app.buttons["sample_reading_start"].tap()
        let pageNumberText = app.staticTexts["sample_reading_page_number"]
        XCTAssertTrue(pageNumberText.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 値の文字列は `Doquiz/DeveloperMenu/SampleReadingView.swift` の `sampleReadingRecordingStartWaitingValue` と同じ (UI テストはアプリの定義を読めないため)
        XCTAssertEqual(pageNumberText.value as? String, "waiting-for-recording-start")
        sleep(stillWaitingCheckSeconds)
        XCTAssertEqual(pageNumberText.value as? String, "waiting-for-recording-start")
        waitForRecordingStart(app: app)
    }
}
