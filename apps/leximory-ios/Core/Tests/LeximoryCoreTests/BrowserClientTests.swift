import Foundation
import Network
import Testing
import OpenAPIRuntime
import HTTPTypes
@testable import LeximoryCore

struct BrowserClientTests {
    @Test func unsetBrowserChoicesAreOmittedFromTheWirePayload() throws {
        for bookmark in [String?.none, "bookmark"] {
            let payload = Operations.browserSelection.Input.Body.jsonPayload(quote: "quiet", context: "quiet", offset: 0,
                url: "https://news.example", bookmarkId: bookmark, libraryId: nil)
            let encoded = try JSONEncoder().encode(payload)
            let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            #expect(json["libraryId"] == nil)
            #expect(json["bookmarkId"] as? String == bookmark)
        }
    }
    /// A discontinuous expression's parts travel as UTF-16 ranges of the context, through the
    /// production URLSession transport; a literal selection sends none.
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func expressionPartsReachTheServerOverURLSession(expression: Bool) async throws {
        let received = ReceivedBodies()
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            Self.respondToSelection(on: connection, received: received)
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { ready in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    if let port = listener.port { ready.resume(returning: port.rawValue) } else { ready.resume(throwing: URLError(.cannotConnectToHost)) }
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        let client = MobileClient(baseURL: try #require(URL(string: "http://127.0.0.1:\(port)")), token: { _ in "fixture" })
        let context = "They 👀 ruled further intervention out."
        let target = try await client.browserSelection(url: "https://news.example", quote: "ruled", context: context, offset: 8,
            bookmarkID: nil, libraryID: nil,
            components: expression ? [NSRange(location: 8, length: 5), NSRange(location: 35, length: 3)] : nil)
        #expect(target.selectionId == "selection")
        let body = try #require(await received.bodies.first)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["offset"] as? Int == 8)
        if expression {
            let parts = try #require(json["components"] as? [[String: Int]])
            #expect(parts == [["offset": 8, "length": 5], ["offset": 35, "length": 3]])
            #expect(parts.map { (context as NSString).substring(with: NSRange(location: $0["offset"]!, length: $0["length"]!)) } == ["ruled", "out"])
        } else {
            #expect(json["components"] == nil)
        }
    }

    private actor ReceivedBodies {
        var bodies: [Data] = []
        func append(_ body: Data) { bodies.append(body) }
    }

    private static func respondToSelection(on connection: NWConnection, received: ReceivedBodies, buffered: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, complete, error in
            guard let data, error == nil else { connection.cancel(); return }
            let request = buffered + data
            let text = String(decoding: request, as: UTF8.self)
            let fields = text.components(separatedBy: "\r\n\r\n")
            let headers = fields[0].lowercased().components(separatedBy: "\r\n")
            let length = headers.first { $0.hasPrefix("content-length: ") }.flatMap { Int($0.dropFirst(16)) }
            guard fields.count == 2, let length, fields[1].utf8.count >= length else {
                if complete { connection.cancel() } else { respondToSelection(on: connection, received: received, buffered: request) }
                return
            }
            let valid = headers.first == "post /api/mobile/v1/browser/selection http/1.1" && headers.contains("authorization: bearer fixture")
            Task {
                await received.append(Data(fields[1].utf8))
                let body = #"{"selectionId":"selection","language":"en","libraryId":null,"libraryName":"英语词汇仓库","shadow":true}"#
                let status = valid ? "200 OK" : "400 Bad Request"
                connection.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8),
                                completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    @Test func bookmarkRetriesKeepIdentityAndDecodeURL() async throws {
        let transport = BrowserTransport()
        let client = MobileClient(baseURL: URL(string: "https://example.com")!, transport: transport, token: { _ in "verified" })
        let bookmark = try await client.createBookmark(libraryID: "library", url: "https://news.example/article", requestID: "stable-request")
        #expect(bookmark.format == "bookmark")
        #expect(bookmark.bookmarkURL == "https://news.example/article")
        #expect(await transport.requests.map(\.requestID) == ["stable-request", "stable-request"])
    }
    @Test func browserSelectionCarriesBothLibraryAndBookmarkChoices() async throws {
        let transport = BrowserTransport()
        let client = MobileClient(baseURL: URL(string: "https://example.com")!, transport: transport, token: { _ in "verified" })
        let target = try await client.browserSelection(url: "https://news.example/article", quote: "bonjour", context: "bonjour", offset: 0,
            bookmarkID: "bookmark", libraryID: "library")
        #expect(target.language == "en")
        #expect(target.libraryId == "library")
        #expect(await transport.requests.first?.bookmarkID == "bookmark")
        #expect(await transport.requests.first?.libraryID == "library")
    }
    @Test func serviceFailureDoesNotDisableTheNextLookup() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let origin = URL(string: "https://example.com")!
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "reader")
        let transport = FailingSelectionTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "verified" }, localStore: store)
        let result = try await client.browserSelection(url: "https://news.example", quote: "quiet", context: "quiet", offset: 0, bookmarkID: nil, libraryID: nil)
        #expect(result.language == "en")
        #expect(await transport.calls == 2)
    }
    private actor FailingSelectionTransport: ClientTransport {
        var calls = 0
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            calls += 1
            #expect(request.headerFields[HTTPField.Name("X-Leximory-Request-ID")!] != nil)
            if calls == 1 {
                return (HTTPResponse(status: .serviceUnavailable, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"error":{"code":"service_unavailable","message":"稍后重试","retryable":true}}"#))
            }
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"selectionId":"selection","language":"en","libraryId":null,"libraryName":"英语词汇仓库","shadow":true}"#))
        }
    }
    private actor BrowserTransport: ClientTransport {
        struct Request: Sendable { let requestID: String?; let bookmarkID: String?; let libraryID: String? }
        var requests: [Request] = []
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            #expect(request.headerFields[.authorization] == "Bearer verified")
            let data = try await Data(collecting: #require(body), upTo: 65536)
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            requests.append(Request(requestID: json["requestId"] as? String, bookmarkID: json["bookmarkId"] as? String, libraryID: json["libraryId"] as? String))
            if operationID == "createBookmark" {
                if requests.count == 1 { throw URLError(.networkConnectionLost) }
                return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"id":"bookmark","libraryId":"library","title":"News","topics":[],"emoji":"🌐","createdAt":null,"format":"bookmark","bookmarkURL":"https://news.example/article"}"#))
            }
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"selectionId":"selection","language":"en","libraryId":"library","libraryName":"English News","shadow":false}"#))
        }
    }
}
