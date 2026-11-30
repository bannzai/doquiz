import XCTest

/// 開発者メニューで問いの作り方 (入力とモデル) を選べ、選べない組み合わせが理由付きで押せないことを操作して確かめ、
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

    /// `element` が押せる位置に来るまで、開発者メニューを上へ送る。
    /// 上限の 12 回は、section を 1 回に 1 つずつしか送れなくても、問いの作り方の section (メニューの末尾) まで届く回数。
    @MainActor
    private func scrollUntilHittable(app: XCUIApplication, element: XCUIElement) {
        for _ in 0..<12 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: sameScreenChangeWaitTimeout))
    }

    /// `element` が押せる位置に来るまで、開発者メニューを下へ戻す。上限の回数は `scrollUntilHittable` と同じ理由。
    @MainActor
    private func scrollBackUntilHittable(app: XCUIApplication, element: XCUIElement) {
        for _ in 0..<12 where !(element.exists && element.isHittable) {
            app.swipeDown()
        }
        XCTAssertTrue(element.waitForExistence(timeout: sameScreenChangeWaitTimeout))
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

        // Keychain は起動をまたいで残るため、前のテストが保存したキーを先に消す。
        let deleteOpenAIKeyButton = app.buttons["developer_menu_delete_api_key_openAI"]
        scrollUntilHittable(app: app, element: deleteOpenAIKeyButton)
        deleteOpenAIKeyButton.tap()
        XCTAssertEqual(app.staticTexts["developer_menu_api_key_state_openAI"].label, "保存していない")

        let pageTextRow = app.buttons["developer_menu_quiz_generation_input_pageText"]
        let onDeviceRow = app.buttons["developer_menu_quiz_generation_model_onDevice"]
        let openAIRow = app.buttons["developer_menu_quiz_generation_model_openAI"]
        scrollBackUntilHittable(app: app, element: pageTextRow)
        XCTAssertTrue(pageTextRow.isSelected)
        XCTAssertTrue(onDeviceRow.isSelected)
        XCTAssertFalse(openAIRow.isEnabled)
        XCTAssertEqual(app.staticTexts["developer_menu_quiz_generation_model_openAI_reason"].label, "API キーが保存されていない")
        attachScreenshot(app: app, name: "quiz-generation-openai-without-key")

        let openAIKeyField = app.secureTextFields["developer_menu_api_key_field_openAI"]
        scrollUntilHittable(app: app, element: openAIKeyField)
        typeTextAfterKeyboardFocus(element: openAIKeyField, text: "ui-test-key")
        app.buttons["developer_menu_save_api_key_openAI"].tap()
        assertEventually(element: app.staticTexts["developer_menu_api_key_state_openAI"], predicateFormat: "label == '保存済み'")

        scrollBackUntilHittable(app: app, element: openAIRow)
        assertEventually(element: openAIRow, predicateFormat: "isEnabled == true")
        openAIRow.tap()
        assertEventually(element: openAIRow, predicateFormat: "isSelected == true")
        XCTAssertFalse(onDeviceRow.isSelected)
        let pageImageRow = app.buttons["developer_menu_quiz_generation_input_pageImage"]
        scrollBackUntilHittable(app: app, element: pageImageRow)
        XCTAssertFalse(pageImageRow.isEnabled)
        XCTAssertEqual(app.staticTexts["developer_menu_quiz_generation_input_pageImage_reason"].label, "このモデルは画像を受け付けない")
        attachScreenshot(app: app, name: "quiz-generation-openai-selected")

        scrollUntilHittable(app: app, element: deleteOpenAIKeyButton)
        deleteOpenAIKeyButton.tap()
        scrollBackUntilHittable(app: app, element: openAIRow)
        assertEventually(element: openAIRow, predicateFormat: "isEnabled == false")
        XCTAssertEqual(app.staticTexts["developer_menu_quiz_generation_model_openAI_reason"].label, "API キーが保存されていない")
    }
}
