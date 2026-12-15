import Foundation
import Network
import Testing
import HTTPTypes
import OpenAPIRuntime
@testable import LeximoryCore

struct ReviewTests {
    @Test func timelineCountsOneFinishedLanguagePerCalendarDay() throws {
        func day(_ date: String, _ en: Int, _ ja: Int) -> ReviewDay {
            ReviewDay(date: date, displayDate: date, dayOfWeek: "", words: [], progressByLang: [
                "en": .init(percentage: en, conversationCompleted: false),
                "ja": .init(percentage: ja, conversationCompleted: false)
            ], isToday: false)
        }
        let timeline = ReviewTimeline(days: [
            day("2026-03-05", 0, 100), day("2026-03-03", 100, 100), day("2026-03-02", 60, 99),
            day("2026-03-01", 100, 0)
        ], nextCursor: "older", reviewedDates: ["2026-02-28", "2026-03-01"])
        let cached = try JSONDecoder().decode(ReviewTimeline.self, from: JSONEncoder().encode(timeline))
        let streaks = cached.streaks(overrides: [:])
        #expect(streaks["2026-03-01"] == 2)
        #expect(streaks["2026-03-02"] == nil)
        #expect(streaks["2026-03-03"] == 1)
        let updated = cached.streaks(overrides: ["2026-03-02:ja": .init(percentage: 100, conversationCompleted: false)])
        #expect(updated["2026-03-03"] == 4)
        #expect(updated["2026-03-05"] == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func firstReviewTranslationArrivesThroughURLSessionBeforeTheResponseEnds() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        let (release, gate) = AsyncStream<Void>.makeStream()
        defer { gate.finish() }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { bytes, _, _, _ in
                let request = String(decoding: bytes ?? Data(), as: UTF8.self).lowercased()
                guard request.hasPrefix("get /api/mobile/v1/review/check?date=2026-10-12&lang=en "),
                      request.contains("\r\nauthorization: bearer fixture\r\n"),
                      request.contains("\r\naccept: application/x-ndjson\r\n") else {
                    connection.cancel()
                    return
                }
                let first = #"{"exists":false,"inProgress":true,"translations":[{"prompt":"河边。","answer":"By the river.","keyword":"river"}]}"# + "\n"
                let final = #"{"exists":true,"inProgress":false,"translations":[{"prompt":"河边。","answer":"By the river.","keyword":"river"},{"prompt":"安静。","answer":"Quiet.","keyword":"quiet"}]}"# + "\n"
                let headers = "HTTP/1.1 200 OK\r\nContent-Type: application/x-ndjson\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n"
                let firstBytes = Data(first.utf8)
                let split = firstBytes.firstIndex { $0 >= 128 }! + 1
                let head = Data(headers.utf8) + Self.chunk(firstBytes[..<split]) + Self.chunk(firstBytes[split...])
                connection.send(content: head, completion: .contentProcessed { error in
                    guard error == nil else { connection.cancel(); return }
                    Task {
                        for await _ in release { break }
                        let tail = Self.chunk(Data(final.utf8)) + Data("0\r\n\r\n".utf8)
                        connection.send(content: tail, completion: .contentProcessed { _ in connection.cancel() })
                    }
                })
            }
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    if let port = listener.port { continuation.resume(returning: port.rawValue) }
                    else { continuation.resume(throwing: URLError(.cannotConnectToHost)) }
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        let origin = try #require(URL(string: "http://127.0.0.1:\(port)"))
        let client = MobileClient(baseURL: origin, token: { _ in "fixture" })
        let selection = ReviewSelection(date: "2026-10-12", language: "en")
        var updates = client.reviewUpdates(selection).makeAsyncIterator()
        let partial = try #require(await updates.next())
        #expect(partial.inProgress)
        #expect(partial.translations?.map(\.prompt) == ["河边。"])
        gate.yield()
        let final = try #require(await updates.next())
        #expect(final.exists && !final.inProgress)
        #expect(final.translations?.map(\.keyword) == ["river", "quiet"])
        #expect(try await updates.next() == nil)
    }

    private static func chunk(_ data: Data) -> Data {
        Data("\(String(data.count, radix: 16))\r\n".utf8) + data + Data("\r\n".utf8)
    }

