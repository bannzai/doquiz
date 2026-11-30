import XCTest

/// 開発者メニューの見本の読書の画面を開き、横書きと縦書きで最後のページまでめくれることを確かめる UI テスト。
///
/// 見本の録画を作る workflow (`.github/workflows/sample-reading-recording.yml`) も、このテストを動かしている間の Simulator の画面を録画する。
/// そのため、各ページで止まる時間 (`pageDwellSeconds`) を取りながらめくる。
final class SampleReadingTests: XCTestCase {
    /// 見本の本のページ数。`sampleReadingPageMarkups` の数と同じ (UI テストはアプリの定義を読めないため、ここに書く)。
    private let pageCount = 5

    /// 各ページを開いたまま止まる秒数。
    ///
    /// 3 秒にした理由: 録画から本文を抽出する時は 1 秒ごとの画面を使う (`readingPauseAfterEachImage`) ため、
    /// めくる動きの途中の画面を避けても、各ページの画面が 2 枚以上は録画から取り出されるようにするため。
    private let pageDwellSeconds: UInt32 = 3

    /// 最初と最後のページで止まる秒数。
    ///
    /// 4 秒にした理由: 録画の workflow は、画面を開いた合図のログを見てから録画を始め、最後のページを開いたまま 3 秒たった合図のログで止める。
    /// 録画を始めるまでの遅れ (実測で 1〜2 秒ほど。https://github.com/bannzai/doquiz/actions/runs/46364522279 では、画面を開いた合図から最初のめくりまでの約 5 秒のうち、動画に入ったのは 3.4 秒だった) の後にも最初のページの画面が残り、
    /// 最後のページでは、アプリが止める合図を書く 3 秒より長く止まるようにするため。
    private let edgePageDwellSeconds: UInt32 = 4

    /// 今の画面を `name` の名前でテスト結果に添付する。
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// ページ番号の表示が `pageNumber` ページ目になるまで待つ。待ちの上限を過ぎても違う時はテストを失敗にする。
    @MainActor
    private func assertPageNumber(app: XCUIApplication, pageNumber: Int) {
        let pageNumberText = app.staticTexts["sample_reading_page_number"]
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "\(pageNumber) / \(pageCount)"), object: pageNumberText)],
                timeout: sameScreenChangeWaitTimeout
            ),
            .completed,
            "ページ番号が \(pageNumber) / \(pageCount) にならなかった (表示: \(pageNumberText.exists ? pageNumberText.label : "要素が無い"))"
        )
    }

    /// 起動直後の一覧から開発者メニューの見本の読書の画面を開き、`writingDirection` の書き方の向きを選んで読み始め、
    /// 1 ページ目から最後のページまでめくる。めくるたびにページ番号を確かめ、1 ページ目と 2 ページ目の画面を添付する。
    /// 最後にページを触ってメニューを出し、メニューの画面を添付してから閉じる。
    /// - Parameters:
    ///   - writingDirection: 設定の画面で選ぶ向きの名前 (「横書き」か「縦書き」)
    ///   - swipeToNextPage: 次のページへ送る操作。横書きは左へ、縦書きは右へ送る
    ///   - screenshotNamePrefix: 添付する画面の名前の頭
    @MainActor
    private func readSampleBook(writingDirection: String, swipeToNextPage: (XCUIApplication) -> Void, screenshotNamePrefix: String) {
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

        XCTAssertTrue(app.buttons[writingDirection].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons[writingDirection].tap()
        app.buttons["sample_reading_start"].tap()
        assertPageNumber(app: app, pageNumber: 1)
        attachScreenshot(app: app, name: "\(screenshotNamePrefix)-page-1")
        sleep(edgePageDwellSeconds)

        for pageNumber in 2...pageCount {
            swipeToNextPage(app)
            assertPageNumber(app: app, pageNumber: pageNumber)
            if pageNumber == 2 {
                attachScreenshot(app: app, name: "\(screenshotNamePrefix)-page-2")
            }
            sleep(pageNumber == pageCount ? edgePageDwellSeconds : pageDwellSeconds)
        }

        // ページを並べた TabView は accessibility の要素として出ないため、画面の真ん中 (本文のある所) を触る。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["sample_reading_close"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        attachScreenshot(app: app, name: "\(screenshotNamePrefix)-menu")
        app.buttons["sample_reading_close"].tap()
        XCTAssertTrue(app.buttons["sample_reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
    }

    /// 横書きの見本の本を、左へ送りながら最後のページまでめくれることを確かめる。
    @MainActor
    func test横書きの見本の本を最後のページまでめくれる() {
        readSampleBook(writingDirection: "横書き", swipeToNextPage: { $0.swipeLeft() }, screenshotNamePrefix: "sample-reading-horizontal")
    }

    /// 縦書きの見本の本を、右へ送りながら最後のページまでめくれることを確かめる。
    @MainActor
    func test縦書きの見本の本を最後のページまでめくれる() {
        readSampleBook(writingDirection: "縦書き", swipeToNextPage: { $0.swipeRight() }, screenshotNamePrefix: "sample-reading-vertical")
    }
}
