import CoreText
import UIKit
import XCTest

final class PDFTextRepairUITests: XCTestCase {
    private let lines = [
        "The quiet river carried autumn leaves past the old mill at dawn.",
        "Children walked along the bank and counted the herons in the reeds.",
        "By noon the fog had lifted and the market square filled with voices.",
        "Evening light settled over the roofs while the bells rang for supper.",
    ]

    @MainActor func testRepairMovesTheTextLayerOntoThePrint() throws {
        let fixture = FileManager.default.temporaryDirectory.appending(path: "drifted-\(UUID().uuidString).pdf")
        try drifted().write(to: fixture)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launch() }
        app.launchArguments = ["--fixtures", "--ebook-fixtures", "--pdf-text-repair-fixture", "-LEXIMORY_EXAMPLE_PDF", fixture.path]
        app.launch()
        app.buttons["library-fixture-ebooks"].tap()
        let pdf = app.buttons["text-fixture-pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        pdf.tap()

        let reader = app.descendants(matching: .any).matching(identifier: "ebook-reader").firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 60))
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "quiet river")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        let drifted = line.frame.midY
        if !app.buttons["ebook-contents"].exists { reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap() }
        let repair = app.buttons["pdf-text-repair"]
        XCTAssertTrue(repair.waitForExistence(timeout: 60), "The check should flag the drifted text layer.")
        repair.tap()
        let start = app.buttons["pdf-text-repair-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        capture(app, name: "PDF text repair offer")
        start.tap()
        XCTAssertTrue(repair.waitForNonExistence(timeout: 120), "The repaired file should replace the open one.")

        let repaired = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "quiet river")).firstMatch
        XCTAssertTrue(repaired.waitForExistence(timeout: 30))
        // The text sat 200 points below its print; it now sits on it.
        XCTAssertGreaterThan(drifted - repaired.frame.midY, 100, "before \(drifted), after \(repaired.frame.midY)")
        repaired.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["reading-selection-荧光笔"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.staticTexts["阅读位置"].value as? String, "第1页，共1页")
        capture(app, name: "PDF text repair selection on print")
    }

    /// The real install path: the repaired file is uploaded in place of the open one, notes move to the new
    /// version, and the reader adopts the new file at the same page.
    @MainActor func testRepairedFileIsSelectableAfterReplacingTheBook() throws {
        let app = XCUIApplication()
        defer { app.terminate(); app.launchArguments = []; app.launchEnvironment = [:]; app.launch() }
        app.launchArguments = ["--browser-workspace-fixtures"]
        app.launchEnvironment["LEXIMORY_FIXTURE_PDF"] = drifted().base64EncodedString()
        app.launch()
        XCTAssertTrue(app.buttons["我的书签"].waitForExistence(timeout: 15))
        app.buttons["我的书签"].tap()
        let pdf = app.buttons["browser-resource-workspace-pdf"].firstMatch
        if !pdf.waitForExistence(timeout: 3) {
            let folder = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Field notes")).firstMatch
            XCTAssertTrue(folder.waitForExistence(timeout: 10)); folder.tap()
        }
        XCTAssertTrue(pdf.waitForExistence(timeout: 10))
        if !pdf.isHittable { app.swipeUp() }
        pdf.tap()

        let reader = app.otherElements["ebook-reader"]
        XCTAssertTrue(reader.waitForExistence(timeout: 30))
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "quiet river")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        let drifted = line.frame.midY
        let repair = app.buttons["pdf-text-repair"]
        if !repair.waitForExistence(timeout: 30) { reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap() }
        XCTAssertTrue(repair.waitForExistence(timeout: 60), "The check should flag the drifted text layer.")
        if !repair.isHittable { reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap() }
        repair.tap()
        let start = app.buttons["pdf-text-repair-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(repair.waitForNonExistence(timeout: 120), "The repaired file should replace the open one.")

        let repaired = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "quiet river")).firstMatch
        XCTAssertTrue(repaired.waitForExistence(timeout: 30))
        XCTAssertGreaterThan(drifted - repaired.frame.midY, 100, "before \(drifted), after \(repaired.frame.midY)")
        capture(app, name: "Workspace PDF after text repair")
        repaired.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["reading-selection-荧光笔"].waitForExistence(timeout: 5), app.debugDescription)
        capture(app, name: "Workspace PDF selection after text repair")
    }

    /// A page printed as an image with its text layer 200 points below the print.
    private func drifted() -> Data {
        let size = CGSize(width: 612, height: 792)
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
        let print = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 48, y: 100 + CGFloat(index) * 36),
                                        withAttributes: [.font: UIFont(name: "Times New Roman", size: 18)!, .foregroundColor: UIColor.black])
            }
        }
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.draw(print.cgImage!, in: box)
        context.setTextDrawingMode(.invisible)
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for (index, line) in lines.enumerated() {
            let text = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: font]))
            context.textPosition = CGPoint(x: 48, y: size.height - 118 - CGFloat(index) * 36 - 200)
            CTLineDraw(text, context)
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    @MainActor private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
