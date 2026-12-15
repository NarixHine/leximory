import XCTest

final class ReviewUITests: XCTestCase {
    @MainActor func testTimelineSeparatesTodayFromReviewableDates() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures", "--review-timeline-history-fixture"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }

        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        if !card.isHittable { app.swipeUp() }
        card.tap()
        XCTAssertTrue(app.buttons["review-word-review-today-0"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["明天可复习"].exists)
        XCTAssertTrue(app.buttons["继续复习"].isHittable)
        XCTAssertTrue(app.staticTexts["今天"].exists)
        XCTAssertFalse(app.staticTexts["10/13"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "周一")).firstMatch.exists)
        XCTAssertFalse(app.buttons["每日保存词汇量"].exists)
        for (verb, percent) in [("继续", 40), ("查看", 100), ("继续", 60), ("开始", 0)] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@",
                                                       verb, "复习进度 \(percent)%")).firstMatch
            for _ in 0..<4 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.isHittable)
            XCTAssertGreaterThanOrEqual(row.frame.height, 44)
            if percent == 100 {
                let lastWord = app.buttons["review-word-review-09-1"]
                XCTAssertGreaterThanOrEqual(row.frame.midY - lastWord.frame.maxY, 22)
            }
        }
    }

    @MainActor func testStreamingKeepsActivePromptAndDraft() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures", "--review-stream-fixture"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15)); card.tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        let words = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review-word-"))
        XCTAssertEqual(words.count, 5)
        for word in words.allElementsBoundByIndex {
            XCTAssertGreaterThanOrEqual(word.frame.width, 44)
            XCTAssertGreaterThanOrEqual(word.frame.height, 44)
        }
        day.tap()
        let loading = app.descendants(matching: .any)["review-loading"]
        let word = app.buttons["review-task-discover"]
        let laterWord = app.buttons["review-task-wonder"]
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        XCTAssertTrue(loading.exists)
        XCTAssertFalse(laterWord.exists)
        word.tap()
        let input = app.textViews["你的翻译"]
        XCTAssertTrue(input.waitForExistence(timeout: 5)); input.tap()
        input.typeText("We found a quiet place.")
        XCTAssertTrue(laterWord.waitForExistence(timeout: 12))
        XCTAssertTrue(loading.exists)
        XCTAssertEqual(input.value as? String, "We found a quiet place.")
        XCTAssertTrue(app.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "我们在河边发现了一个安静的地方。")).firstMatch.exists)
        XCTAssertTrue(loading.waitForNonExistence(timeout: 14))
        XCTAssertFalse(app.buttons["修改回答"].exists)
    }

    @MainActor func testHomeTimelineTranslationAndWriting() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        if !card.isHittable { app.swipeUp() }
        card.tap()
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        XCTAssertFalse(app.staticTexts["天连续复习"].exists)
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10)); day.tap()
        let scene = app.otherElements["review-lawn"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review-task-discover"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["review-task-连词成文"].exists)
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        XCTAssertFalse(app.buttons["返回"].exists)
        XCTAssertFalse(app.buttons["取消"].exists)
        let taskFrames = ["discover", "wonder", "river", "quiet", "connection"].map {
            ("review-task-" + $0, app.buttons["review-task-" + $0].frame)
        }
        let lawn = XCTAttachment(screenshot: app.screenshot()); lawn.name = "Review lawn"; lawn.lifetime = .keepAlways; add(lawn)
        app.buttons["review-task-discover"].tap()
        let editor = app.textViews["你的翻译"]
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review-task-discover"].exists, "The translation opens on the lawn")
        let composer = app.otherElements["review-composer"]
        let restingComposer = composer.frame
        XCTAssertLessThan(restingComposer.height, 100)
        // A short answer rests at the send button's height.
        let submit = composer.buttons["提交"]
        XCTAssertEqual(editor.frame.height, submit.frame.height, accuracy: 1)
        editor.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let movedAboveKeyboard = expectation(for: NSPredicate { _, _ in
            composer.frame.maxY < restingComposer.maxY - 100
        }, evaluatedWith: composer)
        wait(for: [movedAboveKeyboard], timeout: 5)
        let keyboardLayout = XCTAttachment(screenshot: app.screenshot()); keyboardLayout.name = "Review keyboard keeps lawn geometry"; keyboardLayout.lifetime = .keepAlways; add(keyboardLayout)
        for (identifier, frame) in taskFrames {
            let current = app.buttons[identifier].frame
            XCTAssertEqual(current.minX, frame.minX, accuracy: 1)
            XCTAssertEqual(current.minY, frame.minY, accuracy: 1)
            XCTAssertEqual(current.width, frame.width, accuracy: 1)
            XCTAssertEqual(current.height, frame.height, accuracy: 1)
        }
        XCTAssertLessThan(composer.frame.maxY, restingComposer.maxY - 100)
        XCTAssertLessThanOrEqual(composer.frame.maxY, app.keyboards.firstMatch.frame.minY)
        // Wrapping grows the field line by line, up to five lines.
        editor.typeText("We find a quiet place by the river, where the water moves slowly")
        XCTAssertGreaterThan(editor.frame.height, submit.frame.height + 10)
        editor.typeText(" and the reeds lean toward the evening light while the birds settle in the fields beyond the bridge and the hills")
        let longest = editor.frame.height
        XCTAssertLessThan(longest, 160)
        editor.typeText(" and the long road home over the meadow.")
        XCTAssertEqual(editor.frame.height, longest, accuracy: 1, "The field scrolls once it reaches its limit")
        editor.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 240))
        XCTAssertEqual(editor.frame.height, submit.frame.height, accuracy: 1)
        editor.typeText("We find a quiet place by the river.\n")
        XCTAssertTrue(app.staticTexts["你的回答"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["参考译文"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["意思传达得很清楚。"].exists)
        XCTAssertFalse(app.textViews["意思传达得很清楚。"].exists)
        XCTAssertFalse(app.staticTexts["点按标记处查看建议"].exists)
        XCTAssertFalse(app.buttons["参考译文"].exists)
        XCTAssertTrue(app.textViews["We discovered a quiet place by the river."].exists)
        XCTAssertFalse(app.staticTexts["We found"].exists, "Corrections appear in the answer popover, not separate cards")
        app.textViews["review-annotated-answer"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        XCTAssertTrue(app.staticTexts["润色建议"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textViews["We found"].exists)
        let correction = XCTAttachment(screenshot: app.screenshot()); correction.name = "Inline correction popover"; correction.lifetime = .keepAlways; add(correction)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertFalse(app.buttons["修改回答"].exists)
        XCTAssertFalse(app.images["checkmark.seal"].exists)
        app.buttons["后退"].tap()
        let writing = app.buttons["每日练笔"]
        if !writing.isHittable { app.swipeUp() }
        XCTAssertTrue(writing.waitForExistence(timeout: 5)); writing.tap()
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        let letter = app.textViews["写给小黑猫的话"]
        XCTAssertTrue(letter.waitForExistence(timeout: 5)); letter.tap(); letter.typeText("I discovered a quiet place today.")
        app.buttons["提交"].tap()
        XCTAssertTrue(app.staticTexts["小黑猫的回应"].waitForExistence(timeout: 12))
        let feedback = XCTAttachment(screenshot: app.screenshot()); feedback.name = "Daily writing feedback"; feedback.lifetime = .keepAlways; add(feedback)
        app.buttons["后退"].tap()
        app.buttons["后退"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 100%")).firstMatch.waitForExistence(timeout: 10))
    }
}

extension ReviewUITests {
    @MainActor func testDarkLargeTextReviewKeepsTasksReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures", "--dark-appearance", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        if !card.isHittable { app.swipeUp() }
        card.tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        if !day.isHittable { app.swipeUp() }
        day.tap()
        XCTAssertTrue(app.otherElements["review-lawn"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["review-task-连词成文"].exists)
        let word = app.buttons["review-task-discover"]
        for _ in 0..<4 where !word.isHittable { app.swipeUp() }
        XCTAssertTrue(word.isHittable)
        word.tap()
        XCTAssertTrue(app.textViews["你的翻译"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "Dark large-text translation"; screenshot.lifetime = .keepAlways; add(screenshot)
    }
}

extension ReviewUITests {
    @MainActor func testLandscapeLawnKeepsControlsWithinTheScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait; app.terminate(); app.launchArguments = []; app.launch() }
        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15)); card.tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10)); day.tap()
        XCTAssertTrue(app.buttons["review-task-discover"].waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscapeReady = expectation(for: NSPredicate { _, _ in
            app.frame.width > app.frame.height
        }, evaluatedWith: app)
        wait(for: [landscapeReady], timeout: 10)
        let word = app.buttons["review-task-connection"]
        let scroll = app.scrollViews["review-session-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            if word.exists && word.isHittable { break }
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        XCTAssertTrue(word.exists && word.isHittable)
        XCTAssertGreaterThanOrEqual(word.frame.minX, 0)
        XCTAssertLessThanOrEqual(word.frame.maxX, app.frame.width)
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "Landscape review lawn"; screenshot.lifetime = .keepAlways; add(screenshot)
    }
}


extension ReviewUITests {
    @MainActor func testWideHomeUsesFourMatchingSquaresAndTimelineWrapsWords() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Square cards require an iPad-sized window.") }
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscapeReady = expectation(for: NSPredicate { _, _ in
            app.frame.width > app.frame.height
        }, evaluatedWith: app)
        wait(for: [landscapeReady], timeout: 10)
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait; app.terminate(); app.launchArguments = []; app.launch() }
        let review = app.buttons["browser-review"]
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        let cards = ["browser-browse", "browser-bookmarks", "browser-ebook", "browser-review"].map { app.buttons[$0] }
        for card in cards {
            XCTAssertTrue(card.exists)
            XCTAssertEqual(card.frame.width, card.frame.height, accuracy: 1)
            XCTAssertEqual(card.frame.midY, review.frame.midY, accuracy: 2)
            XCTAssertEqual(card.frame.width, review.frame.width, accuracy: 16)
        }
        review.tap()
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        let quiet = app.buttons["review-word-review-0"]
        let connection = app.buttons["review-word-review-3"]
        XCTAssertTrue(quiet.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(connection.frame.width, quiet.frame.width + 12)
        XCTAssertLessThan(quiet.frame.maxX, connection.frame.minX)
    }
}


