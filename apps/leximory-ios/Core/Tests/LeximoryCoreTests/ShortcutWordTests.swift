import Foundation
import Network
import Testing
import HTTPTypes
import OpenAPIRuntime
@testable import LeximoryCore

struct ShortcutWordTests {
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func screenAnnotationUploadsJPEGOverURLSession(hasSelection: Bool) async throws {
        let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            Self.respondToScreenAnnotation(on: connection, hasSelection: hasSelection)
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { ready in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    if let port = listener.port { ready.resume(returning: port.rawValue) }
                    else { ready.resume(throwing: URLError(.cannotConnectToHost)) }
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        let origin = try #require(URL(string: "http://127.0.0.1:\(port)"))
        let client = MobileClient(baseURL: origin, token: { _ in "fixture" })
        let result = try await client.annotateShortcutSelection(jpeg: jpeg)
        #expect(result?.language == (hasSelection ? "en" : nil))
        #expect(result?.annotation.lemma == (hasSelection ? "bank" : nil))
        #expect(result?.annotation.definition == (hasSelection ? "这里指河岸。" : nil))
        #expect(result?.annotation.etymology == (hasSelection ? "来自古诺尔斯语。" : nil))
    }

    private static func respondToScreenAnnotation(on connection: NWConnection, hasSelection: Bool, buffered: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { received, _, complete, error in
            guard let received, error == nil else { connection.cancel(); return }
            let request = buffered + received
            guard request.count < 4096 else { connection.cancel(); return }
            let text = String(decoding: request, as: UTF8.self)
            let fields = text.components(separatedBy: "\r\n\r\n")
            let headers = fields[0].lowercased().components(separatedBy: "\r\n")
            let length = headers.first { $0.hasPrefix("content-length: ") }.flatMap { Int($0.dropFirst(16)) }
            guard fields.count == 2, let length, fields[1].utf8.count >= length else {
                if complete { connection.cancel() }
                else { respondToScreenAnnotation(on: connection, hasSelection: hasSelection, buffered: request) }
                return
            }
            let payload = try? JSONDecoder().decode([String: String].self, from: Data(fields[1].utf8))
            let valid = headers.first == "post /api/mobile/v1/shortcuts/screen-annotation http/1.1"
                && headers.contains("authorization: bearer fixture") && payload == ["image": "/9j/2Q==", "format": "definition"]
            let body = hasSelection
                ? #"{"annotation":{"selection":"banks","explanation":"这里指河岸。","lookup":{"language":"en","annotation":{"lemma":"bank","definition":"这里指河岸。","etymology":"来自古诺尔斯语。","cognates":null}}}}"#
                : #"{"annotation":null}"#
            let status = valid ? "200 OK" : "400 Bad Request"
            connection.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    @Test func savesWithOneEndpointAndKeepsRetryIdentity() async throws {
        let transport = ShortcutTransport()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let origin = URL(string: "https://example.com")!
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "reader")
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "verified" }, localStore: store)
        let result = try await client.saveShortcutWord("bonjour")
        #expect(result.language == "fr")
        #expect(result.annotation.definition == "**你好**\n\n礼貌的问候。")
        #expect(result.markdown == "bonjour\n\n**你好**\n\n礼貌的问候。\n\n### 语源\n\n来自 *bon* 与 *jour*。\n\n### 同源词\n\n**jour**：一天。")
        #expect(await transport.operations == ["saveShortcutWord", "saveShortcutWord"])
        let requests = await transport.requestIDs
        #expect(requests.count == 2)
        #expect(requests.first == requests.last)
    }

    @Test(arguments: ["quota", "language", "signedOut"])
    func permanentFailuresDoNotRetry(failure: String) async throws {
        let transport = ShortcutTransport(failure: failure)
        let client = MobileClient(baseURL: URL(string: "https://example.com")!, transport: transport, token: { _ in "verified" })
        await #expect(throws: (any Error).self) { try await client.saveShortcutWord("bonjour") }
        #expect(await transport.operations == ["saveShortcutWord"])
    }

    private actor ShortcutTransport: ClientTransport {
        let failure: String?
        var operations: [String] = []
        var requestIDs: [String] = []
        init(failure: String? = nil) { self.failure = failure }

        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            operations.append(operationID)
            #expect(operationID == "saveShortcutWord")
            #expect(request.headerFields[.authorization] == "Bearer verified")
            #expect(baseURL.path == "/api/mobile/v1")
            #expect(request.path == "/shortcuts/words")
            let data = try await Data(collecting: #require(body), upTo: 65536)
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
            #expect(json["word"] == "bonjour")
            requestIDs.append(try #require(json["requestId"]))
            if let failure {
                let code = failure == "quota" ? "quota_exceeded" : failure == "language" ? "language_unresolved" : "unauthenticated"
                throw MobileFailure(error: .init(code: code, message: "无法保存", retryable: false))
            }
            if requestIDs.count == 1 { throw URLError(.networkConnectionLost) }
            return (HTTPResponse(status: .ok), HTTPBody(#"{"language":"fr","annotation":{"lemma":"bonjour","definition":"**你好**\n\n礼貌的问候。","etymology":"来自 *bon* 与 *jour*。","cognates":"**jour**：一天。"}}"#))
        }
    }
}
