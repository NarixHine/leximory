import Foundation
import Testing
@testable import Leximory

struct BrowserShareLinkTests {
    @Test func roundTripsPagesWithQueriesAndFragments() throws {
        let page = try #require(URL(string: "https://example.com/a%20b/news?id=3&q=c+d&r=%26#section"))
        let link = try #require(BrowserShareLink.url(opening: page))
        #expect(link.scheme == "leximory" && link.host == "browse")
        #expect(BrowserShareLink.page(from: link) == page)
    }

    @Test func acceptsOnlyWebPages() throws {
        #expect(BrowserShareLink.url(opening: try #require(URL(string: "file:///tmp/book.epub"))) == nil)
        #expect(BrowserShareLink.url(opening: try #require(URL(string: "javascript:alert(1)"))) == nil)
        #expect(BrowserShareLink.page(from: try #require(URL(string: "leximory://browse?url=javascript%3Aalert(1)"))) == nil)
        #expect(BrowserShareLink.page(from: try #require(URL(string: "leximory://read/abc"))) == nil)
    }
}
