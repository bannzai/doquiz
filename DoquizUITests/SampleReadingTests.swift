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

    /// 最初と最後のページで止まる秒数。最初のページでは、アプリが録画の始まりの合図を待ち終えてから数える (`waitForRecordingStart`)。
    ///
    /// 4 秒にした理由: 最初のページでは、録画が始まった後に、録画から 1 秒ごとに取り出す画面 (`readingPauseAfterEachImage`) が 3 枚以上入るようにし、
    /// 最後のページでは、アプリが録画を止める合図を書く 3 秒 (`Doquiz/DeveloperMenu/SampleReadingView.swift`) より長く止まるようにするため。
    private let edgePageDwellSeconds: UInt32 = 4

    /// 見本の読書の画面が、録画の始まりの合図を待ち終えるまで待つ上限の秒数。
    ///
    /// 30 秒は、アプリが合図を待つ上限 (`Doquiz/DeveloperMenu/SampleReadingRecordingStartedSignal.swift` の `sampleReadingRecordingStartedTimeout` の 20 秒) より 10 秒長くし、
    /// 合図が来ずに上限が過ぎた後、runner の描画が遅くても値が変わるのを読めるようにするため。
    private let recordingStartWaitTimeout: TimeInterval = 30

    /// 見本の読書の画面が録画の始まりの合図を待ち終えるまで待つ。上限を過ぎても待ち終えない時はテストを失敗にする。
    ///
    /// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) の外では合図が来ず、アプリが上限の 20 秒まで待ってから待ち終える。
    /// 値の文字列は `Doquiz/DeveloperMenu/SampleReadingView.swift` の `sampleReadingRecordingStartWaitFinishedValue` と同じ (UI テストはアプリの定義を読めないため)。
    @MainActor
    private func waitForRecordingStart(app: XCUIApplication) {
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

    /// アプリを起動し、見本の読書の設定の画面から、読書アプリを模倣した見た目と台本の一覧を開いて、起動したアプリを返す。
    @MainActor
    private func launchAppAndOpenAppLookList() -> XCUIApplication {
        let app = launchAppAndOpenSampleReadingSettings()
        XCTAssertTrue(app.buttons["sample_reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 一覧への入口は設定の一覧の一番下にあり、最初は画面の外にあるため、出るまで送る (回数は開発者メニューと同じ)
        for _ in 0..<10 where !app.buttons["sample_reading_app_looks_entrance"].isHittable {
            app.swipeUp()
        }
        app.buttons["sample_reading_app_looks_entrance"].tap()
        XCTAssertTrue(app.buttons["sample_reading_app_book"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        return app
    }

    /// 読書アプリを模倣した見た目と台本の一覧で、ボタン (accessibility identifier が `identifier`) を、画面に出るまで送ってから押す。
    @MainActor
    private func tapAppLookButton(app: XCUIApplication, identifier: String) {
        // 台本のボタンは一覧の下の方にあり、最初は画面の外にあるため、出るまで送る (回数は開発者メニューと同じ)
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
        // 録画が始まってから 1 ページ目で止まる秒数を数える。録画の workflow が画面を開いた合図のログを見てから録画が始まるまでの遅れは
        // 0.6〜10.2 秒とばらつき (run 47541867721)、決まった秒数を止まるだけでは録画が 2 ページ目から始まることがあるため
        waitForRecordingStart(app: app)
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

    /// 開発者メニューから開ける、読書アプリを模倣した見た目の accessibility identifier の末尾 (`SampleReadingAppLook.id`)。
    /// UI テストはアプリの型を読めないため、`Doquiz/DeveloperMenu/SampleReadingAppLook.swift` の `sampleReadingAppLooks` と同じ並びをここに書く。
    private let appLookIDs = [
        "paged-sepia-mincho-18", "paged-white-gothic-16", "paged-black-mincho-21", "paged-gray-gothic-14", "paged-green-mincho-20",
        "scrolling-white-gothic-17", "scrolling-black-gothic-15", "scrolling-sepia-mincho-20", "scrolling-green-mincho-14",
        "verticalPaged-black-mincho-20", "verticalPaged-white-mincho-17", "verticalPaged-sepia-gothic-19", "verticalPaged-gray-mincho-15",
    ]

    /// 読書アプリを模倣した見た目 `appLookID` を開き、読書の画面と、触って出したメニューの画面を添付して閉じる。
    /// `turnsPage` が true の時は、めくる形の見た目で 1 ページ送った画面も添付する (縦書きは右へ払って次のページへ送る)。
    @MainActor
    private func openAppLook(app: XCUIApplication, appLookID: String, turnsPage: Bool) {
        tapAppLookButton(app: app, identifier: "sample_reading_look_\(appLookID)")
        XCTAssertTrue(app.staticTexts["sample_reading_app_look_running_head"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // ページを並べた TabView は accessibility の要素として出ないため、めくる形はページ番号で、スクロールの形はスクロールの要素で見分ける
        if appLookID.hasPrefix("scrolling") {
            XCTAssertTrue(app.scrollViews["sample_reading_app_look_scroll"].exists, appLookID)
            XCTAssertFalse(app.staticTexts["sample_reading_app_look_page_number"].exists, appLookID)
        } else {
            XCTAssertTrue(app.staticTexts["sample_reading_app_look_page_number"].label.hasPrefix("1 / "), appLookID)
        }
        attachScreenshot(app: app, name: "app-look-\(appLookID)")
        if turnsPage {
            if appLookID.hasPrefix("verticalPaged") {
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
                .completed,
                appLookID
            )
            attachScreenshot(app: app, name: "app-look-\(appLookID)-page-2")
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["sample_reading_look_close"].waitForExistence(timeout: sameScreenChangeWaitTimeout), appLookID)
        attachScreenshot(app: app, name: "app-look-\(appLookID)-menu")
        app.buttons["sample_reading_look_close"].tap()
    }

    /// 読書アプリを模倣した見た目 (`appLookIDs`) を、どれも開発者メニューから開ける。
    /// それぞれの読書の画面とメニューの画面を添付し、めくる形の見た目は 1 ページ送った画面も添付する。
    @MainActor
    func test読書アプリを模倣した全部の見た目を開ける() {
        let app = launchAppAndOpenAppLookList()
        for appLookID in appLookIDs {
            openAppLook(app: app, appLookID: appLookID, turnsPage: !appLookID.hasPrefix("scrolling"))
        }
    }

    /// 読む本を技術書に替えて、並べ方ごとに 1 つの見た目で開ける (英字と数字の多い本文が、横書き・スクロール・縦書きのどれでも出る)。
    @MainActor
    func test技術書を並べ方ごとの見た目で開ける() {
        let app = launchAppAndOpenAppLookList()
        app.buttons["sample_reading_app_book"].tap()
        XCTAssertTrue(app.buttons["APIとつきあう技術"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["APIとつきあう技術"].tap()
        for appLookID in ["paged-gray-gothic-14", "scrolling-black-gothic-15", "verticalPaged-sepia-gothic-19"] {
            openAppLook(app: app, appLookID: appLookID, turnsPage: false)
        }
    }

    /// 並べ方 `layout` (`SampleReadingAppLayout` の rawValue) の台本を全部続けて再生し、最後まで再生し終えて閉じるボタンが出ることを確かめる。
    ///
    /// 録画の workflow は、台本ごとに書かれる合図のログで、台本ごとに 1 本ずつ録画する。
    /// 再生中は画面の要素を問い合わせない (アニメーションの終わりを待つ問い合わせが、台本の速いめくりの間に詰まらないようにするため)。
    @MainActor
    private func playAppLookScenarios(layout: String) {
        let app = launchAppAndOpenAppLookList()
        tapAppLookButton(app: app, identifier: "sample_reading_scenarios_\(layout)")
        // 1200 秒は、最も多い並べ方 (めくる形の 8 本で、台本の合計が約 5 分) に、台本の間の 2 秒と runner の遅れの余裕を十分に足した長さ
        XCTAssertTrue(app.buttons["sample_reading_scenario_close"].waitForExistence(timeout: 1200))
        app.buttons["sample_reading_scenario_close"].tap()
        // 閉じた後は、設定の一覧を押した台本のボタンまで送った位置に戻る。一覧の上にある「読書を始める」は画面の外にあり要素として出ないため、押したボタンで確かめる (run 47520495316)
        XCTAssertTrue(app.buttons["sample_reading_scenarios_\(layout)"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
    }

    /// 横にめくる形の台本 (読書の前後・速くめくる・1 ページずつ・進んで戻る・メニューや通知・めくりかけて止める・別のアプリに移る) を全部再生できる。
    @MainActor
    func test横にめくる形の台本を全部再生できる() {
        playAppLookScenarios(layout: "paged")
    }

    /// 縦にスクロールする形の台本を全部再生できる。
    @MainActor
    func test縦にスクロールする形の台本を全部再生できる() {
        playAppLookScenarios(layout: "scrolling")
    }

    /// 縦書きでめくる形の台本を全部再生できる。
    @MainActor
    func test縦書きでめくる形の台本を全部再生できる() {
        playAppLookScenarios(layout: "verticalPaged")
    }

    /// 台本を 1 本だけ開くと、最後まで再生し終えた後に閉じるボタンが出て、閉じると見た目と台本の一覧に戻る (台本を続けて再生する画面を通らない経路)。
    /// 台本は、本文が 1 画面と少しで最も早く終わる、技術書をスクロールの形で 1 ページずつ読む台本。
    @MainActor
    func test台本を1本だけ再生して閉じられる() {
        let app = launchAppAndOpenAppLookList()
        let scenarioButtonIdentifier = "sample_reading_scenario_scenario-steadyRead-api-scrolling-black-gothic-15"
        tapAppLookButton(app: app, identifier: scenarioButtonIdentifier)
        // 120 秒は、この台本 (約 10 秒) と終わりの合図の後の 2 秒に、runner の遅れの余裕を足した長さ
        XCTAssertTrue(app.buttons["sample_reading_scenario_close"].waitForExistence(timeout: 120))
        attachScreenshot(app: app, name: "app-look-single-scenario-end")
        app.buttons["sample_reading_scenario_close"].tap()
        XCTAssertTrue(app.buttons[scenarioButtonIdentifier].waitForExistence(timeout: sameScreenChangeWaitTimeout))
    }
}