extension ReviewUITests {
    @MainActor func testHomeBackAndFreeLawnTaps() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15)); card.tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5)); day.tap()
        let scene = app.otherElements["review-lawn"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        scene.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.4)).tap()
        app.buttons["review-task-discover"].tap()
        XCTAssertTrue(app.textViews["你的翻译"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review-task-discover"].exists)
        scene.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)).tap()
        XCTAssertFalse(app.textViews["你的翻译"].exists)
        app.buttons["首页"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review-task-discover"].exists)
        app.buttons["后退"].tap()
        XCTAssertTrue(app.buttons["review-task-discover"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["browser-review"].exists)
    }
}


extension ReviewUITests {
    @MainActor func testLawnOpensImmediatelyAndSurvivesRepeatedRequestFailures() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures", "--review-recovery-fixture"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        let card = app.buttons["browser-review"]
        XCTAssertTrue(card.waitForExistence(timeout: 15)); card.tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10)); day.tap()
        XCTAssertTrue(app.otherElements["review-lawn"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["review-loading"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        XCTAssertFalse(app.otherElements["reading-loading-scene"].exists)
        XCTAssertFalse(app.staticTexts["复习暂时无法打开"].exists)
        XCTAssertTrue(app.buttons["review-task-discover"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.descendants(matching: .any)["review-loading"].exists)
        XCTAssertFalse(app.staticTexts["复习暂时无法打开"].exists)
        app.buttons["review-task-discover"].tap()
        XCTAssertTrue(app.textViews["你的翻译"].waitForExistence(timeout: 5))
    }

    @MainActor func testExhaustedLoadingOffersRetryAndRecoversInPlace() {
        let app = XCUIApplication()
        app.launchArguments = ["--browser-workspace-fixtures", "--review-retry-fixture"]
        app.launch()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        XCTAssertTrue(app.buttons["browser-review"].waitForExistence(timeout: 15))
        app.buttons["browser-review"].tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "复习进度 24%")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10)); day.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review-loading"].waitForExistence(timeout: 2))
        let retry = app.buttons["review-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 25))
        XCTAssertFalse(app.descendants(matching: .any)["review-loading"].exists)
        XCTAssertTrue(app.buttons["browser-address"].isHittable)
        retry.tap()
        XCTAssertTrue(app.buttons["review-task-discover"].waitForExistence(timeout: 10))
        XCTAssertFalse(retry.exists)
    }
}
