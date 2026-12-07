import XCTest

/// アプリを起動し、起動直後の一覧から開発者メニューの見本の読書の設定の画面を開いて、起動したアプリを返す。
@MainActor
func launchAppAndOpenSampleReadingSettings() -> XCUIApplication {
    let app = launchAppWithInMemoryStore()
    // GitHub の runner の Simulator は起動直後の描画が遅いことがあるため、待ちの上限を長めに取る (ScreenshotTests と同じ値)。
    XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: 30))
    app.buttons["developer_menu_entrance"].tap()
    let sampleReadingEntrance = app.buttons["developer_menu_open_sample_reading"]
    XCTAssertTrue(app.buttons["developer_menu_toggle_fake_reading"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
    // 見本の読書の行は開発者メニューの一番下にあり、最初は画面の外にあるため、出るまで送る。
    // 10 回は、開発者メニューの全部の section を送り切るのに足りる回数 (iPhone 17 では 3 回ほど)。
    for _ in 0..<10 where !sampleReadingEntrance.isHittable {
        app.swipeUp()
    }
    sampleReadingEntrance.tap()
    return app
}

/// 見本の読書の画面が、録画の始まりの合図を待ち終えるまで待つ上限の秒数。
///
/// 30 秒は、アプリが合図を待つ上限 (`Doquiz/DeveloperMenu/SampleReadingRecordingStartedSignal.swift` の `sampleReadingRecordingStartedTimeout` の 20 秒) より 10 秒長くし、
/// 合図が来ずに上限が過ぎた後、runner の描画が遅くても値が変わるのを読めるようにするため。
let recordingStartWaitTimeout: TimeInterval = 30

/// 見本の読書の画面が録画の始まりの合図を待ち終えるまで待つ。上限を過ぎても待ち終えない時はテストを失敗にする。
///
/// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) の外では合図が来ず、アプリが上限の 20 秒まで待ってから待ち終える。
/// 値の文字列は `Doquiz/DeveloperMenu/SampleReadingView.swift` の `sampleReadingRecordingStartWaitFinishedValue` と同じ (UI テストはアプリの定義を読めないため)。
@MainActor
func waitForRecordingStart(app: XCUIApplication) {
    let pageNumberText = app.staticTexts["sample_reading_page_number"]
    XCTAssertEqual(
        XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "recording-start-wait-finished"), object: pageNumberText)],
            timeout: recordingStartWaitTimeout
        ),
        .completed,
        "録画の始まりの合図を待ち終えなかった (ページ番号の値: \(pageNumberText.exists ? String(describing: pageNumberText.value) : "要素が無い"))"
    )
}
