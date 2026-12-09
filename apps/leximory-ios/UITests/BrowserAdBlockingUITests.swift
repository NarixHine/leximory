import XCTest

final class BrowserAdBlockingUITests: XCTestCase {
    /// 网页广告拦截 is a switch in 设定: it applies at once, with no page, 应用 or 取消, and holds
    /// when 设定 opens again. Away from a webpage there is no site switch.
    @MainActor func testHomeSettingsApplyAtOnceAndKeepWebsiteControlsOutOfHome() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        openSettings(app)
        let global = app.switches["settings-ad-blocking"]
        let initial = global.value as? String
        XCTAssertFalse(app.switches["settings-ad-blocking-site"].exists)
        toggle(global)
        XCTAssertFalse(app.navigationBars["广告拦截"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "网页广告拦截 after a change"; attachment.lifetime = .keepAlways; add(attachment)
        // Wait for the rules to apply before reopening, then check the choice held.
        expectation(for: NSPredicate(format: "value != %@", initial ?? ""), evaluatedWith: global)
        waitForExpectations(timeout: 10)
        // Away from a webpage there is nothing to reload, so the switch adds no note.
        XCTAssertEqual(global.label, "网页广告拦截")
        closeSettings(app)
        openSettings(app)
        XCTAssertNotEqual(global.value as? String, initial)
        toggle(global)
        expectation(for: NSPredicate(format: "value == %@", initial ?? ""), evaluatedWith: global)
        waitForExpectations(timeout: 10)
        closeSettings(app)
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
        let global = app.switches["settings-ad-blocking"]
        let initiallyEnabled = global.value as? String == "1"
        if !initiallyEnabled { toggle(global) }
        let site = app.switches["settings-ad-blocking-site"]
        XCTAssertTrue(site.waitForExistence(timeout: 5))
        XCTAssertTrue(site.label.contains("127.0.0.1"), site.label)
        XCTAssertFalse(site.label.contains("重新载入后生效"))
        let initialSiteValue = site.value as? String
        toggle(site)
        expectation(for: NSPredicate(format: "value != %@", initialSiteValue ?? ""), evaluatedWith: site)
        waitForExpectations(timeout: 10)
        // The changed switch says when it takes effect, beneath its own title.
        XCTAssertTrue(site.label.contains("重新载入后生效"), site.label)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Website ad blocking in 设定"; attachment.lifetime = .keepAlways; add(attachment)
        // Turning blocking off hides the site switch; the site's choice waits for it.
        toggle(global)
        XCTAssertTrue(site.waitForNonExistence(timeout: 5))
        toggle(global)
        XCTAssertTrue(site.waitForExistence(timeout: 5))
        XCTAssertNotEqual(site.value as? String, initialSiteValue)
        toggle(site)
        expectation(for: NSPredicate(format: "value == %@", initialSiteValue ?? ""), evaluatedWith: site)
        waitForExpectations(timeout: 10)
        // Undone, there is nothing to reload.
        XCTAssertFalse(site.label.contains("重新载入后生效"), site.label)
        if !initiallyEnabled { toggle(global) }
        closeSettings(app)
    }

    @MainActor private func toggle(_ control: XCUIElement) {
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    }

    @MainActor private func openSettings(_ app: XCUIApplication) {
        let more = app.buttons["browser-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        let settings = app.buttons["设定"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let entry = app.switches["settings-ad-blocking"]
        if !entry.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }

    @MainActor private func closeSettings(_ app: XCUIApplication) {
        let close = app.buttons["settings-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }
}
