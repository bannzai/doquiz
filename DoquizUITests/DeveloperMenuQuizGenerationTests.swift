import XCTest

/// 開発者メニューで問いの作り方 (入力とモデル) と、問いと判定の指示の文の候補を選べ、選べない組み合わせが理由付きで押せないことを操作して確かめ、
/// メニューのスクリーンショットをテスト結果に添付する UI テスト。
final class DeveloperMenuQuizGenerationTests: XCTestCase {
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
    private func assertEventually(element: XCUIElement, predicateFormat: String) {
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: predicateFormat), object: element)],
                timeout: sameScreenChangeWaitTimeout
            ),
            .completed,
            "\(element) が \(predicateFormat) にならなかった"
        )
    }

    /// `element` が押せる位置に来るまで、開発者メニューを送る。先に上へ (メニューの末尾の方へ) 送り、届かなければ下へ戻す。
    /// 上限の 16 回は、section を 1 回に 1 つずつしか送れなくても、メニューの先頭から問いの作り方の section (メニューの末尾) まで届く回数
    /// (指示の文の候補の section 2 つを足す前の 12 回に、余裕を足した数)。
    @MainActor
    private func scrollUntilHittable(app: XCUIApplication, element: XCUIElement) {
        for _ in 0..<16 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        for _ in 0..<16 where !(element.exists && element.isHittable) {
            app.swipeDown()
        }
        XCTAssertTrue(element.waitForExistence(timeout: sameScreenChangeWaitTimeout))
        // 下へ送って届いた行は、ナビゲーションバーの裏に隠れたまま isHittable が true になり、押すとナビゲーションバーに当たる
        // (CI の run 48492104583 の失敗の画面で確かめた)。行の上端がバーの下端より下に来るまで、画面を少しずつ下へ送る。
        // 上限の 4 回は、1 回に 200pt 送るため、バーの高さ (54pt) と行の高さを足しても 1 回で足りるところに余裕を足した数
        for _ in 0..<4 where element.frame.minY < app.navigationBars.firstMatch.frame.maxY {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 200)))
        }
        XCTAssertGreaterThanOrEqual(element.frame.minY, app.navigationBars.firstMatch.frame.maxY, "\(element) がナビゲーションバーの裏に隠れたまま")
    }

    /// OpenAI の API キーを保存していない時は、OpenAI を選べず「API キーが保存されていない」が出る。
    /// キーを保存すると選べるようになり、OpenAI を選ぶと、画像を受け付けないため「ページの画像」を選べず理由が出る。
    /// キーを消すと、また選べなくなる。
    @MainActor
    func test開発者メニューで問いの作り方を選べ選べない組み合わせは理由付きで押せない() {
        let app = launchAppWithInMemoryStore()
        // GitHub の runner の Simulator は起動直後の描画が遅いことがあるため、待ちの上限を長めに取る (ScreenshotTests と同じ値)。
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: 30))
        app.buttons["developer_menu_entrance"].tap()
        XCTAssertTrue(app.buttons["developer_menu_replace_sample_data"].waitForExistence(timeout: sameScreenChangeWaitTimeout))

        // UI テストの起動はキーの無いメモリの中の保存先から始まるが、キーが無い時に消しても何も起きないことも合わせて確かめる。
        let deleteOpenAIKeyButton = app.buttons["developer_menu_delete_api_key_openAI"]
        scrollUntilHittable(app: app, element: deleteOpenAIKeyButton)
        deleteOpenAIKeyButton.tap()
        // 状態の行は消すボタンの行の 1 つ下にあり、消すボタンが画面の下端で押せる位置に来た時は画面の外に残る。
        // 画面の外の行は要素の一覧に出ないことがあるため、読む前に画面に出す
        // (CI の run 49034833717 で、上へ 4 回送った所で消すボタンが押せる位置に来て押し、状態の文字が要素の一覧に無く落ちた)。
        let openAIKeyState = app.staticTexts["developer_menu_api_key_state_openAI"]
        scrollUntilHittable(app: app, element: openAIKeyState)
        XCTAssertEqual(openAIKeyState.label, "保存していない")

        let pageTextRow = app.buttons["developer_menu_quiz_generation_input_pageText"]
        let onDeviceRow = app.buttons["developer_menu_quiz_generation_model_onDevice"]
        let openAIRow = app.buttons["developer_menu_quiz_generation_model_openAI"]
        scrollUntilHittable(app: app, element: pageTextRow)
        XCTAssertTrue(pageTextRow.isSelected)
        scrollUntilHittable(app: app, element: onDeviceRow)
        XCTAssertTrue(onDeviceRow.isSelected)
        scrollUntilHittable(app: app, element: openAIRow)
        XCTAssertFalse(openAIRow.isEnabled)
        XCTAssertTrue(app.buttons["developer_menu_quiz_generation_model_openAI"].label.contains("API キーが保存されていない"))
        attachScreenshot(app: app, name: "quiz-generation-openai-without-key")

        let openAIKeyField = app.secureTextFields["developer_menu_api_key_field_openAI"]
        scrollUntilHittable(app: app, element: openAIKeyField)
        typeTextAfterKeyboardFocus(element: openAIKeyField, text: "ui-test-key")
        // キーボードを閉じる (開いたままだと、メニューを送る操作がキーボードに当たり、上の行まで戻れないため。前の版の CI の実測)
        openAIKeyField.typeText("\n")
        app.buttons["developer_menu_save_api_key_openAI"].tap()
        // 画面に出してから読む理由は、上の消すボタンを押した後と同じ
        scrollUntilHittable(app: app, element: openAIKeyState)
        assertEventually(element: openAIKeyState, predicateFormat: "label == '保存済み'")

        scrollUntilHittable(app: app, element: openAIRow)
        assertEventually(element: openAIRow, predicateFormat: "isEnabled == true")
        openAIRow.tap()
        assertEventually(element: openAIRow, predicateFormat: "isSelected == true")
        scrollUntilHittable(app: app, element: onDeviceRow)
        XCTAssertFalse(onDeviceRow.isSelected)
        let pageImageRow = app.buttons["developer_menu_quiz_generation_input_pageImage"]
        scrollUntilHittable(app: app, element: pageImageRow)
        XCTAssertFalse(pageImageRow.isEnabled)
        XCTAssertTrue(app.buttons["developer_menu_quiz_generation_input_pageImage"].label.contains("このモデルは画像を受け付けない"))
        attachScreenshot(app: app, name: "quiz-generation-openai-selected")

        scrollUntilHittable(app: app, element: deleteOpenAIKeyButton)
        deleteOpenAIKeyButton.tap()
        scrollUntilHittable(app: app, element: openAIRow)
        assertEventually(element: openAIRow, predicateFormat: "isEnabled == false")
        XCTAssertTrue(app.buttons["developer_menu_quiz_generation_model_openAI"].label.contains("API キーが保存されていない"))
    }

    /// Claude は API キーを持たず App Attest で呼ぶため、client ID が無い今のビルドでは、値段の安いモデルと質の高いモデルのどちらも理由が出て選べず、
    /// API キーの欄も出ない。PCC を使う許可 (entitlement) は、iOS のアプリが署名を読まずに固定値で「ある」と扱うため (`iOSEntitlementNames`)、
    /// entitlement が入らない署名の無いビルドでも、選べない理由は entitlement にならない
    /// (CI の runner の iOS Simulator で PCC が使えるかは確かめていないため、選べるかは見ない)。
    /// client ID を持つビルド (owner の手元で `.envrc` が client ID を export している時) では、iOS Simulator で理由が App Attest になるため飛ばす。
    @MainActor
    func test開発者メニューのClaudeはclientIDが無い間は選べない() throws {
        let app = launchAppWithInMemoryStore()
        // 待ちの上限の理由は上のテストと同じ
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: 30))
        app.buttons["developer_menu_entrance"].tap()
        XCTAssertTrue(app.buttons["developer_menu_replace_sample_data"].waitForExistence(timeout: sameScreenChangeWaitTimeout))

        let claudeHaikuRow = app.buttons["developer_menu_quiz_generation_model_claudeHaiku"]
        let claudeOpusRow = app.buttons["developer_menu_quiz_generation_model_claudeOpus"]
        let privateCloudComputeRow = app.buttons["developer_menu_quiz_generation_model_privateCloudCompute"]
        scrollUntilHittable(app: app, element: privateCloudComputeRow)
        XCTAssertTrue(privateCloudComputeRow.label.contains("PCC"))
        XCTAssertFalse(privateCloudComputeRow.label.contains("PCC を使う許可 (entitlement) がこのビルドに付いていない"))
        scrollUntilHittable(app: app, element: claudeHaikuRow)
        if claudeHaikuRow.label.contains("この端末は App Attest を使えない") {
            throw XCTSkip("このビルドは client ID を持つため、client ID が無い時の理由を確かめられない")
        }
        XCTAssertFalse(claudeHaikuRow.isEnabled)
        XCTAssertTrue(claudeHaikuRow.label.contains("Claude を呼ぶ client ID (App Attest) がまだ無い"))
        scrollUntilHittable(app: app, element: claudeOpusRow)
        XCTAssertFalse(claudeOpusRow.isEnabled)
        XCTAssertTrue(claudeOpusRow.label.contains("Claude を呼ぶ client ID (App Attest) がまだ無い"))
        attachScreenshot(app: app, name: "quiz-generation-claude-without-client-id")

        // OpenAI の欄が出ていることを確かめてから、Claude の欄が無いことを確かめる (欄の section が出る前に無いと判定しないため)
        scrollUntilHittable(app: app, element: app.secureTextFields["developer_menu_api_key_field_openAI"])
        XCTAssertFalse(app.secureTextFields["developer_menu_api_key_field_claudeHaiku"].exists)
        XCTAssertFalse(app.secureTextFields["developer_menu_api_key_field_claudeOpus"].exists)
        XCTAssertFalse(app.secureTextFields["developer_menu_api_key_field_anthropic"].exists)
        attachScreenshot(app: app, name: "quiz-generation-api-key-fields-without-claude")
    }

    /// 指示の文の候補は、選んでいない時は配るビルドの候補 (`releasedQuestionPromptCandidate` と `releasedJudgementPromptCandidate`) が選ばれていて、
    /// main の文 (original) を押すとそれが選ばれる。押した後は、ほかの UI テストに残さないため配るビルドの候補に戻す。
    @MainActor
    func test開発者メニューで指示の文の候補を選べる() {
        let app = launchAppWithInMemoryStore()
        // 待ちの上限の理由は上のテストと同じ
        XCTAssertTrue(app.buttons["developer_menu_entrance"].waitForExistence(timeout: 30))
        app.buttons["developer_menu_entrance"].tap()
        XCTAssertTrue(app.buttons["developer_menu_replace_sample_data"].waitForExistence(timeout: sameScreenChangeWaitTimeout))

        let releasedQuestionRow = app.buttons["developer_menu_question_prompt_candidate_balancedSummaryAnswer"]
        let originalQuestionRow = app.buttons["developer_menu_question_prompt_candidate_original"]
        let releasedJudgementRow = app.buttons["developer_menu_judgement_prompt_candidate_pointsBeforeVerdictWithParaphraseExamples"]
        let originalJudgementRow = app.buttons["developer_menu_judgement_prompt_candidate_original"]
        scrollUntilHittable(app: app, element: releasedQuestionRow)
        XCTAssertTrue(releasedQuestionRow.isSelected)
        XCTAssertFalse(originalQuestionRow.isSelected)
        scrollUntilHittable(app: app, element: releasedJudgementRow)
        XCTAssertTrue(releasedJudgementRow.isSelected)
        attachScreenshot(app: app, name: "prompt-candidates-released")

        scrollUntilHittable(app: app, element: originalQuestionRow)
        originalQuestionRow.tap()
        assertEventually(element: originalQuestionRow, predicateFormat: "isSelected == true")
        XCTAssertFalse(releasedQuestionRow.isSelected)
        scrollUntilHittable(app: app, element: originalJudgementRow)
        originalJudgementRow.tap()
        assertEventually(element: originalJudgementRow, predicateFormat: "isSelected == true")
        attachScreenshot(app: app, name: "prompt-candidates-original")
        scrollUntilHittable(app: app, element: releasedJudgementRow)
        XCTAssertFalse(releasedJudgementRow.isSelected)

        scrollUntilHittable(app: app, element: releasedQuestionRow)
        releasedQuestionRow.tap()
        assertEventually(element: releasedQuestionRow, predicateFormat: "isSelected == true")
        scrollUntilHittable(app: app, element: releasedJudgementRow)
        releasedJudgementRow.tap()
        assertEventually(element: releasedJudgementRow, predicateFormat: "isSelected == true")
    }
}
