import XCTest

/// 開発者メニューのフィードバックの機能の ON/OFF で、読書中の案内・クイズの画面と履歴の読書の画面のフィードバックのボタン・共有シートが
/// 出る・出ないを操作して確かめ、画面のスクリーンショットをテスト結果に添付する UI テスト。
///
/// 画面の取り込みは iOS Simulator で動かず、端末内のモデルは CI の runner で応答するかを確かめていないため、開発者メニューで偽の取り込みと偽のクイズに切り替えて確かめる。
final class FeedbackButtonTests: XCTestCase {
    /// 今の画面を `name` の名前でテスト結果に添付する。
    @MainActor
    private func attachScreenshot(app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// `element` が `predicateFormat` の条件を満たすまで待つ。待ちの上限を過ぎても満たさない時はテストを失敗にする。
    @MainActor
    private func assertEventually(element: XCUIElement, predicateFormat: String, argument: CVarArg) {
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: predicateFormat, argument), object: element)],
                timeout: sameScreenChangeWaitTimeout
            ),
            .completed,
            "\(element) が \(predicateFormat) (\(argument)) にならなかった (表示: \(element.exists ? element.label : "要素が無い"))"
        )
    }

    /// 開いている開発者メニューの末尾まで送り、フィードバックの機能の切り替えを押して、状態の表示が `currentState` から `nextState` (「オフ」か「オン」) に変わるまで待つ。
    @MainActor
    private func toggleFeedback(app: XCUIApplication, currentState: String, nextState: String) {
        let feedbackToggleButton = app.buttons["developer_menu_toggle_feedback"]
        // 上限の 15 回は、メニューの section の数 (開発者メニューの 9 つと問いの作り方の 5 つ) を 1 回に 1 つずつしか送れなくても、末尾のフィードバックまで届く回数。
        for _ in 0..<15 where !(feedbackToggleButton.exists && feedbackToggleButton.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(feedbackToggleButton.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        XCTAssertEqual(app.staticTexts["developer_menu_feedback_state"].label, currentState)
        feedbackToggleButton.tap()
        assertEventually(element: app.staticTexts["developer_menu_feedback_state"], predicateFormat: "label == %@", argument: nextState)
    }

    /// 起動直後の一覧から、読書を偽の取り込みに、クイズを、切り替えを `fakeQuizBehaviorTapCount` 回押して `fakeQuizBehaviorLabel` の動きの偽のクイズに切り替え (`turnsOnFeedback` の時はフィードバックの機能もオンにし)、
    /// 名前が「潮見町の灯台日誌」の本を登録して読書を始める。読書中の画面が出るまで待つ。
    @MainActor
    private func startFakeReading(app: XCUIApplication, turnsOnFeedback: Bool, fakeQuizBehaviorTapCount: Int, fakeQuizBehaviorLabel: String) {
        // GitHub の runner の Simulator は起動直後の描画が遅いことがあるため、待ちの上限を長めに取る (ScreenshotTests と同じ値)。
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: 30))
        app.buttons["developer_menu_entrance"].tap()
        XCTAssertTrue(app.buttons["developer_menu_toggle_fake_reading"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["developer_menu_toggle_fake_reading"].tap()
        assertEventually(element: app.staticTexts["developer_menu_uses_fake_reading_state"], predicateFormat: "label == %@", argument: "オン")
        // クイズの切り替えは一覧の下にあり、画面に入っていないことがあるため、上へ送ってから押す。
        app.swipeUp()
        XCTAssertTrue(app.buttons["developer_menu_cycle_fake_quiz_behavior"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        for _ in 0..<fakeQuizBehaviorTapCount {
            app.buttons["developer_menu_cycle_fake_quiz_behavior"].tap()
        }
        assertEventually(element: app.staticTexts["developer_menu_fake_quiz_behavior_state"], predicateFormat: "label == %@", argument: fakeQuizBehaviorLabel)
        selectNotPurchasedFakePurchase(app: app)
        if turnsOnFeedback {
            toggleFeedback(app: app, currentState: "オフ", nextState: "オン")
            attachScreenshot(app: app, name: "feedback-developer-menu")
        }
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(app.buttons["book_registration_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["book_registration_entrance"].tap()
        XCTAssertTrue(app.textFields["book_registration_title_field"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        typeTextAfterKeyboardFocus(element: app.textFields["book_registration_title_field"], text: "潮見町の灯台日誌")
        app.buttons["book_registration_submit"].tap()
        XCTAssertTrue(app.buttons["book_list_row"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["book_list_row"].tap()
        XCTAssertTrue(app.buttons["reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["reading_start"].tap()
        agreeToScreenCaptureAfterGuide(app: app)
        XCTAssertTrue(app.buttons["reading_end"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
    }

    /// フィードバックのボタンを押し、メモを書く確認に `expectedMessage` を含む案内が出ることを確かめて、その確認の alert を返す。
    @MainActor
    private func openFeedbackMemo(app: XCUIApplication, expectedMessage: String) -> XCUIElement {
        app.buttons["feedback_button"].tap()
        let memoAlert = app.alerts["フィードバックを送る"]
        XCTAssertTrue(memoAlert.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        XCTAssertTrue(
            memoAlert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", expectedMessage)).firstMatch.exists,
            "メモを書く確認に「\(expectedMessage)」が出ていない (表示: \(memoAlert.staticTexts.allElementsBoundByIndex.map(\.label)))"
        )
        return memoAlert
    }

    /// フィードバックのボタンを押し、メモを書く確認に `expectedMessage` を含む案内が出ることを確かめてから、「ファイルを作って送る」を押して共有シートが出るまで待つ。
    /// 確認を `<screenshotNamePrefix>-memo`、共有シートを `<screenshotNamePrefix>-share-sheet` の名前で添付する。
    @MainActor
    private func shareFeedback(app: XCUIApplication, expectedMessage: String, screenshotNamePrefix: String) {
        let memoAlert = openFeedbackMemo(app: app, expectedMessage: expectedMessage)
        XCTAssertTrue(memoAlert.textFields.firstMatch.exists)
        attachScreenshot(app: app, name: "\(screenshotNamePrefix)-memo")
        // iOS 27 の alert は同じボタンを 2 つの要素として見せる (CI で「Multiple matching elements found」になった) ため、最初の要素を押す。
        memoAlert.buttons["ファイルを作って送る"].firstMatch.tap()

        // 共有シートは iOS の画面で、XCUITest からは iOS の版によって ActivityListView か UIActivityContentView の識別子で見える。
        let activityListView = app.otherElements["ActivityListView"]
        let activityContentView = app.navigationBars["UIActivityContentView"]
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in activityListView.exists || activityContentView.exists }, object: nil)],
                timeout: sameScreenChangeWaitTimeout
            ),
            .completed,
            "共有シートが出なかった"
        )
        XCTAssertFalse(app.alerts["ファイルを作れませんでした"].exists)
        // 共有シートの要素は中身が描かれる前から見つかり、その時に撮ると暗くなった背景だけが写る (CI で観測した)。
        // 共有するファイルの名前か、どのファイルにも出る「Copy」(Simulator の言語は英語) が押せる状態になるまで待ってから撮る。
        assertEventually(
            element: app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ OR label == %@", "doquiz-feedback-", "Copy")).firstMatch,
            predicateFormat: "isHittable == %@",
            argument: NSNumber(value: true)
        )
        attachScreenshot(app: app, name: "\(screenshotNamePrefix)-share-sheet")
    }

    /// フィードバックの機能をオンにすると、読書中の画面に動画を残している案内が出る。読書を終えると、クイズの画面の上に答える前も答えた後もフィードバックのボタンが出て、
    /// 押すとメモを書く確認に動画を入れる案内が出て、「ファイルを作って送る」で共有シートが開く。
    /// 読書中の画面を `feedback-reading`、クイズの答える前を `feedback-quiz`、答えた後を `feedback-quiz-answered` の名前で添付する。
    @MainActor
    func testオンの時は読書中の案内とクイズの画面のボタンが出て共有シートが開く() {
        let app = launchAppWithInMemoryStore()
        startFakeReading(app: app, turnsOnFeedback: true, fakeQuizBehaviorTapCount: 1, fakeQuizBehaviorLabel: "問いを返す")
        XCTAssertTrue(app.staticTexts["reading_feedback_recording_notice"].exists)
        XCTAssertFalse(app.staticTexts["画面の画像は保存しません"].exists)
        attachScreenshot(app: app, name: "feedback-reading")
        app.buttons["reading_end"].tap()

        XCTAssertTrue(app.staticTexts["quiz_position"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        XCTAssertTrue(app.buttons["feedback_button"].exists)
        attachScreenshot(app: app, name: "feedback-quiz")
        app.buttons["quiz_choice_1"].tap()
        XCTAssertTrue(app.staticTexts["quiz_judgement"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        XCTAssertTrue(app.buttons["feedback_button"].exists)
        attachScreenshot(app: app, name: "feedback-quiz-answered")

        shareFeedback(app: app, expectedMessage: "読書中の動画と問いの中身を1つのファイルにします", screenshotNamePrefix: "feedback-quiz")
    }

    /// フィードバックの機能がオフ (既定) の時は、読書中の画面は画像を保存しない案内のままで、クイズの画面にフィードバックのボタンが出ない。
    /// クイズの画面を `feedback-off-quiz` の名前で添付する。
    @MainActor
    func testオフの時は読書中の案内が変わらずクイズの画面にボタンが出ない() {
        let app = launchAppWithInMemoryStore()
        startFakeReading(app: app, turnsOnFeedback: false, fakeQuizBehaviorTapCount: 1, fakeQuizBehaviorLabel: "問いを返す")
        XCTAssertFalse(app.staticTexts["reading_feedback_recording_notice"].exists)
        XCTAssertTrue(app.staticTexts["画面の画像は保存しません"].exists)
        app.buttons["reading_end"].tap()

        XCTAssertTrue(app.staticTexts["quiz_position"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        XCTAssertFalse(app.buttons["feedback_button"].exists)
        app.buttons["quiz_choice_1"].tap()
        XCTAssertTrue(app.staticTexts["quiz_judgement"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        XCTAssertFalse(app.buttons["feedback_button"].exists)
        attachScreenshot(app: app, name: "feedback-off-quiz")
    }

    /// オンにして読書を終えた直後は動画が残っていて、開発者メニューでオフにすると動画が消える (オンに戻して履歴から開くと、動画が残っていない案内になる)。
    /// 問いを返さない偽のクイズにするのは、問いに答えずに本の画面へ戻れるため。
    @MainActor
    func test開発者メニューでオフにすると読書の動画が消える() {
        let app = launchAppWithInMemoryStore()
        startFakeReading(app: app, turnsOnFeedback: true, fakeQuizBehaviorTapCount: 2, fakeQuizBehaviorLabel: "問いを返さない")
        XCTAssertTrue(app.staticTexts["reading_feedback_recording_notice"].exists)
        app.buttons["reading_end"].tap()
        XCTAssertTrue(app.buttons["quiz_leave"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        openFeedbackMemo(app: app, expectedMessage: "読書中の動画と問いの中身を1つのファイルにします").buttons["やめる"].firstMatch.tap()
        app.buttons["quiz_leave"].tap()

        XCTAssertTrue(app.buttons["reading_start"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["developer_menu_entrance"].tap()
        toggleFeedback(app: app, currentState: "オン", nextState: "オフ")
        toggleFeedback(app: app, currentState: "オフ", nextState: "オン")
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(app.buttons["book_list_row"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["book_list_row"].tap()
        XCTAssertTrue(app.buttons["history_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["history_entrance"].tap()
        XCTAssertTrue(app.buttons["history_reading_session"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["history_reading_session"].tap()
        XCTAssertTrue(app.buttons["feedback_button"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        _ = openFeedbackMemo(app: app, expectedMessage: "この読書の動画は残っていません")
    }

    /// 見本のデータの読書の記録を履歴から開くと、フィードバックの機能がオンの時だけ、画面の上にフィードバックのボタンが出る。
    /// 見本の読書には動画が無いため、押すと動画が残っていない案内が出て、問いの中身だけのファイルで共有シートが開く。
    /// オフの時の履歴の読書の画面を `feedback-off-history`、オンの時を `feedback-history` の名前で添付する。
    @MainActor
    func test履歴の読書の画面はオンの時だけボタンが出て動画が無い時はその案内が出る() {
        let app = launchAppWithInMemoryStore()
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: 30))
        app.buttons["developer_menu_entrance"].tap()
        XCTAssertTrue(app.buttons["developer_menu_replace_sample_data"].waitForExistence(timeout: 30))
        app.buttons["developer_menu_replace_sample_data"].tap()
        assertEventually(element: app.staticTexts["developer_menu_answer_count"], predicateFormat: "label == %@", argument: "7")
        app.navigationBars.buttons.firstMatch.tap()

        let bookListRow = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "book_list_row", "潮見町の灯台日誌")).firstMatch
        XCTAssertTrue(bookListRow.waitForExistence(timeout: 30))
        bookListRow.tap()
        XCTAssertTrue(app.buttons["history_entrance"].waitForExistence(timeout: 30))
        app.buttons["history_entrance"].tap()
        XCTAssertTrue(app.buttons["history_reading_session"].waitForExistence(timeout: 30))
        app.buttons.matching(identifier: "history_reading_session").element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["reading_session_history_counts"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["feedback_button"].exists)
        attachScreenshot(app: app, name: "feedback-off-history")

        // 一覧まで 1 画面ずつ戻ってオンにし、同じ読書の記録を開き直す。戻るたびに、戻った先の画面が出るまで待つ (切り替わりの途中で次の戻るを押さないため)。
        for previousScreenElement in [app.buttons["history_reading_session"], app.buttons["history_entrance"], app.buttons["developer_menu_entrance"]] {
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(previousScreenElement.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        }
        app.buttons["developer_menu_entrance"].tap()
        toggleFeedback(app: app, currentState: "オフ", nextState: "オン")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(bookListRow.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        bookListRow.tap()
        XCTAssertTrue(app.buttons["history_entrance"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons["history_entrance"].tap()
        XCTAssertTrue(app.buttons["history_reading_session"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        app.buttons.matching(identifier: "history_reading_session").element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["feedback_button"].waitForExistence(timeout: sameScreenChangeWaitTimeout))
        attachScreenshot(app: app, name: "feedback-history")

        shareFeedback(app: app, expectedMessage: "この読書の動画は残っていません", screenshotNamePrefix: "feedback-history")
    }
}
