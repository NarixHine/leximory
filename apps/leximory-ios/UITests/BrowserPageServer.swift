import XCTest
import Network

/// A loopback webpage server for browser UI tests, and the shared webpage selection-menu check.
final class BrowserPageServer {
    let listener: NWListener
    let url: String
    init(pdfData: Data? = nil, artwork: Bool = false, extraArticleContent: String = "", pageHTML: String? = nil) throws {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        let metadata = artwork ? "<meta property=\"og:image\" content=\"https://fixtures.leximory.invalid/forest.png\"><link rel=\"icon\" href=\"https://fixtures.leximory.invalid/forest.png\">" : ""
        let html = pageHTML ?? """
        <!doctype html><html><head><title>A quiet forest</title>\(metadata)<meta name="theme-color" content="#d4ddc9"><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:0;background:#fffdf7;color:#192024;font:19px/1.7 Georgia,serif}main{max-width:560px;margin:100px auto;padding:24px}small{font:12px sans-serif;letter-spacing:2px;color:#5d7468}h1{font-size:38px;line-height:1.2}p{margin-top:28px}</style>
        </head><body><main><small>FIELD NOTES</small><h1>A quiet forest</h1>
        <p>The morning light fell across the winding river. We walked slowly beneath the trees, noticing the small things along the bank.</p>
        <p>A bird called from somewhere beyond the path. For a moment, the forest seemed to hold its breath.</p>
        <p>There was no need to hurry. Every turn offered another reason to look a little closer.</p>\(extraArticleContent)<a href="/next">Continue walking</a></main></body></html>
        """
        let response = Data(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n" + html).utf8)
        let pdfResponse = pdfData.map { data in
            Data("HTTP/1.1 200 OK\r\nContent-Type: application/pdf\r\nContent-Disposition: inline; filename=\"River pages.pdf\"\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n".utf8) + data
        }
        let ready = XCTestExpectation(description: "Local article server")
        listener.stateUpdateHandler = { state in if case .ready = state { ready.fulfill() } }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global(qos: .userInitiated))
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { request, _, _, _ in
                let isPDF = request.map { String(decoding: $0, as: UTF8.self).hasPrefix("GET /document ") } == true
                connection.send(content: isPDF ? pdfResponse ?? response : response, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global(qos: .userInitiated))
        guard XCTWaiter.wait(for: [ready], timeout: 5) == .completed, let port = listener.port else {
            listener.cancel(); throw NSError(domain: "BrowserPageServer", code: 1)
        }
        url = "http://127.0.0.1:\(port.rawValue)/article"
    }
}

@MainActor func assertNativeDefineAfterLeximory(in app: XCUIApplication, actions: [String], file: StaticString = #filePath, line: UInt = #line) {
    let native = app.buttons.matching(NSPredicate(format: "label IN %@", ["辞典"])).firstMatch
    var pages = 0
    while !native.isHittable && pages < 3 {
        let next = app.buttons["reading-selection-更多"].firstMatch
        guard next.isHittable else { break }
        next.tap(); pages += 1
    }
    XCTAssertTrue(native.isHittable, "Native Define should remain available", file: file, line: line)
    if pages == 0, native.isHittable {
        for title in actions {
            let action = app.buttons[title]
            if action.isHittable {
                let comesAfter = native.frame.minY > action.frame.minY + 5 || native.frame.minX > action.frame.minX
                XCTAssertTrue(comesAfter, "Native Define should follow \(title)", file: file, line: line)
            }
        }
    }
    for _ in 0..<pages {
        let previous = app.buttons["reading-selection-返回"].firstMatch
        guard previous.isHittable else { break }
        previous.tap()
    }
}