    @Test func partialPollKeepsTheOpenExerciseAndItsEvaluation() throws {
        let decoder = JSONDecoder()
        let previous = try decoder.decode(ReviewSnapshot.self, from: Data(#"{"exists":false,"inProgress":true,"translations":[{"prompt":"翻译这句话。","answer":"A quiet place.","keyword":"quiet","submission":"A quiet place.","status":"complete","feedback":{"rationale":"表达自然。","badPairs":[]}}]}"#.utf8))
        let partial = try decoder.decode(ReviewSnapshot.self, from: Data(#"{"exists":false,"inProgress":true,"translations":[{"prompt":"","answer":"","keyword":"quiet"},{"prompt":"河边。","answer":"By the river.","keyword":"river"}]}"#.utf8))
        let merged = partial.preservingStreamedContent(from: previous)
        #expect(merged.translations?.count == 2)
        #expect(merged.translations?.first?.prompt == "翻译这句话。")
        #expect(merged.translations?.first?.submission == "A quiet place.")
        #expect(merged.translations?.first?.feedback?.rationale == "表达自然。")
        let omitted = try decoder.decode(ReviewSnapshot.self, from: Data(#"{"exists":true,"inProgress":false}"#.utf8))
        #expect(omitted.preservingStreamedContent(from: merged).translations?.count == 2)
    }

    @Test func newEvaluationReplacesThePreviousFeedback() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(ReviewSnapshot.self, from: Data(#"{"exists":true,"inProgress":false,"translations":[{"prompt":"翻译。","answer":"We found it.","keyword":"find","submission":"We find it.","status":"pending"}]}"#.utf8))
        let new = try decoder.decode(ReviewSnapshot.self, from: Data(#"{"exists":true,"inProgress":false,"translations":[{"prompt":"翻译。","answer":"We found it.","keyword":"find","submission":"We find it.","status":"complete","feedback":{"badPairs":[{"original":"find","improved":"found"}]}}]}"#.utf8))
        let merged = new.preservingStreamedContent(from: old)
        #expect(merged.translations?.first?.status == .complete)
        #expect(merged.translations?.first?.feedback?.badPairs.first?.improved == "found")
    }

    @Test(arguments: [(0, false, 1), (1, false, 20), (2, false, 40), (3, true, 60), (5, true, 100)])
    func translationsUnlockWritingAtSixtyPercent(completed: Int, unlocked: Bool, percentage: Int) throws {
        let items = (0..<5).map { index in
            ReviewTranslation(prompt: "Translate", answer: "Answer", keyword: "word", submission: nil, status: index < completed ? .complete : .idle, feedback: nil)
        }
        let review = ReviewSnapshot(exists: true, inProgress: false, story: "Story", translations: items, conversation: nil)
        #expect(review.conversationUnlocked == unlocked)
        #expect(review.percentage == percentage)
        #expect(review.requiredTranslations == 3)
    }
    @Test func writingCompletesTheReviewAndEmptyTranslationsStayLocked() {
        let writing = ReviewConversation(prompt: "Write", keywords: [], submission: "Hello", status: .complete, feedback: nil, reply: "Hello")
        let review = ReviewSnapshot(exists: true, inProgress: false, story: "Story", translations: [], conversation: writing)
        #expect(review.percentage == 100)
        #expect(!review.conversationUnlocked)
        #expect(!review.needsRefresh)
    }
    @Test func reviewReadsRefreshExpiredTokensAndSubmissionsUseTheSelectedDay() async throws {
        let transport = ReviewTransport()
        let client = MobileClient(baseURL: URL(string: "https://review.example")!, transport: transport, token: { rejected in rejected == nil ? "expired" : "fresh" })
        let selection = ReviewSelection(date: "2026-10-12", language: "fr")
        let snapshot = try await client.reviewSnapshot(selection)
        #expect(snapshot.exists)
        #expect(await transport.authorizations == ["Bearer expired", "Bearer fresh"])
        try await client.submitReview(selection, index: 2, submission: "Bonjour")
        let input = try #require(await transport.submission)
        #expect(input.date == "2026-10-12")
        #expect(input.lang == "fr")
        #expect(input.index == 2)
        #expect(input.submission == "Bonjour")
        #expect(await transport.paths.last == "/review/translation")
    }
    @Test func failedSubmissionsAreNeverAutomaticallyReplayed() async throws {
        let transport = ReviewTransport(failSubmission: true)
        let client = MobileClient(baseURL: URL(string: "https://review.example")!, transport: transport, token: { _ in "fresh" })
        await #expect(throws: URLError.self) {
            try await client.submitReview(ReviewSelection(date: "2026-10-12", language: "en"), index: nil, submission: "Hello")
        }
        #expect(await transport.paths == ["/review/conversation"])
    }

    @Test func interruptedReviewReadCanReachTheServerOnItsNextPoll() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let origin = try #require(URL(string: "https://review.example"))
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "reader")
        let transport = InterruptedReviewTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "fresh" }, localStore: store)
        let selection = ReviewSelection(date: "2026-10-12", language: "en")
        await #expect(throws: URLError.self) { try await client.reviewSnapshot(selection) }
        let snapshot = try await client.reviewSnapshot(selection)
        #expect(snapshot.exists)
        #expect(await transport.calls == 2)
        #expect(await store.status().online)
    }

    private actor InterruptedReviewTransport: ClientTransport {
        private(set) var calls = 0
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            calls += 1
            if calls == 1 { throw URLError(.networkConnectionLost) }
            return (HTTPResponse(status: .ok), HTTPBody(#"{"exists":true,"inProgress":false,"translations":[]}"#))
        }
    }

    private actor ReviewTransport: ClientTransport {
        struct Input: Decodable { let date: String; let lang: String; let index: Int?; let submission: String? }
        let failSubmission: Bool
        var authorizations: [String] = []
        var paths: [String] = []
        var submission: Input?
        init(failSubmission: Bool = false) { self.failSubmission = failSubmission }
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            authorizations.append(request.headerFields[.authorization] ?? "")
            paths.append(request.path ?? "")
            if request.method == .get && request.headerFields[.authorization] == "Bearer expired" {
                return (HTTPResponse(status: .unauthorized), HTTPBody("{}"))
            }
            if let body {
                submission = try JSONDecoder().decode(Input.self, from: await Data(collecting: body, upTo: 65536))
                if failSubmission { throw URLError(.networkConnectionLost) }
                return (HTTPResponse(status: .ok), HTTPBody(#"{"success":true}"#))
            }
            return (HTTPResponse(status: .ok), HTTPBody(#"{"exists":true,"inProgress":false,"stage":"complete","story":"A story","translations":[],"conversation":null}"#))
        }
    }
}
