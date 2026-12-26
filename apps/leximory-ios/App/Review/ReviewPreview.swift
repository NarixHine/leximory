#if DEBUG && targetEnvironment(simulator)
import Foundation
import LeximoryCore
import OpenAPIRuntime
import HTTPTypes

actor ReviewFixtureTransport: ClientTransport {
    private var translations: [[String: Any]] = {
        let streaming = ProcessInfo.processInfo.arguments.contains("--review-stream-fixture")
        let words = streaming ? ["discover", "quiet", "river", "connection", "wonder"]
            : ["quiet", "river", "discover", "connection", "wonder"]
        let language = ReaderLocale.glossLanguage
        let prompt = switch language {
        case "ja": "私たちは川辺で静かな場所を見つけました。"
        case "en": "We found a peaceful spot by the water."
        default: "我们在河边发现了一个安静的地方。"
        }
        return words.map { word in
            let complete = word == "quiet" || word == "river"
            var item: [String: Any] = ["prompt": prompt, "answer": "We discovered a quiet place by the river.", "keyword": word,
                                      "status": complete ? "complete" : "idle", "submission": complete ? "We found a quiet place." : NSNull(), "feedback": NSNull()]
            if language == "en" { item["kind"] = "rewrite" }
            return item
        }
    }()
    private var conversation: [String: Any] = ["prompt": "小黑猫问：今天有什么让你停下脚步的小事？", "keywords": ["quiet", "discover", "wonder"], "status": "idle", "submission": NSNull(), "feedback": NSNull(), "reply": NSNull()]
    private var pendingIndex: Int?
    private var pendingConversation = false
    private var reads = 0
    private var initialFailuresRemaining = ProcessInfo.processInfo.arguments.contains("--review-retry-fixture") ? 4
        : ProcessInfo.processInfo.arguments.contains("--review-recovery-fixture") ? 2 : 0
    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        let path = (request.path ?? "").components(separatedBy: "?")[0]
        var payload: [String: Any]
        if request.method == .post {
            guard let body else { throw URLError(.badServerResponse) }
            let input = try JSONSerialization.jsonObject(with: await Data(collecting: body, upTo: 65536)) as? [String: Any] ?? [:]
            if path == "/review/translation", let index = input["index"] as? Int, translations.indices.contains(index) {
                translations[index]["submission"] = input["submission"]
                translations[index]["status"] = "pending"
                pendingIndex = index; reads = 0
            } else if path == "/review/conversation" {
                conversation["submission"] = input["submission"]; conversation["status"] = "pending"
                pendingConversation = true; reads = 0
            }
            payload = ["success": true]
        } else if path == "/review/check" {
            if initialFailuresRemaining > 0 {
                initialFailuresRemaining -= 1
                throw URLError(.timedOut)
            }
            reads += 1
            if reads > 2 {
                if let index = pendingIndex {
                    translations[index]["status"] = "complete"
                    translations[index]["feedback"] = ["rationale": "意思传达得很清楚。", "badPairs": [["original": "We find", "improved": "We found"]]]
                    pendingIndex = nil
                }
                if pendingConversation {
                    conversation["status"] = "complete"
                    conversation["feedback"] = ["goodPairs": [["original": "quiet", "note": "这个词很贴合语境。"]], "badPairs": []]
                    conversation["reply"] = "I love those quiet moments too. Tell me more about your day."
                    pendingConversation = false
                }
            }
            payload = ["exists": true, "inProgress": false, "stage": "complete", "translations": translations, "conversation": conversation]
            if ProcessInfo.processInfo.arguments.contains("--review-stream-fixture"),
               request.headerFields[.accept] == "application/x-ndjson", reads == 1 {
                let frames: [[String: Any]] = [
                    ["exists": false, "inProgress": true, "translations": Array(translations.prefix(1))],
                    ["exists": false, "inProgress": true, "translations": []],
                    ["exists": false, "inProgress": true, "translations": Array(translations.prefix(3))],
                    ["exists": false, "inProgress": true, "translations": translations],
                    payload,
                ]
                let lines = try frames.map { Array(try JSONSerialization.data(withJSONObject: $0) + Data([10]))[...] }
                let chunks = AsyncThrowingStream<ArraySlice<UInt8>, Error> { continuation in
                    let task = Task {
                        do {
                            for (line, delay) in zip(lines, [0, 2, 3, 2, 9]) {
                                try await Task.sleep(for: .seconds(delay))
                                continuation.yield(line)
                            }
                            continuation.finish()
                        } catch { continuation.finish(throwing: error) }
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
                return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/x-ndjson"]),
                        HTTPBody(chunks, length: .unknown, iterationBehavior: .single))
            }

        } else {
            let words = translations.enumerated().map { index, item in ["id": "review-\(index)", "word": item["keyword"]!, "lang": "en", "lib": "fixture", "fields": ["original": item["keyword"]!, "lemma": item["keyword"]!, "definition": "A word remembered from your reading."]] }
            let completed = translations.filter { $0["status"] as? String == "complete" }.count
            let wrote = conversation["status"] as? String == "complete"
            let percentage = wrote ? 100 : completed * 100 / max(translations.count, 1)
            var days: [[String: Any]] = [["date": "2026-10-12", "displayDate": "10/12", "dayOfWeek": "Mon", "words": words, "count": words.count,
                                         "progressByLang": ["en": ["percentage": percentage, "conversationCompleted": wrote]], "isToday": false]]
            if ProcessInfo.processInfo.arguments.contains("--review-timeline-history-fixture") {
                var todayWords = words.prefix(1).map { word in
                    let phrase = "a quiet corner of the library overlooking the garden"
                    return word.merging(["id": "review-today-0", "word": phrase,
                                         "fields": ["original": phrase, "lemma": phrase, "definition": "A peaceful place to read."]]) { _, new in new }
                }
                todayWords.append(words[0].merging(["id": "review-today-en"]) { _, new in new })
                todayWords.append(["id": "review-today-ja", "word": "木漏れ日", "lang": "ja", "lib": "fixture-ja",
                                   "fields": ["original": "木漏れ日", "lemma": "木漏れ日", "definition": "Sunlight through leaves."]])
                todayWords.append(words[1].merging(["id": "review-today-river"]) { _, new in new })
                days.insert(["date": "2026-10-13", "displayDate": "10/13", "dayOfWeek": "Tue", "words": todayWords,
                             "count": todayWords.count, "progressByLang": [String: Any](), "isToday": true], at: 0)
                let history = [("09", "Fri", 2, 100), ("08", "Thu", 4, 60), ("07", "Wed", 1, 0)]
                for (day, weekday, count, progress) in history {
                    let archivedWords = words.prefix(count).enumerated().map { index, word in
                        word.merging(["id": "review-\(day)-\(index)"]) { _, id in id }
                    }
                    days.append(["date": "2026-10-\(day)", "displayDate": "10/\(day)", "dayOfWeek": weekday, "words": archivedWords, "count": count,
                                 "progressByLang": ["en": ["percentage": progress, "conversationCompleted": progress == 100]], "isToday": false])
                }
            }
            payload = ["days": days]
        }
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(try JSONSerialization.data(withJSONObject: payload)))
    }
}
#endif
