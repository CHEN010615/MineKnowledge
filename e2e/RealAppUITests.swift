import XCTest

// Run against an empty MineKnowledge installation on a dedicated iOS simulator.
final class RealAppUITests: XCTestCase {
    @MainActor
    func testFreshLaunchOfflineSearchAndHistoryAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let ask = app.tabBars.buttons["问答"]
        XCTAssertTrue(ask.waitForExistence(timeout: 30))
        XCTAssertTrue(ask.isSelected)
        XCTAssertTrue(app.segmentedControls["ask.mode"].buttons["不联网检索"].isSelected)
        XCTAssertTrue(app.staticTexts["先到「资料」导入 PDF，再到「向量库」建库"].waitForExistence(timeout: 10))
        let query = app.textFields["search.query"]
        XCTAssertTrue(query.exists)
        let submit = app.buttons["search.submit"]
        XCTAssertTrue(submit.exists)
        XCTAssertFalse(submit.isEnabled)
        capture(app, "空库 · 默认不联网检索")

        query.tap()
        query.typeText("123")
        XCTAssertEqual(query.value as? String, "123")
        XCTAssertFalse(submit.isEnabled)
        app.buttons["完成"].tap()
        checkEmptyHistory(app)

        app.terminate()
        app.launch()
        checkEmptyHistory(app)
        capture(app, "重启 · 未提交的检索未产生历史")
    }

    @MainActor
    func testCoreVersionAndModelSettingsWithoutCredentials() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let settings = app.tabBars.buttons["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        let version = app.staticTexts["mkcore.version"]
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        XCTAssertEqual(version.label, "0.3.0")
        let providers = app.buttons["settings-providers"]
        XCTAssertTrue(providers.exists)
        app.buttons["settings-embedding"].tap()
        XCTAssertTrue(app.buttons["settings-download-current"].waitForExistence(timeout: 10))
        let switchModel = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "settings-switch-model-")
        ).firstMatch
        XCTAssertTrue(switchModel.exists)
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(providers.waitForExistence(timeout: 10))
        providers.tap()
        XCTAssertTrue(app.buttons["settings-default-model"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings-add-provider"].exists)
        for name in ["OpenAI", "Anthropic", "DeepSeek"] {
            XCTAssertTrue(app.staticTexts[name].firstMatch.exists, name)
        }
        capture(app, "模型接入 · 内置目录")
        app.staticTexts["OpenAI"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["未设置 API Key"].waitForExistence(timeout: 10))
        app.buttons["settings-edit-connection"].tap()
        let model = app.textFields["settings-connection-model"]
        XCTAssertTrue(model.waitForExistence(timeout: 10))
        XCTAssertEqual(model.value as? String, "gpt-4o")
        XCTAssertTrue(app.secureTextFields["settings-provider-key"].exists)
        XCTAssertFalse(app.textFields["settings-provider-url"].exists)
        app.buttons["settings-test-models"].tap()
        app.buttons["gpt-4o-mini"].tap()
        XCTAssertEqual(model.value as? String, "gpt-4o-mini")
        for id in ["settings-test-connection", "settings-provider-save"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.exists, id)
            XCTAssertFalse(button.isEnabled, id)
        }
    }

    @MainActor
    private func checkEmptyHistory(_ app: XCUIApplication) {
        let history = app.tabBars.buttons["历史"]
        XCTAssertTrue(history.waitForExistence(timeout: 30))
        history.tap()
        XCTAssertTrue(app.navigationBars["历史记录"].waitForExistence(timeout: 10))
        let empty = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "还没有历史记录")
        ).firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["history.search"].firstMatch.exists)
        XCTAssertFalse(app.buttons["history.chat"].firstMatch.exists)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
