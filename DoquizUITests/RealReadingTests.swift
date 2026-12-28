import XCTest

/// 他のアプリの画面の画像から、実物の本文の抽出 (Vision)・実物の PCC (Private Cloud Compute) での問いの作成と判定・履歴までを通す UI テスト。
///
/// `make test-real-reading` で動かす。PCC (Apple のサーバーのモデル) は、Apple Intelligence が有効な Mac の Simulator で応答することだけを確かめた。
/// CI の runner で応答するかは確かめておらず、環境変数 `DOQUIZ_RUNS_REAL_READING_TESTS` が無い時は飛ばす。
/// 端末内のモデルは、作った問いが検査ですべて捨てられて 0 問になることがあり、クイズの画面まで通すと結果が揺れるため、`RealOnDeviceModelTests` で作成と判定を直接確かめる。
/// 画面の取り込み (ScreenCaptureKit) だけは iOS Simulator の runtime に本体が無いため、テストが撮った画面の画像をアプリに渡す
/// (画像はテストの実行中にできるため、開発者メニューではなく起動の環境変数でディレクトリを渡す)。
final class RealReadingTests: XCTestCase {
    /// 実物のモデルが問いを作り終えるか、答えを判定し終えるまで待つ上限の秒数。
    /// 180 秒は、通信と Mac の混み具合で遅くなる時の余裕を持たせた値で、終わればその時点で進む。
    private let modelWaitTimeout: TimeInterval = 180

