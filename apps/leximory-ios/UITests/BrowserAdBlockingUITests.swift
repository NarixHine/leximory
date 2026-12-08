import XCTest

final class BrowserAdBlockingUITests: XCTestCase {
    /// A page of 设定: a change applies at once, with no 应用 or 取消, and the row shows it on return.
    @MainActor func testHomeSettingsApplyAtOnceAndKeepWebsiteControlsOutOfHome() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        openSettings(app)
        let global = app.switches["ad-blocking-enabled"]
        let initial = global.value as? String
        XCTAssertFalse(app.switches["ad-blocking-site"].exists)
        XCTAssertFalse(app.buttons["ad-blocking-confirm"].exists)
        XCTAssertFalse(app.buttons["ad-blocking-cancel"].exists)
        toggle(global)
        back(app)
        let entry = app.buttons["settings-ad-blocking"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        let changed = initial == "1" ? "关闭" : "打开"
        expectation(for: NSPredicate(format: "label CONTAINS %@", changed), evaluatedWith: entry)
        waitForExpectations(timeout: 10)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Ad blocking row after a change"; attachment.lifetime = .keepAlways; add(attachment)
        openSettings(app)
        XCTAssertNotEqual(global.value as? String, initial)
        toggle(global)
        back(app)
    }

    @MainActor func testWebsiteSettingsShowTheExactHostAndApplyOnNextLoad() throws {
        let server = try BrowserPageServer()
        defer { server.listener.cancel() }
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures", "--workspace-webpage-url", server.url]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        XCTAssertTrue(app.buttons["browser-magic-save"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.webViews.staticTexts["A quiet forest"].waitForExistence(timeout: 15))
        openSettings(app)
        let global = app.switches["ad-blocking-enabled"]
        let initiallyEnabled = global.value as? String == "1"
        if !initiallyEnabled { toggle(global) }
        let site = app.switches["ad-blocking-site"]
        XCTAssertTrue(site.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["127.0.0.1"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "重新载入后生效")).firstMatch.exists)
        let initialSiteValue = site.value as? String
        toggle(site)
        XCTAssertTrue(app.buttons["ad-blocking-exceptions"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Website ad blocking in 设定"; attachment.lifetime = .keepAlways; add(attachment)
        toggle(site)
        XCTAssertEqual(site.value as? String, initialSiteValue)
        if !initiallyEnabled { toggle(global) }
        back(app)
    }

    @MainActor private func back(_ app: XCUIApplication) {
        let back = app.navigationBars["广告拦截"].buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
    }

    @MainActor private func toggle(_ control: XCUIElement) {
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    }

    /// Ad blocking is a page of 设定; reuse 设定 when it is already open.
    @MainActor private func openSettings(_ app: XCUIApplication) {
        let entry = app.buttons["settings-ad-blocking"]
        if !entry.exists {
            let more = app.buttons["browser-more"]
            XCTAssertTrue(more.waitForExistence(timeout: 15))
            more.tap()
            let settings = app.buttons["设定"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.switches["ad-blocking-enabled"].waitForExistence(timeout: 5))
    }
}
