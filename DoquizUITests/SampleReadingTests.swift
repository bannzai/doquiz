import XCTest

/// 開発者メニューの見本の読書の画面を開き、見本の本ごとに、録画する書き方の向きで最後のページまでめくれることを確かめる UI テスト。
///
/// 見本の録画を作る workflow (`.github/workflows/sample-reading-recording.yml`) も、このテストを動かしている間の Simulator の画面を録画する。
/// そのため、各ページで止まる時間 (`pageDwellSeconds`) を取りながらめくる。
final class SampleReadingTests: XCTestCase {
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

    /// ページ番号の表示 (「1 / 22」の形) から、本の全部のページ数を返す。読めない時はテストを失敗にして 0 を返す。
    ///
    /// ページ数を表示から読むのは、UI テストがアプリの本の定義 (`sampleReadingPages`) を読めないため。
    @MainActor
    private func readPageCount(app: XCUIApplication) -> Int {
        let pageNumberText = app.staticTexts["sample_reading_page_number"]
        XCTAssertTrue(pageNumberText.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        guard let pageCount = pageNumberText.label.split(separator: " / ").last.flatMap({ Int($0) }) else {
            XCTFail("ページ番号の表示からページ数を読めなかった (表示: \(pageNumberText.label))")
            return 0
        }
        return pageCount
    }

    /// ページ番号の表示が、`pageCount` ページのうち `pageNumber` ページ目になるまで待つ。待ちの上限を過ぎても違う時はテストを失敗にする。
    @MainActor
    private func assertPageNumber(app: XCUIApplication, pageNumber: Int, pageCount: Int) {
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

    /// アプリを起動し、起動直後の一覧から開発者メニューの見本の読書の設定の画面を開いて、起動したアプリを返す。
    @MainActor
    private func launchAppAndOpenSampleReadingSettings() -> XCUIApplication {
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

    /// 見本の読書の設定の画面で、読書アプリを模倣した見た目のボタン (accessibility identifier が `identifier`) を、画面に出るまで送ってから押す。
    @MainActor
    private func tapAppLookButton(app: XCUIApplication, identifier: String) {
        XCTAssertTrue(app.buttons["sample_reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 見た目のボタンは設定の一覧の一番下の section にあり、最初は画面の外にあるため、出るまで送る (回数は開発者メニューと同じ)
        for _ in 0..<10 where !app.buttons[identifier].isHittable {
            app.swipeUp()
        }
        app.buttons[identifier].tap()
    }

    /// 起動直後の一覧から開発者メニューの見本の読書の画面を開き、`bookID` の本と `writingDirection` の書き方の向きを選んで読み始め、
    /// 1 ページ目から最後のページまでめくる。めくるたびにページ番号を確かめ、1 ページ目と 2 ページ目と、最後の 2 ページの画面を添付する。
    /// 最後にページを触ってメニューを出し、メニューの画面を添付してから閉じる。
    /// - Parameters:
    ///   - bookID: 設定の画面で選ぶ本 (`SampleReadingBook.id`)。本を選ぶと、その本を録画する向きとルビになる
    ///   - writingDirection: 本を選んだ後に設定の画面で選ぶ向きの名前 (「横書き」か「縦書き」)
    ///   - swipeToNextPage: 次のページへ送る操作。横書きは左へ、縦書きは右へ送る
    ///   - screenshotNamePrefix: 添付する画面の名前の頭
    @MainActor
    private func readSampleBook(
        bookID: String,
        writingDirection: String,
        swipeToNextPage: (XCUIApplication) -> Void,
        screenshotNamePrefix: String
    ) {
        let app = launchAppAndOpenSampleReadingSettings()
        XCTAssertTrue(app.buttons["sample_reading_book_\(bookID)"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["sample_reading_book_\(bookID)"].tap()
        app.buttons[writingDirection].tap()
        // 開始のボタンは設定の一覧の下の方にあり、本の行が増えて画面の外に出ることがあるため、出るまで送る (回数は開発者メニューと同じ)
        for _ in 0..<10 where !app.buttons["sample_reading_start"].isHittable {
            app.swipeUp()
        }
        app.buttons["sample_reading_start"].tap()
        let pageCount = readPageCount(app: app)
        assertPageNumber(app: app, pageNumber: 1, pageCount: pageCount)
        attachScreenshot(app: app, name: "\(screenshotNamePrefix)-page-1")
        sleep(edgePageDwellSeconds)

        for pageNumber in 2...pageCount {
            swipeToNextPage(app)
            assertPageNumber(app: app, pageNumber: pageNumber, pageCount: pageCount)
            // 索引と奥付 (出典のある本の最後の 2 ページ) も添付する。出典の無い本は最後の 2 ページも本文で、添付が増えるだけ
            // 本文の上の表示 (2 秒で消える) の画面は添付しない。ページ番号を確かめた後の添付が表示の消えた後になることがあり、
            // 添付で確かめられないため (録画の workflow の run 46944836652)。表示は録画のフレームで確かめる
            if pageNumber == 2 || pageNumber >= pageCount - 1 {
                attachScreenshot(app: app, name: "\(screenshotNamePrefix)-page-\(pageNumber)")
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

    /// このアプリのために書いた見本の本を、横書きで左へ送りながら最後のページまでめくれることを確かめる。
    @MainActor
    func test横書きの見本の本を最後のページまでめくれる() {
        readSampleBook(
            bookID: "misaki", writingDirection: "横書き", swipeToNextPage: { $0.swipeLeft() }, screenshotNamePrefix: "sample-reading-misaki-horizontal"
        )
    }

    /// このアプリのために書いた見本の本を、縦書きで右へ送りながら最後のページまでめくれることを確かめる。
    @MainActor
    func test縦書きの見本の本を最後のページまでめくれる() {
        readSampleBook(
            bookID: "misaki", writingDirection: "縦書き", swipeToNextPage: { $0.swipeRight() }, screenshotNamePrefix: "sample-reading-misaki-vertical"
        )
    }

    /// 学問のすすめ (横書き・ルビあり) を、表紙から奥付までめくれることを確かめる。
    @MainActor
    func test学問のすすめを最後のページまでめくれる() {
        readSampleBook(
            bookID: "gakumon", writingDirection: "横書き", swipeToNextPage: { $0.swipeLeft() }, screenshotNamePrefix: "sample-reading-gakumon-horizontal"
        )
    }

    /// 科学者とあたま (縦書き・ルビあり) を、表紙から奥付までめくれることを確かめる。
    @MainActor
    func test科学者とあたまを最後のページまでめくれる() {
        readSampleBook(
            bookID: "kagakusha", writingDirection: "縦書き", swipeToNextPage: { $0.swipeRight() }, screenshotNamePrefix: "sample-reading-kagakusha-vertical"
        )
    }

    /// 私の個人主義 (横書き・ルビなし) を、表紙から奥付までめくれることを確かめる。
    @MainActor
    func test私の個人主義を最後のページまでめくれる() {
        readSampleBook(
            bookID: "kojinshugi", writingDirection: "横書き", swipeToNextPage: { $0.swipeLeft() }, screenshotNamePrefix: "sample-reading-kojinshugi-horizontal"
        )
    }

    /// 蜘蛛の糸 (縦書き・ルビあり) を、表紙から奥付までめくれることを確かめる。
    @MainActor
    func test蜘蛛の糸を最後のページまでめくれる() {
        readSampleBook(
            bookID: "kumonoito", writingDirection: "縦書き", swipeToNextPage: { $0.swipeRight() }, screenshotNamePrefix: "sample-reading-kumonoito-vertical"
        )
    }

    /// 読書アプリを模倣した 3 つの見た目 (横にめくる・縦にスクロール・縦書きで右から左へめくる) を開発者メニューから開き、
    /// それぞれの読書の画面と、触って出したメニューの画面を添付する。めくる形は 1 ページ送った画面も添付する。
    @MainActor
    func test読書アプリを模倣した3つの見た目を開ける() {
        let app = launchAppAndOpenSampleReadingSettings()
        for look in ["paged", "scrolling", "verticalPaged"] {
            tapAppLookButton(app: app, identifier: "sample_reading_look_\(look)")
            XCTAssertTrue(app.staticTexts["sample_reading_app_look_running_head"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
            // ページを並べた TabView は accessibility の要素として出ないため、めくる形はページ番号で、スクロールの形はスクロールの要素で見分ける
            if look == "scrolling" {
                XCTAssertTrue(app.scrollViews["sample_reading_app_look_scroll"].exists)
                XCTAssertFalse(app.staticTexts["sample_reading_app_look_page_number"].exists)
            } else {
                XCTAssertTrue(app.staticTexts["sample_reading_app_look_page_number"].label.hasPrefix("1 / "))
            }
            attachScreenshot(app: app, name: "app-look-\(look)")
            if look != "scrolling" {
                // 縦書きの見た目は右から左へ読み進めるため、右へ払って次のページへ送る
                if look == "verticalPaged" {
                    app.swipeRight()
                } else {
                    app.swipeLeft()
                }
                XCTAssertEqual(
                    XCTWaiter().wait(
                        for: [
                            XCTNSPredicateExpectation(
                                predicate: NSPredicate(format: "label BEGINSWITH %@", "2 / "), object: app.staticTexts["sample_reading_app_look_page_number"]
                            )
                        ],
                        timeout: sameScreenChangeWaitTimeout
                    ),
                    .completed
                )
                attachScreenshot(app: app, name: "app-look-\(look)-page-2")
            }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons["sample_reading_look_close"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
            attachScreenshot(app: app, name: "app-look-\(look)-menu")
            app.buttons["sample_reading_look_close"].tap()
        }
    }

    /// 読書アプリを模倣した見た目 `look` (`SampleReadingAppLook` の rawValue) の台本を再生し、最後まで再生し終えて閉じるボタンが出ることを確かめる。
    ///
    /// 録画の workflow は、台本が書く合図のログで、このテストを動かしている間の画面を録画する。
    /// 再生中は画面の要素を問い合わせない (アニメーションの終わりを待つ問い合わせが、台本の速いめくりの間に詰まらないようにするため)。
    @MainActor
    private func playAppLookScenario(look: String) {
        let app = launchAppAndOpenSampleReadingSettings()
        tapAppLookButton(app: app, identifier: "sample_reading_scenario_\(look)")
        // 120 秒は、最も長い台本 (横にめくる形の約 41 秒) と、終わりの合図の後に閉じるボタンを出すまでの 2 秒に、runner の遅れの余裕を足した長さ
        XCTAssertTrue(app.buttons["sample_reading_scenario_close"].waitForExistence(timeout: 120))
        attachScreenshot(app: app, name: "app-look-scenario-\(look)-end")
        app.buttons["sample_reading_scenario_close"].tap()
        XCTAssertTrue(app.buttons["sample_reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
    }

    /// 横にめくる見た目の台本 (読書の前後の画面・速いめくり・戻る・メニューと辞書) を最後まで再生できる。
    @MainActor
    func test横にめくる見た目の台本を再生できる() {
        playAppLookScenario(look: "paged")
    }

    /// 縦にスクロールする見た目の台本を最後まで再生できる。
    @MainActor
    func test縦にスクロールする見た目の台本を再生できる() {
        playAppLookScenario(look: "scrolling")
    }

    /// 縦書きで右から左へめくる見た目の台本を最後まで再生できる。
    @MainActor
    func test縦書きでめくる見た目の台本を再生できる() {
        playAppLookScenario(look: "verticalPaged")
    }
}