    /// 環境変数が無い時に、このクラスのテストを飛ばす。
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["DOQUIZ_RUNS_REAL_READING_TESTS"] == "1",
            "Apple Intelligence が有効な Mac で make test-real-reading から動かす"
        )
        continueAfterFailure = false
    }

    /// `text` を `name` の名前でテスト結果に添付する。
    @MainActor
    private func attachText(text: String, name: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 今の Simulator の画面全体を撮り、テスト結果に添付して返す。
    @MainActor
    @discardableResult
    private func captureScreen(name: String) -> XCUIScreenshot {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return screenshot
    }

    /// `screenshots` を読んだ順の名前の PNG で新しい一時ディレクトリに書き、そのディレクトリを返す。
    @MainActor
    private func writeScreenImages(screenshots: [XCUIScreenshot]) throws -> URL {
        let directoryURL = FileManager.default.temporaryDirectory.appending(path: "doquiz-screen-images-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        for (index, screenshot) in screenshots.enumerated() {
            try screenshot.pngRepresentation.write(to: directoryURL.appending(path: String(format: "page-%02d.png", index)))
        }
        return directoryURL
    }

    /// `element` が押せる位置に来るまで画面を上へ送って押す。上限の 16 回は、開発者メニューの末尾まで届く回数 (`DeveloperMenuQuizGenerationTests` と同じ)。
    @MainActor
    private func scrollAndTap(app: XCUIApplication, element: XCUIElement) {
        for _ in 0..<16 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, "\(element) が押せる位置に出なかった")
        element.tap()
    }

    /// `element` が押した後に選ばれた状態になるまで待つ。
    @MainActor
    private func assertSelected(element: XCUIElement) {
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)],
                timeout: sameScreenChangeWaitTimeout
            ),
            .completed,
            "\(element) が選ばれなかった"
        )
    }

    /// `screenshots` を取り込んだ画面として読書を始めて終え、PCC で作られた問いに最後まで答え、履歴に残った本文を返す。
    ///
    /// 穴埋めと記述には「わかりません」と答え、モデルが合っていないと判定することを確かめる。
    /// `asksOnlyModelJudgedQuestions` が true の時は、出題の設定で、モデルが判定する穴埋めと記述だけに絞る (作られる問いの種類は毎回変わるため)。
    @MainActor
    private func readAndAnswerQuiz(
        screenshots: [XCUIScreenshot],
        asksOnlyModelJudgedQuestions: Bool,
        namePrefix: String
    ) throws -> String {
        let app = XCUIApplication()
        app.launchArguments.append("-uiTestInMemoryStore")
        app.launchEnvironment["DOQUIZ_SCREEN_IMAGES_DIRECTORY"] = try writeScreenImages(screenshots: screenshots).path(percentEncoded: false)
        app.launch()
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["developer_menu_entrance"].tap()
        XCTAssertTrue(app.buttons["developer_menu_toggle_fake_reading"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // UI テストの起動は端末内のモデルが使えるかを偽の「使える」から始めるため、実物に戻す
        scrollAndTap(app: app, element: app.buttons["developer_menu_quiz_availability_real"])
        selectNotPurchasedFakePurchase(app: app)
        let modelRow = app.buttons["developer_menu_quiz_generation_model_privateCloudCompute"]
        scrollAndTap(app: app, element: modelRow)
        assertSelected(element: modelRow)
        captureScreen(name: "\(namePrefix)-model-selected")
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(app.buttons["book_registration_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["book_registration_entrance"].tap()
        XCTAssertTrue(app.textFields["book_registration_title_field"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        typeTextAfterKeyboardFocus(element: app.textFields["book_registration_title_field"], text: "蜘蛛の糸")
        app.buttons["book_registration_submit"].tap()
        XCTAssertTrue(app.buttons["book_list_row"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["book_list_row"].tap()
        if asksOnlyModelJudgedQuestions {
            removeNotModelJudgedQuestionKinds(app: app)
        }
        XCTAssertTrue(app.buttons["reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["reading_start"].tap()
        agreeToScreenCaptureAfterGuide(app: app)
        XCTAssertTrue(app.buttons["reading_end"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 読書中の画面はページの数を出さないため、全部の画像の本文を抽出し終えるまで決まった秒数だけ待つ。
        // 1 枚に 5 秒は、抽出の後の 1 秒の休み (`readingPauseAfterEachImage`) に、抽出が遅い時の余裕を足した値
        sleep(UInt32(screenshots.count * 5))
        captureScreen(name: "\(namePrefix)-reading")
        app.buttons["reading_end"].tap()

        answerAllQuestions(app: app, asksOnlyModelJudgedQuestions: asksOnlyModelJudgedQuestions, namePrefix: namePrefix)
        return readHistoryPageTexts(app: app, namePrefix: namePrefix)
    }

    /// 本の画面から出題の設定を開き、モデルが判定しない種類 (四択と要約の正誤) を外して保存する。
    @MainActor
    private func removeNotModelJudgedQuestionKinds(app: XCUIApplication) {
        XCTAssertTrue(app.buttons["question_settings_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["question_settings_entrance"].tap()
        XCTAssertTrue(app.buttons["question_settings_save"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["question_settings_kind_comprehension"].tap()
        app.buttons["question_settings_kind_summaryTrueFalse"].tap()
        app.buttons["question_settings_save"].tap()
        XCTAssertTrue(app.buttons["question_settings_save"].waitForNonExistence(timeout: sameScreenChangeWaitTimeout))
    }

    /// クイズの問いが出るまで待ち、全部の問いに答えて本の画面に戻る。問い・判定・模範の答え・根拠の引用を `<namePrefix>-quiz` の名前で添付する。
    @MainActor
    private func answerAllQuestions(app: XCUIApplication, asksOnlyModelJudgedQuestions: Bool, namePrefix: String) {
        let position = app.staticTexts["quiz_position"]
        XCTAssertTrue(
            position.waitForExistence(timeout: modelWaitTimeout),
            "問いが出なかった (案内: \(app.staticTexts["quiz_guide"].exists ? app.staticTexts["quiz_guide"].label : "無い"))"
        )
        // 別のモデルで作り直した時は違う表示になる
        XCTAssertEqual(app.staticTexts["quiz_generation_label"].label, "本文の文字列 × PCC")
        guard let questionCount = position.label.split(separator: " / ").last.flatMap({ Int($0) }) else {
            XCTFail("問いの数を読めなかった (表示: \(position.label))")
            return
        }
        var records: [String] = []
        for questionNumber in 1...questionCount {
            XCTAssertEqual(
                XCTWaiter().wait(
                    for: [
                        XCTNSPredicateExpectation(
                            predicate: NSPredicate(format: "label == %@", "問い \(questionNumber) / \(questionCount)"),
                            object: position
                        )
                    ],
                    timeout: sameScreenChangeWaitTimeout
                ),
                .completed
            )
            let kind = app.staticTexts["quiz_kind"].label
            let isModelJudged = !app.buttons["quiz_choice_0"].exists
            if asksOnlyModelJudgedQuestions {
                XCTAssertTrue(isModelJudged, "外した種類の問いが出た (種類: \(kind))")
            }
            if isModelJudged {
                typeTextAfterKeyboardFocus(
                    element: app.descendants(matching: .any).matching(identifier: "quiz_answer_field").firstMatch, text: "わかりません"
                )
                app.buttons["quiz_answer_submit"].tap()
            } else {
                app.buttons["quiz_choice_0"].tap()
            }
            XCTAssertTrue(
                app.staticTexts["quiz_judgement"].waitForExistence(timeout: modelWaitTimeout),
                "判定が出なかった (案内: \(app.staticTexts["quiz_answer_failure_guide"].exists ? app.staticTexts["quiz_answer_failure_guide"].label : "無い"))"
            )
            if isModelJudged {
                XCTAssertEqual(app.staticTexts["quiz_judgement_sign"].label, "×", "「わかりません」が合っていると判定された")
            }
            records.append(
                """
                \(questionNumber). [\(kind)] \(app.staticTexts["quiz_question_text"].label)
                判定: \(app.staticTexts["quiz_judgement"].label)
                模範の答え: \(app.staticTexts["quiz_model_answer"].label)
                根拠: \(app.staticTexts["quiz_evidence_quote"].label)
                """
            )
            captureScreen(name: "\(namePrefix)-question-\(questionNumber)")
            app.buttons["quiz_next"].tap()
        }
        attachText(text: records.joined(separator: "\n\n"), name: "\(namePrefix)-quiz")
    }

    /// 本の画面から履歴の最初の読書を開き、取り込んだページの本文を空白と改行を除いてつないで返す。元の本文を `<namePrefix>-page-texts` の名前で添付する。
    @MainActor
    private func readHistoryPageTexts(app: XCUIApplication, namePrefix: String) -> String {
        XCTAssertTrue(app.buttons["history_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["history_entrance"].tap()
        XCTAssertTrue(app.buttons["history_reading_session"].firstMatch.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["history_reading_session"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["reading_session_history_title"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        let pageTexts = app.staticTexts.matching(identifier: "reading_session_history_page_text").allElementsBoundByIndex.map(\.label)
        captureScreen(name: "\(namePrefix)-history")
        attachText(text: pageTexts.joined(separator: "\n\n---\n\n"), name: "\(namePrefix)-page-texts")
        return pageTexts.joined().filter { !$0.isWhitespace }
    }

    /// Safari で開いた青空文庫の「蜘蛛の糸」(横書き) を読み、PCC で作った問いに答えるところまで通す。
    @MainActor
    func testSafariの横書きの本文からPCCでクイズに答えられる() throws {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        safari.open(URL(string: "https://www.aozora.gr.jp/cards/000879/files/92_14545.html")!)
        // 60 秒は、Safari の起動と、通信に時間がかかる時のページの読み込みまで待つための上限
        XCTAssertTrue(
            safari.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "極楽")).firstMatch.waitForExistence(timeout: 60),
            "青空文庫のページが開かなかった"
        )
        // 3 画面は、1 画面に収まらない本文をページの続きとして取り込み、問いの材料になる量にするための数
        let screenshots = (1...3).map { screenNumber in
            let screenshot = captureScreen(name: "real-reading-safari-screen-\(screenNumber)")
            safari.swipeUp(velocity: .slow)
            // 送りの慣性が止まってから次の画面を撮るための 2 秒
            sleep(2)
            return screenshot
        }
        safari.terminate()

        let pageText = try readAndAnswerQuiz(
            screenshots: screenshots,
            asksOnlyModelJudgedQuestions: true,
            namePrefix: "real-reading-safari"
        )
        XCTAssertTrue(pageText.contains("独りでぶらぶら"), "履歴に、読んだ本文が残っていない: \(pageText)")
    }

    /// 見本の読書の画面の「蜘蛛の糸」(縦書き・ルビあり) を読み、PCC で問いに答えるところまで通す。
    @MainActor
    func test縦書きとルビの本文からPCCでクイズに答えられる() throws {
        let app = launchAppAndOpenSampleReadingSettings()
        XCTAssertTrue(app.buttons["sample_reading_book_kumonoito"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["sample_reading_book_kumonoito"].tap()
        scrollAndTap(app: app, element: app.buttons["sample_reading_start"])
        let pageNumber = app.staticTexts["sample_reading_page_number"]
        XCTAssertTrue(pageNumber.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 10 画面は、表紙と目次の後の本文を、問いの材料になる量にするための数
        let screenshots = (1...10).map { screenNumber in
            // めくりの動きと、本文の上に 2 秒出る表示が終わってから撮るための 3 秒
            sleep(3)
            XCTAssertTrue(pageNumber.label.hasPrefix("\(screenNumber) / "), "ページがめくれていない (表示: \(pageNumber.label))")
            let screenshot = captureScreen(name: "real-reading-vertical-screen-\(screenNumber)")
            app.swipeRight()
            return screenshot
        }
        app.terminate()

        let pageText = try readAndAnswerQuiz(
            screenshots: screenshots,
            asksOnlyModelJudgedQuestions: false,
            namePrefix: "real-reading-vertical"
        )
        // 縦書きの行の順が入れ替わらないことを、本文に出る順で確かめる
        let positions = ["独りでぶらぶら", "池の中に咲いている", "極楽は丁度朝なのでございましょう"].map { pageText.range(of: $0)?.lowerBound }
        XCTAssertFalse(positions.contains(nil), "履歴に、読んだ本文が残っていない: \(pageText)")
        XCTAssertEqual(positions.compactMap(\.self), positions.compactMap(\.self).sorted(), "行の順が入れ替わっている: \(pageText)")
    }
}
