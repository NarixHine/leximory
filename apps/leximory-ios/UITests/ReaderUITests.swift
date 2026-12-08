import XCTest

final class ReaderUITests: XCTestCase {
    @MainActor func testEPUBThemePickerRemembersSelectionAcrossAppearances() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        for dark in [false, true] {
            app.launchArguments = ["--fixtures", "--ebook-fixtures"] + (dark ? ["--dark-appearance"] : [])
            app.launch()
            let library = app.buttons["library-fixture-ebooks"]
            XCTAssertTrue(library.waitForExistence(timeout: 10)); library.tap()
            app.buttons["text-fixture-epub"].tap()
            revealEbookControls(app)
            app.buttons["ebook-settings"].tap()
            let cream = app.buttons["ebook-theme-cream"]
            XCTAssertTrue(cream.waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["随系统切换明暗"].exists)
            XCTAssertFalse(app.buttons["ebook-theme-sage"].exists)
            if dark { XCTAssertTrue(cream.isSelected) }
            for name in ["paper", "gray", "sepia", "cream"] {
                let theme = app.buttons["ebook-theme-\(name)"]
                XCTAssertGreaterThanOrEqual(theme.frame.width, 44)
                XCTAssertGreaterThanOrEqual(theme.frame.height, 44)
                theme.tap()
                XCTAssertTrue(theme.isSelected)
            }
            capture(app, name: dark ? "Dark EPUB themes" : "Light EPUB themes")
            if dark { app.buttons["ebook-theme-paper"].tap() }
            app.terminate()
        }
    }

    @MainActor func testJapaneseDefinitionRubyPopover() throws {
        let app = XCUIApplication(); app.launchArguments = ["--fixtures"]
        app.launch()
        let library = app.buttons["library-fixture-japanese"]
        XCTAssertTrue(library.waitForExistence(timeout: 10)); library.tap()
        app.buttons["text-fixture-garden"].tap()
        let paragraph = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "朝の光が庭に差し込む。")).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 10))
        paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)).tap()
        let ruby = app.descendants(matching: .any).matching(identifier: "annotation-markdown-ruby").firstMatch
        XCTAssertTrue(ruby.waitForExistence(timeout: 5))
        XCTAssertTrue((ruby.value as? String ?? "").contains("ことば"))
        XCTAssertFalse((ruby.value as? String ?? "").unicodeScalars.contains { (0xE000...0xF8FF).contains($0.value) })
        capture(app, name: "Japanese definition ruby")
    }

    @MainActor func testJapaneseVerticalReaderTurnsRightAndKeepsContents() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        let library = app.buttons["library-fixture-japanese-ebooks"]
        XCTAssertTrue(library.waitForExistence(timeout: 10)); library.tap()
        let book = app.buttons["text-fixture-japanese-epub"]
        XCTAssertTrue(book.waitForExistence(timeout: 10)); book.tap()
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "epub已打开"), object: reader)], timeout: 30) == .completed)
        capture(app, name: "Japanese vertical ruby reading")
        let position = app.staticTexts["ebook-page-position"]
        let initial = position.value as? String
        app.webViews.firstMatch.swipeRight()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initial ?? ""), object: position)], timeout: 10) == .completed)
        capture(app, name: "Japanese RTL next page")
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        app.buttons["第二章　朝の光"].tap()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "第二章"), object: reader)], timeout: 10) == .completed)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(reader.exists)
        capture(app, name: "Japanese vertical landscape")
    }

    @MainActor func testSuppliedJapaneseBookTurnsAndOpensNestedContents() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["LEXIMORY_EXAMPLE_EPUB"] ?? environment["TEST_RUNNER_LEXIMORY_EXAMPLE_EPUB"] else { throw XCTSkip("Local example EPUB required") }
        let app = XCUIApplication(); app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launchEnvironment["LEXIMORY_EXAMPLE_EPUB"] = path
        app.launch()
        let library = app.buttons["library-fixture-japanese-ebooks"]
        XCTAssertTrue(library.waitForExistence(timeout: 10)); library.tap()
        let book = app.buttons["text-fixture-japanese-epub"]
        XCTAssertTrue(book.waitForExistence(timeout: 10)); book.tap()
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "epub已打开"), object: reader)], timeout: 30) == .completed)
        revealEbookControls(app); app.buttons["ebook-contents"].tap()
        let chapter = app.buttons["殿上の闇討"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 10)); chapter.tap()
        let position = app.staticTexts["ebook-page-position"]
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "殿上の闇討"), object: position)], timeout: 10) == .completed)
        capture(app, name: "Supplied Japanese EPUB portrait")
        let initial = position.value as? String
        app.webViews.firstMatch.swipeRight()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initial ?? ""), object: position)], timeout: 10) == .completed)
        app.webViews.firstMatch.swipeLeft()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", initial ?? ""), object: position)], timeout: 10) == .completed)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.frame.width > app.frame.height && app.webViews.firstMatch.frame.width > app.webViews.firstMatch.frame.height
        }, object: app)], timeout: 10) == .completed)
        Thread.sleep(forTimeInterval: 0.7) // Wait for the native rotation transition before inspecting the page.
        XCTAssertTrue(reader.exists)
        capture(app, name: "Supplied Japanese EPUB landscape")
    }

    @MainActor func testCachedLiveAccountArticleAndEbookReopenWithoutNetwork() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["LEXIMORY_TEST_EMAIL"] ?? environment["TEST_RUNNER_LEXIMORY_TEST_EMAIL"],
              let password = environment["LEXIMORY_TEST_PASSWORD"] ?? environment["TEST_RUNNER_LEXIMORY_TEST_PASSWORD"] else { throw XCTSkip("Explicit live credentials required") }
        let app = XCUIApplication(); app.launchArguments = ["--ebook-read-only"]; app.launch()
        let library = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-' AND label CONTAINS %@", "AI,")).firstMatch
        if !library.waitForExistence(timeout: 5) {
            let start = app.buttons["onboarding-start"]; if start.waitForExistence(timeout: 5) { start.tap() }
            let field = app.textFields["sign-in-email"]; XCTAssertTrue(field.waitForExistence(timeout: 15))
            field.tap(); field.typeText(email)
            app.secureTextFields["sign-in-password"].tap(); app.secureTextFields["sign-in-password"].typeText(password)
            app.buttons["登录"].tap()
        }
        XCTAssertTrue(library.waitForExistence(timeout: 60)); library.tap()
        let article = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'text-'")).firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 30))
        let textID = String(article.identifier.dropFirst(5)); article.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 30))
        app.open(URL(string: "leximory://read/jJoWFnBnjIQE")!)
        let ebook = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "epub已打开"), object: ebook)], timeout: 60) == .completed)
        app.terminate(); app.launchArguments = ["--offline", "--ebook-read-only"]; app.launch()
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "offline-reading-notice").firstMatch.exists)
        capture(app, name: "Offline restored account libraries")
        app.open(URL(string: "leximory://read/\(textID)")!)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 5))
        capture(app, name: "Offline article with cached annotations")
        app.open(URL(string: "leximory://read/jJoWFnBnjIQE")!)
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "epub已打开"), object: ebook)], timeout: 15) == .completed)
        revealEbookControls(app); app.buttons["ebook-contents"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "BOOK I -")).firstMatch.waitForExistence(timeout: 5))
        capture(app, name: "Offline EPUB contents")
    }

    override func setUp() async throws {
        try await super.setUp()
        await MainActor.run {
            XCUIApplication().terminate()
            XCUIDevice.shared.orientation = .portrait
        }
    }
    @MainActor func testLiveAccountBrowsingAndRestoration() throws {
        let environment = ProcessInfo.processInfo.environment
        let email = environment["LEXIMORY_TEST_EMAIL"] ?? environment["TEST_RUNNER_LEXIMORY_TEST_EMAIL"]
        let password = environment["LEXIMORY_TEST_PASSWORD"] ?? environment["TEST_RUNNER_LEXIMORY_TEST_PASSWORD"]
        guard let email, let password else { throw XCTSkip("Explicit live test credentials required") }
        let app = XCUIApplication()
        app.launch()
        let library = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-' AND label CONTAINS %@", "AI,")).firstMatch
        if !library.waitForExistence(timeout: 5) {
            let start = app.buttons["onboarding-start"]
            if start.waitForExistence(timeout: 5) { start.tap() }
            let field = app.textFields["sign-in-email"]
            XCTAssertTrue(field.waitForExistence(timeout: 15))
            field.tap(); field.typeText(email)
            let secure = app.secureTextFields["sign-in-password"]
            secure.tap(); secure.typeText(password)
            app.buttons["登录"].tap()
        }
        XCTAssertTrue(library.waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["已归档"].exists)
        XCTAssertTrue(app.buttons["library-54b8b3f7-35ff-41a1-aff5-2305dbadd4d6"].exists)
        app.buttons["账户"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "本期词点")).firstMatch.waitForExistence(timeout: 10))
        capture(app, name: "Account tab")
        app.buttons["文库"].tap()
        XCTAssertTrue(library.exists)
        capture(app, name: "Authenticated libraries")
        library.tap()
        let article = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'text-'")).firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 30))
        capture(app, name: "Authenticated texts")
        let textID = String(article.identifier.dropFirst("text-".count))
        article.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 30))
        capture(app, name: "Authenticated reader")
        app.terminate(); app.launch()
        XCTAssertTrue(library.waitForExistence(timeout: 30))
        capture(app, name: "Restored account libraries")
        app.open(URL(string: "leximory://read/\(textID)")!)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 30))
        capture(app, name: "Article link navigation")
    }
    @MainActor func testExistingWebLibraryEbooksReadOnly() throws {
        guard ProcessInfo.processInfo.environment["TEST_RUNNER_LEXIMORY_TEST_EMAIL"] != nil || ProcessInfo.processInfo.environment["LEXIMORY_TEST_EMAIL"] != nil else { throw XCTSkip("Explicit live credentials required") }
        let app = XCUIApplication()
        app.launchArguments = ["--ebook-read-only"]
        app.launch()
        XCTAssertTrue(app.buttons["library-OfAIpjTrE9hx"].waitForExistence(timeout: 60))
        app.open(URL(string: "leximory://read/jJoWFnBnjIQE")!)
        guard app.webViews.firstMatch.waitForExistence(timeout: 20) else {
            capture(app, name: "Real EPUB loading diagnostic")
            XCTFail(app.debugDescription); return
        }
        XCTAssertGreaterThan(app.webViews.firstMatch.frame.height, 300)
        let epubReader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "epub已打开"), object: epubReader)], timeout: 30) == .completed)
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        let chapter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "BOOK I -")).firstMatch
        for _ in 0..<12 where !chapter.isHittable { app.swipeUp() }
        XCTAssertTrue(chapter.isHittable)
        chapter.tap()
        let passage = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Herodotus")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 30))
        capture(app, name: "Real EPUB first book")
        app.open(URL(string: "leximory://read/5dyKcRoJvWkd")!)
        revealEbookControls(app)
        XCTAssertTrue(app.buttons["ebook-contents"].waitForExistence(timeout: 60))
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.webViews.firstMatch)], timeout: 30) == .completed)
        let pdfReader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "pdf已打开"), object: pdfReader)], timeout: 30) == .completed)
        XCTAssertFalse(app.staticTexts["暂时无法打开电子书"].exists)
        capture(app, name: "Web library Histories V PDF")
        let initialPDFPosition = app.sliders["阅读进度"].value as? String
        XCTAssertNotNil(initialPDFPosition)
        app.swipeUp()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initialPDFPosition!), object: app.sliders["阅读进度"])], timeout: 10) == .completed)
        capture(app, name: "Real PDF vertical scroll")
    }
    @MainActor private func revealEbookControls(_ app: XCUIApplication) {
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 60))
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "已打开"), object: reader)], timeout: 30) == .completed)
        if !app.buttons["ebook-contents"].exists { reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48)).tap() }
        XCTAssertTrue(app.buttons["ebook-contents"].waitForExistence(timeout: 5))
    }
    @MainActor func testEPUBDictionaryOpensForSelectedText() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        let passage = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 20))
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 1.2)
        let dictionary = app.buttons["reading-selection-辞典"]
        XCTAssertTrue(dictionary.waitForExistence(timeout: 5))
        if !dictionary.isHittable { app.buttons["reading-selection-更多"].tap() }
        dictionary.tap()
        let dictionarySettings = app.otherElements["ebook-dictionary"]
        XCTAssertTrue(dictionarySettings.waitForExistence(timeout: 5), app.debugDescription)
        capture(app, name: "EPUB system dictionary")
    }

    @MainActor func testEPUBSelectionMenuAndQuietChrome() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        let passage = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["ebook-contents"].exists)
        capture(app, name: "EPUB quiet prose")
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 1.2)
        let lookup = app.buttons["reading-selection-猫忆查"]
        XCTAssertTrue(lookup.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["reading-selection-荧光笔"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "猫忆查")).count, 1)
        capture(app, name: "EPUB contextual learning menu")
        lookup.tap()
        let tray = app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(tray.frame.height, 0)
        XCTAssertLessThanOrEqual(tray.frame.height, app.frame.height * 0.8)
        XCTAssertTrue(app.otherElements["Popover"].exists == false)
        capture(app, name: "EPUB contextual annotation")
    }

    @MainActor func testJapaneseEPUBSelectionSurvivesFingerLift() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        let library = app.buttons["library-fixture-japanese-ebooks"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        app.buttons["text-fixture-japanese-epub"].tap()
        let passage = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "窓の向こうに、")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 20))
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["reading-selection-猫忆查"].waitForExistence(timeout: 5))
        let copy = app.buttons["reading-selection-复制"]
        if !copy.isHittable { app.buttons["reading-selection-更多"].tap() }
        XCTAssertTrue(copy.isHittable)
        XCTAssertTrue(copy.isEnabled)
        capture(app, name: "Japanese EPUB selection menu after finger lift")
    }
    @MainActor func testEPUBPageTurnsAndChromeToggle() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        let opening = app.webViews.staticTexts["The river"]
        XCTAssertTrue(opening.waitForExistence(timeout: 20))
        let pageLabel = app.staticTexts["ebook-page-position"]
        XCTAssertTrue(pageLabel.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["ebook-running-title"].exists)
        let initialPageLabel = pageLabel.value as? String
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        let initialPosition = reader.value as? String
        XCTAssertNotNil(initialPosition)
        app.swipeLeft()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initialPosition!), object: reader)], timeout: 5) == .completed)
        XCTAssertNotEqual(pageLabel.value as? String, initialPageLabel)
        capture(app, name: "EPUB swipe to next page")
        app.swipeRight()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", initialPosition!), object: reader)], timeout: 5) == .completed)
        revealEbookControls(app)
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48)).tap()
        XCTAssertFalse(app.buttons["ebook-contents"].exists)
        XCTAssertFalse(app.staticTexts["ebook-running-title"].exists)
        XCTAssertTrue(pageLabel.exists)
    }
    @MainActor func testEPUBTapZonesTurnPagesInReadingDirection() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        XCTAssertTrue(app.webViews.staticTexts["The river"].waitForExistence(timeout: 20))
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "The river"), object: reader)], timeout: 5) == .completed)
        let opening = reader.value as? String
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
        XCTAssertEqual(reader.value as? String, opening)
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        XCTAssertEqual(reader.value as? String, opening)
        reader.coordinate(withNormalizedOffset: CGVector(dx: 1 - 10 / reader.frame.width, dy: 0.5)).tap()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", opening!), object: reader)], timeout: 5) == .completed)
        let second = reader.value as? String
        // Two-column iPad pagination can reach this short fixture's final
        // chapter in one turn. A further tap must clamp there.
        let atFinalSpread = second?.contains("The garden") == true
        reader.coordinate(withNormalizedOffset: CGVector(dx: 1 - 10 / reader.frame.width, dy: 0.5)).tap()
        if atFinalSpread {
            XCTAssertEqual(reader.value as? String, second)
        } else {
            XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", second!), object: reader)], timeout: 5) == .completed)
        }
        // The empty left gutter returns to the preceding spread.
        reader.coordinate(withNormalizedOffset: CGVector(dx: 10 / reader.frame.width, dy: 0.5)).tap()
        let preceding = atFinalSpread ? opening! : second!
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", preceding), object: reader)], timeout: 5) == .completed)
        capture(app, name: "EPUB tap zones in reading direction")
    }
    @MainActor func testEbookBookmarksButtonAndEmptyList() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        XCTAssertTrue(app.webViews.staticTexts["The river"].waitForExistence(timeout: 20))
        revealEbookControls(app)
        app.buttons["ebook-bookmarks"].tap()
        XCTAssertTrue(app.staticTexts["暂无标记"].waitForExistence(timeout: 5))
        capture(app, name: "EPUB bookmarks")
    }

    @MainActor func testBookmarkCardsShowChaptersAndNavigate() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        revealEbookControls(app)
        let contents = app.buttons["ebook-contents"], bookmarks = app.buttons["ebook-bookmarks"]
        XCTAssertGreaterThanOrEqual(bookmarks.frame.minX - contents.frame.maxX, 7)
        bookmarks.tap()
        let garden = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "The garden", "The final chapter remains readable")).firstMatch
        XCTAssertTrue(garden.waitForExistence(timeout: 5), app.debugDescription)
        capture(app, name: "Bookmark quote cards with chapter context")
        garden.tap()
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "The garden"), object: reader)], timeout: 10) == .completed)
    }

    @MainActor func testPDFHighlightMenuRemovesWholeBookmark() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        app.buttons["2"].tap()
        let passage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The final PDF page")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 10))
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        let remove = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "移除")).firstMatch
        if !remove.exists { app.buttons["下一页"].tap() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["reading-selection-荧光笔"].exists)
        XCTAssertFalse(app.buttons["颜色"].exists)
        XCTAssertFalse(app.buttons["添加备注"].exists)
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
        app.buttons["ebook-bookmarks"].tap()
        XCTAssertTrue(app.staticTexts["暂无标记"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor func testEPUBHighlightColorsAppearAfterTappingHighlight() {
        continueAfterFailure = false
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        let passage = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 20))
        let word = passage.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.2))
        word.tap()
        XCTAssertFalse(app.buttons["reading-selection-猫忆查"].exists)
        for color in ["鼠尾草绿", "黄色", "绿色", "蓝色", "粉色", "紫色"] {
            let swatch = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", color)).firstMatch
            if !swatch.waitForExistence(timeout: 0.5), app.buttons["下一页"].firstMatch.isHittable { app.buttons["下一页"].firstMatch.tap() }
            XCTAssertTrue(swatch.waitForExistence(timeout: 5), app.debugDescription)
        }
        capture(app, name: "EPUB tapped highlight color palette")
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "蓝色")).firstMatch.tap()
        word.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "蓝色")).firstMatch.waitForExistence(timeout: 5))
        let remove = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "移除")).firstMatch
        if !remove.exists { app.buttons["下一页"].firstMatch.tap() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5)); remove.tap()
        word.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["reading-selection-荧光笔"].waitForExistence(timeout: 5))
    }

    @MainActor func testPDFHighlightColorsAppearAfterTappingHighlight() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        app.buttons["2"].tap()
        let passage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The final PDF page")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 10))
        let word = passage.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        word.tap()
        XCTAssertFalse(app.buttons["reading-selection-猫忆查"].exists)
        XCTAssertFalse(app.menuItems["猫忆查"].exists)
        for color in ["鼠尾草绿", "黄色", "绿色", "蓝色", "粉色", "紫色"] {
            let swatch = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", color)).firstMatch
            if !swatch.waitForExistence(timeout: 0.5) {
                let next = app.buttons["下一页"].firstMatch
                XCTAssertTrue(next.isHittable); next.tap()
            }
            XCTAssertTrue(swatch.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(swatch.isHittable, "The \(color) swatch must be accessible in the native palette.")
        }
        capture(app, name: "PDF tapped highlight color palette")
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "蓝色")).firstMatch.tap()
        word.tap()
        let blue = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "蓝色")).firstMatch
        XCTAssertTrue(blue.waitForExistence(timeout: 5), app.debugDescription)
        let remove = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "移除")).firstMatch
        if !remove.exists { app.buttons["下一页"].tap() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
        word.press(forDuration: 1.2)
        let highlighter = app.buttons["reading-selection-荧光笔"]
        XCTAssertTrue(highlighter.waitForExistence(timeout: 5), app.debugDescription)
        for color in ["鼠尾草绿", "黄色", "绿色", "蓝色", "粉色", "紫色"] {
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", color)).firstMatch.exists)
        }
        capture(app, name: "PDF one-tap highlighter")
    }

    @MainActor func testPDFBookmarkCardsShowPageAndNavigate() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-bookmarks"].tap()
        let bookmark = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "The final page", "第2页")).firstMatch
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5), app.debugDescription)
        capture(app, name: "PDF bookmark chapter and page context")
        bookmark.tap()
        let position = app.staticTexts["ebook-page-position"]
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "第2页"), object: position)], timeout: 10) == .completed)
    }

    @MainActor func testCancelledEPUBDragAndEdgeBack() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        XCTAssertTrue(app.webViews.staticTexts["The river"].waitForExistence(timeout: 20))
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "The river"), object: reader)], timeout: 5) == .completed)
        let position = reader.value as? String
        let start = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3))
        let end = start.withOffset(CGVector(dx: -reader.frame.width * 0.12, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertEqual(reader.value as? String, position)
        let diagonal = start.withOffset(CGVector(dx: -reader.frame.width * 0.45, dy: reader.frame.width * 0.35))
        start.press(forDuration: 0.05, thenDragTo: diagonal, withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", position!), object: reader)], timeout: 5) == .completed)
        let advanced = reader.value as? String
        for _ in 0..<3 {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertEqual(reader.value as? String, advanced, "An aborted drag must retain the exact page")
        }
        let edge = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: start)
        XCTAssertTrue(app.buttons["text-fixture-epub"].waitForExistence(timeout: 5))
    }
    @MainActor func testPhoneLibrariesUseOneColumn() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Phone library columns") }
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--tab-fixtures"]
        app.launch()
        let first = app.buttons["library-fixture-field-notes"]
        let second = app.buttons["library-fixture-japanese"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)
        XCTAssertEqual(first.frame.minX, second.frame.minX, accuracy: 1)
        XCTAssertEqual(first.frame.width, second.frame.width, accuracy: 1)
        XCTAssertGreaterThan(second.frame.minY, first.frame.maxY)
        capture(app, name: "Single column phone libraries")
    }
    @MainActor func testPhoneCompactCardsAndScrollingTitle() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Phone layout check") }
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures"]
        app.launch()
        app.buttons["library-fixture-field-notes"].tap()
        let card = app.buttons["text-fixture-reader"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertLessThan(card.frame.height, 180)
        capture(app, name: "Phone compact texts")
        card.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["reader-scrolled-title"].exists)
        capture(app, name: "Phone compact article header")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["reader-scrolled-title"].waitForExistence(timeout: 5))
        capture(app, name: "Garamond scrolling title")
        app.swipeDown()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["reader-scrolled-title"])], timeout: 5) == .completed)
    }
    @MainActor func testIPadAnchoredAnnotationAndRotation() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad presentation check") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures"]
        app.launch()
        openArticle(app)
        let paragraph = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 10))
        let document = app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch
        XCTAssertEqual(document.frame.maxY, app.frame.maxY, accuracy: 2)
        paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.61, dy: 0.22)).tap()
        let tray = app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The land beside a river."].exists)
        XCTAssertLessThan(tray.frame.width, 600)
        XCTAssertGreaterThan(tray.frame.width, 280)
        XCTAssertLessThan(tray.frame.width, 440)
        XCTAssertLessThan(tray.frame.height, 440)
        XCTAssertGreaterThan(tray.frame.maxY, app.staticTexts["embankment"].frame.maxY + 8)
        XCTAssertGreaterThan(app.links["在词典中查看"].frame.minY, app.staticTexts["embankment"].frame.maxY)
        let wordX = paragraph.frame.minX + paragraph.frame.width * 0.61
        XCTAssertLessThan(abs(tray.frame.midX - wordX), 120)
        capture(app, name: "iPad anchored annotation")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.85)).tap()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: tray)], timeout: 5) == .completed)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.exists)
        capture(app, name: "iPad reader landscape")
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testIPadSwitchesHighlightedDefinitionsWithOneTap() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad popover interaction") }
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures"]
        app.launch()
        openArticle(app)
        let paragraph = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 10))
        let firstWord = paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.61, dy: 0.22))
        let secondWord = paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.75))
        let riverDefinition = app.textViews.matching(NSPredicate(format: "value == %@", "The land beside a river.")).firstMatch
        let moneyDefinition = app.textViews.matching(NSPredicate(format: "value == %@", "A place that keeps and lends money.")).firstMatch
        firstWord.tap()
        XCTAssertTrue(riverDefinition.waitForExistence(timeout: 5))
        secondWord.tap()
        XCTAssertTrue(moneyDefinition.waitForExistence(timeout: 5))
        XCTAssertFalse(riverDefinition.exists)
        firstWord.tap()
        XCTAssertTrue(riverDefinition.waitForExistence(timeout: 5))
        XCTAssertFalse(moneyDefinition.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.85)).tap()
        let tray = app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: tray)], timeout: 5) == .completed)
        firstWord.tap()
        XCTAssertTrue(riverDefinition.waitForExistence(timeout: 5))
    }
    @MainActor func testEPUBContentsNavigationAndRotation() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15))
        let opening = app.staticTexts["The river"]
        XCTAssertTrue(opening.waitForExistence(timeout: 20))
        let passage = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 10))
        XCTAssertTrue(passage.isHittable)
        XCTAssertGreaterThan(app.webViews.firstMatch.frame.height, 300)
        capture(app, name: "EPUB opening")
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        let chapter = app.buttons["The garden"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 10))
        capture(app, name: "Anchored contents tray")
        chapter.tap()
        XCTAssertTrue(app.staticTexts["The garden"].waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.webViews.firstMatch.exists)
        capture(app, name: "EPUB final chapter landscape")
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testPDFZoomActionsAreAlignedAndUsable() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        XCTAssertTrue(pdf.waitForExistence(timeout: 10)); pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-settings"].tap()
        let page = app.buttons["适合页面"], width = app.buttons["适合宽度"]
        XCTAssertTrue(page.waitForExistence(timeout: 5)); XCTAssertTrue(width.exists)
        XCTAssertGreaterThanOrEqual(page.frame.height, 44)
        XCTAssertGreaterThanOrEqual(width.frame.height, 44)
        XCTAssertEqual(page.frame.minX, width.frame.minX, accuracy: 1)
        XCTAssertEqual(page.frame.width, width.frame.width, accuracy: 1)
        capture(app, name: "PDF aligned zoom choices")
        page.tap()
        XCTAssertFalse(page.exists)
        app.buttons["ebook-settings"].tap(); width.tap()
        XCTAssertFalse(width.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch.exists)
    }

    @MainActor func testPDFNavigation() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        XCTAssertTrue(app.buttons["ebook-contents"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["ebook-running-title"].exists)
        XCTAssertEqual(app.staticTexts["ebook-page-position"].frame.midY, app.buttons["ebook-contents"].frame.midY, accuracy: 1)
        XCTAssertEqual(app.staticTexts["ebook-page-position"].frame.midX, app.frame.midX, accuracy: 1)
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        for _ in 0..<3 where app.staticTexts["ebook-page-position"].value as? String != "第2页，共2页" {
            reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 0.05, thenDragTo: reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)))
        }
        XCTAssertEqual(app.staticTexts["ebook-page-position"].value as? String, "第2页，共2页")
        app.buttons["ebook-contents"].tap()
        let generate = app.buttons["pdf-outline-generate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        XCTAssertFalse(generate.isEnabled)
        let navigation = app.navigationBars["目录"]
        let sheetScale = navigation.frame.width / app.frame.width
        XCTContext.runActivity(named: "Contents control dimensions") { activity in
            let dimensions = XCTAttachment(string: "screen=\(app.frame), navigation=\(navigation.frame), generation=\(generate.frame), chapter=\(app.buttons["1"].frame)")
            dimensions.lifetime = .keepAlways
            activity.add(dimensions)
        }
        XCTAssertGreaterThan(sheetScale, 0)
        // The native sheet scales its contents; measure the target in its layout coordinates.
        XCTAssertGreaterThanOrEqual(generate.frame.height / sheetScale, 43.9)
        XCTAssertFalse(app.cells.containing(.button, identifier: "pdf-outline-generate").firstMatch.exists)
        capture(app, name: "PDF contents with separate action header")
        XCTAssertTrue(app.buttons["1"].waitForExistence(timeout: 10)); app.buttons["1"].tap()
        app.buttons["ebook-contents"].tap()
        app.buttons["2"].tap()
        capture(app, name: "PDF final page")
    }
    @MainActor func testPDFOutlineFailureUsesTheOriginalGenerateButton() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--pdf-outline-failure-fixture"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        let generate = app.buttons["pdf-outline-generate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: generate)
        waitForExpectations(timeout: 5)
        generate.tap()
        let error = app.staticTexts["目录未能生成，请再试一次。"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(generate.isEnabled)
        XCTAssertEqual(app.buttons.matching(identifier: "pdf-outline-generate").count, 1)
        XCTAssertFalse(app.buttons["重试"].exists)
        XCTAssertFalse(app.cells.containing(.button, identifier: "pdf-outline-generate").firstMatch.exists)
        capture(app, name: "Leximory PDF contents failure with one action")
        generate.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(generate.isEnabled)
        XCTAssertTrue(app.buttons["1"].isHittable)
        app.buttons["1"].tap()
        XCTAssertFalse(generate.exists)
    }

    @MainActor func testPDFPageTapDismissesSelectionAndKeepsControlsVisible() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        app.buttons["2"].tap()
        let passage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The final PDF page")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 10), app.debugDescription)
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 1.2)
        let lookup = app.buttons["猫忆查"]
        XCTAssertTrue(lookup.waitForExistence(timeout: 5), app.debugDescription)
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)).tap()
        XCTAssertTrue(lookup.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["ebook-contents"].exists)
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)).tap()
        XCTAssertTrue(app.buttons["ebook-contents"].waitForNonExistence(timeout: 5))
    }

    @MainActor func testSelectionOverflowSupportsChevronAndSwipe() {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap(); revealEbookControls(app)
        app.buttons["ebook-contents"].tap(); app.buttons["2"].tap()
        let passage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The final PDF page")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 10))
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 1.2)
        let more = app.buttons["reading-selection-更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        capture(app, name: "Selection hierarchy with overflow")
        let rail = app.scrollViews["reading-selection-rail"]
        let height = rail.frame.height
        let lookup = app.buttons["reading-selection-猫忆查"]
        let primaryFrame = lookup.frame
        more.tap()
        XCTAssertTrue(app.buttons["reading-selection-web-search"].isHittable)
        XCTAssertEqual(rail.frame.height, height, accuracy: 0.5)
        XCTAssertEqual(lookup.frame, primaryFrame)
        XCTAssertFalse(app.scrollViews["reading-selection-expanded"].exists)
        capture(app, name: "Horizontal overflow, anchored lookup")
        let back = app.buttons["reading-selection-返回"]
        XCTAssertTrue(back.waitForExistence(timeout: 5)); back.tap()
        rail.swipeLeft()
        XCTAssertTrue(app.buttons["reading-selection-web-search"].isHittable)
        XCTAssertEqual(lookup.frame, primaryFrame)
        XCTAssertEqual(rail.frame.height, height, accuracy: 0.5)
    }

    @MainActor func testPDFContextualLearningMenu() { assertPDFSelectionMenu(dark: false) }
    @MainActor func testPDFSelectionMenuInDarkAppearance() { assertPDFSelectionMenu(dark: true) }

    @MainActor private func assertPDFSelectionMenu(dark: Bool) {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--ebook-bookmark-fixtures"] + (dark ? ["--dark-appearance"] : [])
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        app.buttons["2"].tap()
        let passage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The final PDF page")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 10), app.debugDescription)
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["猫忆查"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["reading-selection-荧光笔"].isEnabled)
        let lookup = app.buttons["猫忆查"]
        let row = lookup.frame
        XCTAssertEqual(app.buttons["reading-selection-荧光笔"].frame.midY, row.midY, accuracy: 2)
        XCTAssertTrue(app.buttons["reading-selection-辞典"].isHittable)
        capture(app, name: dark ? "PDF selection menu dark" : "PDF selection menu light")
        let copy = app.buttons["复制"]
        if !copy.isHittable {
            let more = app.buttons["下一页"].firstMatch
            XCTAssertTrue(more.isHittable)
            more.tap()
        }
        XCTAssertTrue(copy.isHittable)
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "猫忆查")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch.waitForExistence(timeout: 5))
    }
    @MainActor func testEPUBControlsHaveFullTargetsAndTopPagination() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 15))
        let pagination = app.staticTexts["ebook-page-position"]
        XCTAssertTrue(pagination.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["ebook-running-title"].exists)
        XCTAssertLessThan(pagination.frame.maxY, app.frame.height * 0.2)
        XCTAssertEqual(pagination.frame.midX, app.frame.midX, accuracy: 1)
        let originalPosition = pagination.frame
        revealEbookControls(app)
        XCTAssertEqual(pagination.frame.midY, originalPosition.midY, accuracy: 1)
        XCTAssertEqual(pagination.frame.midX, app.frame.midX, accuracy: 1)
        let settings = app.buttons["ebook-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()
        XCTAssertTrue(app.segmentedControls["字号"].waitForExistence(timeout: 5))
        app.navigationBars["阅读选项"].swipeDown()
        XCTAssertTrue(app.buttons["ebook-settings"].waitForExistence(timeout: 5))
        XCTAssertEqual(pagination.frame.midY, originalPosition.midY, accuracy: 1)
        capture(app, name: "EPUB full control targets and top pagination")
    }
    @MainActor func testEPUBReadingPreferencesPreserveChapter() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--ebook-fixtures"]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        app.buttons["text-fixture-epub"].tap()
        revealEbookControls(app)
        app.buttons["ebook-contents"].tap()
        app.buttons["The garden"].tap()
        XCTAssertTrue(app.webViews.staticTexts["The garden"].waitForExistence(timeout: 10))
        app.buttons["ebook-settings"].tap()
        let size = app.segmentedControls["字号"], leading = app.segmentedControls["行距"]
        XCTAssertTrue(size.waitForExistence(timeout: 5))
        XCTAssertEqual(size.buttons.count, 5)
        XCTAssertEqual(leading.buttons.count, 5)
        capture(app, name: "Native reading options")
        let larger = size.buttons["较大"].frame
        size.buttons["较大"].tap()
        leading.buttons["较松"].tap()
        XCTAssertTrue(size.buttons["较大"].isSelected)
        XCTAssertEqual(size.buttons["较大"].frame, larger, "The choices must not move when one is picked")
        app.navigationBars["阅读选项"].swipeDown()
        XCTAssertTrue(app.webViews.staticTexts["The garden"].waitForExistence(timeout: 10))
        capture(app, name: "EPUB reading preferences")
        if !app.buttons["ebook-settings"].isHittable { revealEbookControls(app) }
        XCTAssertTrue(app.buttons["ebook-settings"].waitForExistence(timeout: 5))
        app.buttons["ebook-settings"].tap()
        XCTAssertTrue(app.segmentedControls["字号"].waitForExistence(timeout: 5))
        app.segmentedControls["字号"].buttons["默认"].tap()
        app.segmentedControls["行距"].buttons["默认"].tap()
        XCTAssertTrue(app.segmentedControls["字号"].buttons["默认"].isSelected)
        app.navigationBars["阅读选项"].swipeDown()
    }
    @MainActor func testLibrarySwitchNeverDisplaysPreviousLanguageTexts() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Sidebar switching check") }
        let app = XCUIApplication(); app.launchArguments = ["--fixtures", "--remote-gallery-fixtures"]
        app.launch()
        let english = app.buttons["library-fixture-field-notes"]
        let japanese = app.buttons["library-fixture-japanese"]
        XCTAssertTrue(english.waitForExistence(timeout: 10)); english.tap()
        XCTAssertTrue(app.buttons["text-fixture-reader"].waitForExistence(timeout: 10))
        japanese.tap()
        XCTAssertFalse(app.buttons["text-fixture-reader"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-loading-scene").firstMatch.exists)
        english.tap(); japanese.tap()
        XCTAssertTrue(app.buttons["text-fixture-garden"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["text-fixture-reader"].exists)
        sleep(2) // The non-cooperative old response must not replace this library.
        XCTAssertTrue(app.buttons["text-fixture-garden"].exists)
        XCTAssertFalse(app.buttons["text-fixture-reader"].exists)
        capture(app, name: "Library switch retains the selected language")
    }

    @MainActor func testIPadTabGutterDoesNotChangeAfterReading() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad tab gutter check") }
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--tab-fixtures", "--remote-gallery-fixtures"]
        app.launch()
        let library = app.buttons["library-fixture-field-notes"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let article = app.buttons["text-fixture-forest"]
        XCTAssertTrue(article.waitForExistence(timeout: 10))
        let sidebarHeading = app.staticTexts["MY LIBRARIES"]
        let tabs = app.buttons["文库"].firstMatch
        XCTAssertTrue(sidebarHeading.exists)
        XCTAssertTrue(tabs.exists)
        XCTAssertTrue(tabs.isHittable)
        XCTAssertGreaterThan(sidebarHeading.frame.minY, tabs.frame.maxY)
        let firstTitle = app.buttons["text-fixture-reader"].staticTexts["The art of noticing"].firstMatch
        XCTAssertLessThan(firstTitle.frame.minY, app.frame.height / 3)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Field notes")).count, 1)
        let initialSidebarY = sidebarHeading.frame.minY
        let initialTextY = article.frame.minY
        capture(app, name: "Live gallery path after delayed API loading")
        article.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(tabs.isHittable)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(article.waitForExistence(timeout: 10))
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        XCTAssertEqual(sidebarHeading.frame.minY, initialSidebarY, accuracy: 2)
        XCTAssertEqual(article.frame.minY, initialTextY, accuracy: 2)
        app.buttons["冲浪"].firstMatch.tap()
        XCTAssertTrue(app.buttons["browser-address"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["关闭"].exists)
        tabs.tap()
        XCTAssertTrue(article.waitForExistence(timeout: 5))
        XCTAssertEqual(sidebarHeading.frame.minY, initialSidebarY, accuracy: 2)
        XCTAssertEqual(article.frame.minY, initialTextY, accuracy: 2)
        app.buttons["账号"].firstMatch.tap()
        XCTAssertTrue(tabs.isHittable)
        tabs.tap()
        XCTAssertTrue(article.waitForExistence(timeout: 5))
        capture(app, name: "Library gutter after returning from text")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(article.waitForExistence(timeout: 5))
        XCTAssertTrue(tabs.isHittable)
        capture(app, name: "Library sidebar in landscape")
    }
    @MainActor func testIPadTextRailCounts() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad gallery check") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--fixtures", "--catalog-layout-fixtures"]
        app.launch()
        app.buttons["library-fixture-layout"].tap()
        let rail = app.descendants(matching: .any).matching(identifier: "texts-supporting-rail").firstMatch
        XCTAssertTrue(app.buttons["text-fixture-layout-0"].waitForExistence(timeout: 10))
        XCTAssertFalse(rail.exists)
        capture(app, name: "iPad portrait compact text column")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 5"), object: rail.buttons)], timeout: 5) == .completed)
        capture(app, name: "iPad landscape five supporting texts")
        app.buttons["text-fixture-layout-0"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 10))
        capture(app, name: "iPad reading cover title wash")
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testOnboardingOpensAndDismissesSignInTray() {
        let app = XCUIApplication()
        app.launchArguments = ["--onboarding"]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding-start"].waitForExistence(timeout: 10))
        capture(app, name: "Chinese onboarding")
        app.buttons["onboarding-start"].coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["sign-in-email"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["sign-in-password"].exists)
        capture(app, name: "Sign-in tray")
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["onboarding-start"].waitForExistence(timeout: 5))
    }

    @MainActor func testOnboardingAccessibilityAndDarkAppearance() {
        let app = XCUIApplication()
        app.launchArguments = ["--onboarding", "--dark-appearance", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding-start"].waitForExistence(timeout: 10))
        capture(app, name: "Onboarding dark accessibility text")
        app.buttons["onboarding-start"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["sign-in-email"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["取消"].exists)
        capture(app, name: "Sign-in tray dark accessibility text")
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["onboarding-start"].waitForExistence(timeout: 5))
    }
    @MainActor func testNavigationAndFinalSection() throws {
        let app = XCUIApplication()
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launch()
        capture(app, name: "Libraries")
        openArticle(app)
        let reader = app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        capture(app, name: "Opening passage")
        let final = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "last sentence matters")).firstMatch
        for _ in 0..<8 where !final.exists { app.swipeUp() }
        XCTAssertTrue(final.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Final section"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
    @MainActor func testSectionRecordingsDoNotExposeNativePlayback() throws {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures"]
        app.launch()
        openArticle(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["录音"].exists)
        XCTAssertFalse(app.buttons["play-article-audio"].exists)
        XCTAssertFalse(app.buttons["generate-article-audio"].exists)
    }
    @MainActor func testLongReaderAndRotation() throws {
        let app = XCUIApplication()
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launchArguments.append("--reader-end")
        app.launch()
        openArticle(app, id: "fixture-long")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "The final sentence of the long fixture")).firstMatch.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "The final sentence of the long fixture")).firstMatch.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Long reader landscape"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testMarkedWordOpensDefinition() throws {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launch()
        openArticle(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 10))
        if ProcessInfo.processInfo.arguments.contains("--accessibility-census") {
            print("Premise: visible annotated paragraphs must expose stable elements with canonical labels.")
            print(app.debugDescription)
        }
        let paragraph = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 10))
        guard paragraph.exists else { return }
        capture(app, name: "Article highlighter strokes")
        // This coordinate targets the first marked bank in the default iPhone fixture layout.
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone fixture coordinate") }
        paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.065, dy: 0.75)).tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch.waitForExistence(timeout: 5))
        let meaning = app.textViews.matching(NSPredicate(format: "value == %@", "The land beside a river.")).firstMatch
        XCTAssertTrue(meaning.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(meaning.isHittable)
        capture(app, name: "Embedded definition")
        dismissDefinitionTray(app)
        for _ in 0..<2 {
            paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.065, dy: 0.75)).tap()
            XCTAssertTrue(meaning.waitForExistence(timeout: 3), app.debugDescription)
            XCTAssertTrue(meaning.isHittable)
            dismissDefinitionTray(app)
        }
        XCTAssertTrue(paragraph.exists)
    }
    @MainActor func testSelectionKeepsCopyAndAddsDefine() throws {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launch()
        openArticle(app)
        let paragraph = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "A quiet page")).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 10))
        paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 1)
        capture(app, name: "Selection menu")
        XCTAssertTrue(app.buttons["复制"].waitForExistence(timeout: 5))
        let define = app.buttons["猫忆查"]
        XCTAssertTrue(define.exists)
        for title in ["查找所选内容", "翻译", "搜索网页", "Translate", "Search Web"] {
            XCTAssertFalse(app.buttons[title].exists)
        }
        assertNativeDefineAfterLeximory(in: app, actions: ["猫忆查"])
        define.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch.waitForExistence(timeout: 5))
        dismissDefinitionTray(app)
        XCTAssertTrue(paragraph.exists)
    }
    @MainActor func testDefinitionSheetAndReturningToArticlePreserveAudio() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone fixture coordinate") }
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--browser-workspace-fixtures", "--workspace-audio-fixtures"]
        app.launch()
        XCTAssertTrue(app.buttons["我的书签"].waitForExistence(timeout: 15)); app.buttons["我的书签"].tap()
        let folder = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Field notes")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10)); folder.tap()
        app.buttons["browser-resource-fixture-reader"].firstMatch.tap()
        XCTAssertTrue(app.buttons["play-article-audio"].waitForExistence(timeout: 10))
        app.buttons["play-article-audio"].tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 10))
        let paragraph = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "We walked along the bank")).firstMatch
        XCTAssertTrue(paragraph.exists)
        paragraph.coordinate(withNormalizedOffset: CGVector(dx: 0.065, dy: 0.75)).tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch.waitForExistence(timeout: 5))
        dismissDefinitionTray(app)
        XCTAssertTrue(app.buttons["暂停"].exists)
        app.buttons["后退"].tap()
        XCTAssertTrue(app.buttons["browser-resource-fixture-reader"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["browser-resource-fixture-reader"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "playback-bar").firstMatch.exists)
        XCTAssertTrue(app.buttons["暂停"].exists)
    }
    @MainActor func testRubyPassageRemainsReadable() throws {
        let app = XCUIApplication()
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launch()
        openArticle(app)
        let reader = app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        let passage = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "東京で、腕組")).firstMatch
        for _ in 0..<6 {
            if passage.exists { break }
            reader.swipeUp()
        }
        XCTAssertTrue(passage.exists)
        capture(app, name: "Ruby passage")
    }
    @MainActor func testAccessibilityTextSizeReachesFinalContent() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launchArguments.append("--reader-end")
        app.launch()
        capture(app, name: "Libraries accessibility text")
        openArticle(app)
        let reader = app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        capture(app, name: "Accessibility text opening")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "last sentence matters")).firstMatch.waitForExistence(timeout: 5))
        capture(app, name: "Accessibility text final section")
    }
    @MainActor func testLibraryTextsReaderJourney() throws {
        let app = XCUIApplication()
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launch()
        XCTAssertFalse(app.buttons["text-fixture-reader"].exists)
        app.buttons["library-fixture-field-notes"].tap()
        XCTAssertTrue(app.buttons["text-fixture-reader"].waitForExistence(timeout: 5))
        capture(app, name: "文章")
        app.buttons["text-fixture-forest"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "reading-document").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The forest has no need to hurry")).firstMatch.exists)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["text-fixture-reader"].waitForExistence(timeout: 5))
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.buttons["BackButton"].tap()
            XCTAssertTrue(app.buttons["library-fixture-french"].waitForExistence(timeout: 5))
            app.buttons["library-fixture-french"].tap()
            app.buttons["text-fixture-voyage"].tap()
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "On peut voyager sans aller loin")).firstMatch.waitForExistence(timeout: 5))
        }
    }
    @MainActor func testCatalogDarkAppearance() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--dark-appearance"]
        if !app.launchArguments.contains("--fixtures") { app.launchArguments.append("--fixtures") }
        app.launch()
        capture(app, name: "Libraries dark")
        app.buttons["library-fixture-field-notes"].tap()
        XCTAssertTrue(app.buttons["text-fixture-reader"].waitForExistence(timeout: 5))
        capture(app, name: "Texts dark")
    }
    @MainActor private func openArticle(_ app: XCUIApplication, id: String = "fixture-reader") {
        let library = app.buttons["library-fixture-field-notes"]
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        library.tap()
        let article = app.buttons["text-\(id)"]
        for _ in 0..<5 where !article.isHittable { app.swipeUp() }
        XCTAssertTrue(article.waitForExistence(timeout: 5))
        if app.launchArguments.contains("UICTContentSizeCategoryAccessibilityXXXL") {
            capture(app, name: "Texts accessibility text")
        }
        article.tap()
    }
    @MainActor private func dismissDefinitionTray(_ app: XCUIApplication) {
        let tray = app.descendants(matching: .any).matching(identifier: "definition-tray").firstMatch
        if app.descendants(matching: .any).matching(identifier: "definition-top-tray").firstMatch.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).tap()
        } else if app.buttons["关闭释义"].exists {
            app.buttons["关闭释义"].tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.75)).tap()
        }
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: tray)], timeout: 5) == .completed)
    }
    @MainActor private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
