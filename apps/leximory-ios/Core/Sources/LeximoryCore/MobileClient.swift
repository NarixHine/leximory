import Foundation
import CryptoKit
import OpenAPIRuntime
import OpenAPIURLSession
import HTTPTypes
import os

public struct CatalogLibrary: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let language: String
    public let owned: Bool
    public var archived: Bool
    public let shadow: Bool
}
public struct CatalogText: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let libraryId: String
    public let title: String
    public let topics: [String]
    public let emoji: String?
    public let createdAt: String?
    public let format: String
    public var bookmarkURL: String? = nil
}
public struct CatalogPage<Item: Codable & Sendable>: Codable, Sendable {
    public let items: [Item]
    public let nextCursor: String?
}
public struct Account: Codable, Sendable {
    public struct Allowance: Codable, Sendable {
        public let used: Double
        public let limit: Double
        public let resetsIn: Int
        public init(used: Double, limit: Double, resetsIn: Int) {
            self.used = used; self.limit = limit; self.resetsIn = resetsIn
        }
    }
    public let userId: String
    public let plan: String
    public let definitions: Allowance
}
public struct SavedVocabulary: Decodable, Sendable {
    public let id: String
    public let libraryId: String
}
public struct ShortcutWordResult: Decodable, Sendable {
    public let language: String
    public let annotation: Definition

    public var markdown: String {
        var sections = [annotation.lemma, annotation.definition]
        if let etymology = annotation.etymology, !etymology.isEmpty { sections.append("### " + String(localized: "语源", bundle: .module) + "\n\n" + etymology) }
        if let cognates = annotation.cognates, !cognates.isEmpty { sections.append("### " + String(localized: "同源词", bundle: .module) + "\n\n" + cognates) }
        return sections.joined(separator: "\n\n")
    }
}
public struct BrowserTarget: Codable, Sendable {
    public let selectionId: String
    public let language: String
    public let libraryId: String?
    public let libraryName: String
    public let shadow: Bool
    public var displayLanguage: String {
        learningLanguageName(language)
    }
}
public struct BrowserRule: Codable, Identifiable, Sendable {
    public let domain: String
    public let libraryId: String
    public var id: String { domain }
}
public struct VocabularyFields: Codable, Hashable, Sendable {
    public var original: String
    public var lemma: String
    public var definition: String
    public var etymology: String?
    public var cognates: String?
    public init(original: String, definition: Definition) {
        self.original = original; lemma = definition.lemma; self.definition = definition.definition
        etymology = definition.etymology; cognates = definition.cognates
    }
    public var note: Definition { Definition(lemma: lemma, definition: definition, etymology: etymology, cognates: cognates) }
    public var isValid: Bool {
        !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !lemma.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && [original, lemma, definition, etymology ?? "", cognates ?? ""].allSatisfy { !$0.contains("||") && !$0.contains("{") && !$0.contains("}") }
        && original.count <= 1024 && lemma.count <= 1024 && [definition, etymology ?? "", cognates ?? ""].allSatisfy { $0.count <= 16000 }
    }
}
public struct SavedWord: Codable, Identifiable, Sendable {
    public let id: String
    public let libraryId: String
    public let fields: VocabularyFields
    public let createdAt: String?
    public let protected: Bool?
    public init(id: String, libraryId: String, fields: VocabularyFields, createdAt: String? = nil, protected: Bool? = nil) {
        self.id = id; self.libraryId = libraryId; self.fields = fields
        self.createdAt = createdAt; self.protected = protected
    }
    public func replacingFields(_ fields: VocabularyFields) -> SavedWord {
        SavedWord(id: id, libraryId: libraryId, fields: fields, createdAt: createdAt, protected: protected)
    }

}
public struct EditableText: Codable, Sendable {
    public let text: CatalogText
    public let content: String
    public let revision: String
    public let contentEditable: Bool
}
public struct TextEdit: Codable, Equatable, Sendable {
    public var title: String
    public var topics: [String]
    public var emoji: String?
    public var content: String
    public init(_ source: EditableText) {
        title = source.text.title; topics = source.text.topics; emoji = source.text.emoji; content = source.content
    }
}
public struct RemoteDocument: Codable, Equatable, Sendable {
    public let text: CatalogText
    public let library: CatalogLibrary
    public let document: ReadingDocument?
    public let annotationProgress: String?
    public var fullArticleAudioId: String? = nil

    public var metadataOnly: Self {
        Self(text: text, library: library, document: nil, annotationProgress: nil)
    }

    public func preservingArticleAudio(from previous: RemoteDocument?) -> Self {
        guard fullArticleAudioId == nil, let previous, previous.text.id == text.id,
              previous.library.language == library.language,
              let audioID = previous.fullArticleAudioId, let document, let original = previous.document,
              document.hasSameArticleText(as: original) else { return self }
        var details = self
        details.fullArticleAudioId = audioID
        return details
    }
}
public typealias EbookHighlightColor = Components.Schemas.EbookHighlightColor

public struct EbookBookmark: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let quote: String
    public let chapter: String?
    public let location: String?
    public let createdAt: String?
    public let color: EbookHighlightColor
    public init(id: Int, quote: String, chapter: String?, location: String?, createdAt: String? = nil, color: EbookHighlightColor = .sage) {
        self.id = id; self.quote = quote; self.chapter = chapter; self.location = location; self.createdAt = createdAt
        self.color = color
    }
    private enum CodingKeys: String, CodingKey { case id, quote, chapter, location, createdAt, color }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        quote = try values.decode(String.self, forKey: .quote)
        chapter = try values.decodeIfPresent(String.self, forKey: .chapter)
        location = try values.decodeIfPresent(String.self, forKey: .location)
        createdAt = try values.decodeIfPresent(String.self, forKey: .createdAt)
        color = try values.decodeIfPresent(EbookHighlightColor.self, forKey: .color) ?? .sage
    }
}
public struct EbookDescriptor: Codable, Sendable {
    public let text: CatalogText
    public let library: CatalogLibrary
    public let url: URL
    public let format: String
    public let expiresAt: Date
    public let location: String?
    public let bookmarks: [EbookBookmark]
    public var outlineRevision: String? = nil
    public var sourceVersion: String? = nil
    public var pdfSourceVersion: String? {
        sourceVersion ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
    }
}
public struct AudioDescriptor: Codable, Sendable {
    public let url: URL
    public let expiresAt: Date
}
public struct MobileFailure: Error, Codable, Sendable {
    public struct Detail: Codable, Sendable {
        public let code: String
        public let message: String
        public let retryable: Bool
    }
    public let error: Detail
    public init(error: Detail) { self.error = error }
}
private struct APIExpiryDates: DateTranscoder {
    func encode(_ date: Date) throws -> String { Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date) }
    func decode(_ value: String) throws -> Date {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) { return date }
        return try Date.ISO8601FormatStyle().parse(value)
    }
}
/// The language the app runs in, and the language AI explanations are written in (`GlossLanguage` in `@repo/schema`).
public enum ReaderLocale {
    /// The app's resolved localization: `zh-Hans`, `ja` or `en`.
    public static var interfaceLanguage: String {
        Bundle.main.preferredLocalizations.first.flatMap { ["zh-Hans", "ja", "en"].contains($0) ? $0 : nil } ?? "en"
    }
    /// 设定 › 注解语言, shared with the extensions through the app group. Empty follows the interface language.
    public static let glossPreferenceKey = "reader.glossLanguage"
    public static let glossLanguages = ["zh-Hans", "ja", "en"]
    public static var preferences: UserDefaults { UserDefaults(suiteName: "group.com.leximory.reader") ?? .standard }
    /// The language definitions and feedback are written in.
    public static var glossLanguage: String {
        let chosen = preferences.string(forKey: glossPreferenceKey) ?? ""
        return glossLanguages.contains(chosen) ? chosen : interfaceLanguage
    }

    static func apply(to fields: inout HTTPFields) {
        fields[.acceptLanguage] = interfaceLanguage
        fields[HTTPField.Name("Leximory-Gloss-Language")!] = glossLanguage
        fields[HTTPField.Name("Leximory-Time-Zone")!] = TimeZone.current.identifier
    }
}
private struct BearerMiddleware: ClientMiddleware {
    let token: @Sendable (String?) async throws -> String
    let unauthorized: @Sendable (String) async -> Void
    var store: LocalReadingStore? = nil
    var notesStore: PDFNotesStore? = nil
    func intercept(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
                   next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)) async throws -> (HTTPResponse, HTTPBody?) {
        try await store?.requireOnline()
        var request = request
        let diagnosticID = UUID().uuidString
        request.headerFields[HTTPField.Name("X-Leximory-Request-ID")!] = diagnosticID
        ReaderLocale.apply(to: &request.headerFields)
        let started = ContinuousClock.now
        let logger = Logger(subsystem: "com.leximory.reader", category: "api")
        let original = try await token(nil)
        request.headerFields[.authorization] = "Bearer \(original)"
        var result: (HTTPResponse, HTTPBody?)
        do {
            result = try await next(request, body, baseURL)
        } catch {
            logger.error("Request failed: operation=\(operationID, privacy: .public) id=\(diagnosticID, privacy: .public) code=\((error as NSError).code)")
            throw error
        }
        if result.0.status.code == 401 && request.method == .get {
            request.headerFields[.authorization] = "Bearer \(try await token(original))"
            try Task.checkCancellation()
            result = try await next(request, body, baseURL)
        }
        var requiresRecentAuthentication = false
        if result.0.status.code == 401, let responseBody = result.1 {
            let bytes = try await Data(collecting: responseBody, upTo: 65536)
            requiresRecentAuthentication = (try? JSONDecoder().decode(MobileFailure.self, from: bytes))?.error.code == "reauthentication_required"
            result.1 = HTTPBody(bytes)
        }
        if result.0.status.code == 401 && !requiresRecentAuthentication {
            await unauthorized(request.headerFields[.authorization]?.replacingOccurrences(of: "Bearer ", with: "") ?? original)
        }
        let noteOperation = operationID == "pdfNotes" || operationID == "savePDFNote"
        let outlineOperation = operationID == "generatePDFOutline" || operationID == "savePDFOutline"
        if !noteOperation, !outlineOperation, [403, 404].contains(result.0.status.code),
           !(result.0.status.code == 403 && ["uploadEbook", "replaceEbook"].contains(operationID)), let path = request.path {
            let parts = path.split(separator: "?")[0].split(separator: "/")
            if parts.first == "texts", parts.count > 1 {
                await store?.removeText(String(parts[1]))
                try? await notesStore?.revokeSources(textID: String(parts[1]))
            }
            if parts.first == "libraries", parts.count > 1 {
                await store?.removeLibrary(String(parts[1]))
                try? await notesStore?.revokeSources(libraryID: String(parts[1]))
            }
        }
        logger.info("Response: operation=\(operationID, privacy: .public) id=\(diagnosticID, privacy: .public) status=\(result.0.status.code) duration=\(String(describing: started.duration(to: .now)), privacy: .public)")
        if result.0.status.code >= 400, let responseBody = result.1 {
            let bytes = try await Data(collecting: responseBody, upTo: 65536)
            if let failure = try? JSONDecoder().decode(MobileFailure.self, from: bytes) {
                if noteOperation, failure.error.code == "inaccessible", let path = request.path {
                    let parts = path.split(separator: "?")[0].split(separator: "/")
                    if parts.first == "texts", parts.count > 1 {
                        await store?.removeText(String(parts[1]))
                        try? await notesStore?.revokeSources(textID: String(parts[1]))
                    }
                }
                throw failure
            }
            throw URLError(.badServerResponse)
        }
        return result
    }
}
public struct MobileClient: Sendable {
    private let client: Client
    private let transport: any ClientTransport
    private let bearerMiddleware: BearerMiddleware
    public let webURL: URL
    public let localStore: LocalReadingStore?
    public let notesStore: PDFNotesStore?
    public static func cause(of error: any Error) -> any Error {
        if let clientError = error as? ClientError { return cause(of: clientError.underlyingError) }
        return error
    }
    public init(baseURL: URL, token: @escaping @Sendable (String?) async throws -> String, unauthorized: @escaping @Sendable (String) async -> Void = { _ in }, localStore: LocalReadingStore? = nil, notesStore: PDFNotesStore? = nil) {
        self.init(baseURL: baseURL, transport: ArticleAudioTransport(), token: token, unauthorized: unauthorized, localStore: localStore, notesStore: notesStore)
    }
    public init(baseURL: URL, transport: any ClientTransport, token: @escaping @Sendable (String?) async throws -> String, unauthorized: @escaping @Sendable (String) async -> Void = { _ in }, localStore: LocalReadingStore? = nil, notesStore: PDFNotesStore? = nil) {
        webURL = baseURL
        let middleware = BearerMiddleware(token: token, unauthorized: unauthorized, store: localStore, notesStore: notesStore)
        let sharedTransport = ReadCoalescingTransport(transport)
        bearerMiddleware = middleware
        self.transport = sharedTransport
        self.localStore = localStore
        self.notesStore = notesStore
        client = Client(serverURL: baseURL.appending(path: "api/mobile/v1"), configuration: .init(dateTranscoder: APIExpiryDates()), transport: sharedTransport, middlewares: [middleware])
    }
    private func reviewResponse(_ path: String, body: Data? = nil, streaming: Bool = false) async throws -> (HTTPResponse, HTTPBody) {
        let base = webURL.appending(path: "api/mobile/v1")
        var request = HTTPRequest(method: body == nil ? .get : .post, scheme: base.scheme, authority: base.host, path: "/review" + path)
        request.headerFields[.contentType] = "application/json"
        if streaming { request.headerFields[.accept] = "application/x-ndjson" }
        let (response, responseBody) = try await bearerMiddleware.intercept(request, body: body.map { HTTPBody($0) }, baseURL: base, operationID: "review") { request, body, base in
            try await transport.send(request, body: body, baseURL: base, operationID: "review")
        }
        guard let responseBody else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(response.status.code) else {
            let data = try await Data(collecting: responseBody, upTo: 4 * 1024 * 1024)
            if let failure = try? JSONDecoder().decode(MobileFailure.self, from: data) { throw failure }
            throw ReviewHTTPError(status: response.status.code)
        }
        return (response, responseBody)
    }

    private func reviewRequest<Result: Decodable & Sendable>(_ path: String, body: Data? = nil) async throws -> Result {
        let (_, responseBody) = try await reviewResponse(path, body: body)
        let data = try await Data(collecting: responseBody, upTo: 4 * 1024 * 1024)
        return try JSONDecoder().decode(Result.self, from: data)
    }

    public func reviewTimeline(cursor: String? = nil) async throws -> ReviewTimeline {
        var query = URLComponents()
        if let cursor { query.queryItems = [.init(name: "cursor", value: cursor)] }
        return try await reviewRequest(query.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    private func reviewSnapshotPath(_ selection: ReviewSelection) -> String {
        var query = URLComponents()
        query.queryItems = [.init(name: "date", value: selection.date), .init(name: "lang", value: selection.language)]
        return "/check?" + (query.percentEncodedQuery ?? "")
    }

    public func reviewSnapshot(_ selection: ReviewSelection) async throws -> ReviewSnapshot {
        try await reviewRequest(reviewSnapshotPath(selection))
    }

    public func reviewUpdates(_ selection: ReviewSelection) -> AsyncThrowingStream<ReviewSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (response, body) = try await reviewResponse(reviewSnapshotPath(selection), streaming: true)
                    let decoder = JSONDecoder()
                    let limit = 4 * 1024 * 1024
                    if response.headerFields[.contentType]?.hasPrefix("application/x-ndjson") == true {
                        var buffer = Data()
                        for try await chunk in body {
                            try Task.checkCancellation()
                            buffer.append(contentsOf: chunk)
                            while let newline = buffer.firstIndex(of: 10) {
                                guard buffer.distance(from: buffer.startIndex, to: newline) <= limit else {
                                    throw URLError(.dataLengthExceedsMaximum)
                                }
                                continuation.yield(try decoder.decode(ReviewSnapshot.self, from: Data(buffer[..<newline])))
                                buffer.removeSubrange(...newline)
                            }
                            guard buffer.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
                        }
                        guard buffer.isEmpty else { throw URLError(.cannotParseResponse) }
                    } else {
                        // Older servers return a single JSON snapshot.
                        continuation.yield(try await decoder.decode(ReviewSnapshot.self, from: Data(collecting: body, upTo: limit)))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    public func startReview(_ selection: ReviewSelection) async throws {
        struct Result: Decodable, Sendable { let success: Bool }
        let _: Result = try await reviewRequest("/start", body: JSONEncoder().encode(ReviewSubmission(date: selection.date, lang: selection.language)))
    }
    public func submitReview(_ selection: ReviewSelection, index: Int?, submission: String) async throws {
        struct Result: Decodable, Sendable { let success: Bool }
        let _: Result = try await reviewRequest(index == nil ? "/conversation" : "/translation", body: JSONEncoder().encode(ReviewSubmission(date: selection.date, lang: selection.language, index: index, submission: submission)))
    }
    private func mapped<Value: Encodable, Result: Decodable>(_ value: Value, to: Result.Type) throws -> Result {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            return try APIExpiryDates().decode(value)
        }
        return try decoder.decode(Result.self, from: encoder.encode(value))
    }
    public func accountSettings() async throws -> AccountSettings {
        let version = await localStore?.version(for: "account-settings") ?? 0
        let settings = try mapped(try await client.accountSettings().ok.body.json, to: AccountSettings.self)
        await localStore?.save(settings, for: "account-settings", ifUnchanged: version)
        await localStore?.save(Date(), for: "account-settings-observed-at")
        return settings
    }
    public func setAccountAccent(_ accent: String) async throws {
        guard let value = Operations.accountAccent.Input.Body.jsonPayload.accentPayload(rawValue: accent) else { throw URLError(.badURL) }
        try await MutationRetry.run {
            guard try await client.accountAccent(body: .json(.init(accent: value))).ok.body.json.saved else {
                throw URLError(.badServerResponse)
            }
        }
        await localStore?.confirmAccountAccent(accent)
    }
    /// Saves a vocabulary level. Pass the check's answers after a check; omit them when only the
    /// fine-tuning changed, so the server keeps the answers and date of the check it adjusts.
    public func saveVocabularyLevel(_ level: VocabularyLevel, testVersion: Int, responses: [VocabularyCheck.Response]?) async throws {
        typealias Body = Operations.accountVocabularyLevel.Input.Body.jsonPayload
        guard let language = Body.languagePayload(rawValue: level.language) else { throw URLError(.badURL) }
        let answers = responses?.map {
            Body.responsesPayloadPayload(word: $0.word, real: $0.real, claimed: $0.claimed, verified: $0.verified)
        }
        try await MutationRetry.run {
            _ = try await client.accountVocabularyLevel(body: .json(.init(
                language: language, vocabularySize: level.vocabularySize, adjustment: level.adjustment,
                testVersion: testVersion, responses: answers))).ok.body.json
        }
    }
    /// Queues a level change and sends it. Unsent changes stay in the reading store and go out on
    /// the next `flushVocabularyLevels()`, so a result never waits on the network.
    public func queueVocabularyLevel(_ change: PendingVocabularyLevel) async {
        var outbox = await pendingVocabularyLevels()
        // A fine-tuning change made before its check was sent still carries the check's answers.
        let responses = change.responses ?? outbox[change.level.language]?.responses
        outbox[change.level.language] = PendingVocabularyLevel(level: change.level, testVersion: change.testVersion, responses: responses)
        await localStore?.save(outbox, for: Self.vocabularyOutboxKey)
        await flushVocabularyLevels()
    }
    public func pendingVocabularyLevels() async -> [String: PendingVocabularyLevel] {
        await localStore?.value([String: PendingVocabularyLevel].self, for: Self.vocabularyOutboxKey) ?? [:]
    }
    /// Sends queued level changes. A change is dropped once saved or rejected outright; one that
    /// failed for a recoverable reason stays queued.
    @discardableResult public func flushVocabularyLevels() async -> Bool {
        var sent = false
        for (language, change) in await pendingVocabularyLevels() {
            do {
                try await saveVocabularyLevel(change.level, testVersion: change.testVersion, responses: change.responses)
                sent = true
            } catch {
                if MutationRetry.isRetryable(error) || error is CancellationError { continue }
            }
            var outbox = await pendingVocabularyLevels()
            if outbox[language] == change { outbox[language] = nil; await localStore?.save(outbox, for: Self.vocabularyOutboxKey) }
        }
        return sent
    }
    static let vocabularyOutboxKey = "vocabulary-level-outbox"
    public func accountToken() async throws -> String { try await client.accountToken().ok.body.json.token }
    public func revokeAccountToken() async throws { _ = try await client.accountRevokeToken().ok.body.json }
    public func uploadAccountAvatar(_ data: Data) async throws -> URL {
        let result = try await client.accountAvatar(body: .json(.init(data: data.base64EncodedString(), contentType: .image_sol_jpeg))).ok.body.json
        guard let storedURL = URL(string: result.url) else { throw URLError(.badURL) }
        let url = storedURL.appending(queryItems: [URLQueryItem(name: "v", value: UUID().uuidString)])
        try? await localStore?.saveData(data, for: "image/\(url.absoluteString)")
        return url
    }
    public struct AppleDelivery: Codable, Sendable {
        public let acknowledgedTransactionId: String
        public let plan: String
    }
    public func deliverAppleTransaction(_ signedTransaction: String) async throws -> AppleDelivery {
        try mapped(try await client.appleTransaction(body: .json(.init(signedTransaction: signedTransaction))).ok.body.json, to: AppleDelivery.self)
    }
    public func accountCheckout(plan: String) async throws -> URL {
        guard let selected = Operations.accountCheckout.Input.Body.jsonPayload.planPayload(rawValue: plan) else { throw URLError(.badURL) }
        let result = try await client.accountCheckout(body: .json(.init(plan: selected))).ok.body.json
        guard let url = URL(string: result.url), url.scheme == "https" else { throw URLError(.badURL) }; return url
    }
    public func accountBilling() async throws -> URL {
        let result = try await client.accountBilling().ok.body.json
        guard let url = URL(string: result.url), url.scheme == "https" else { throw URLError(.badURL) }; return url
    }
    public func account() async throws -> Account {
        let account = try mapped(try await client.me().ok.body.json, to: Account.self)
        await localStore?.save(account, for: "account")
        return account
    }
    public func createVocabulary(requestID: String, language: String, fields: VocabularyFields) async throws -> SavedVocabulary {
        guard let language = Operations.createVocabulary.Input.Body.jsonPayload.languagePayload(rawValue: language) else { throw URLError(.badURL) }
        return try await MutationRetry.run {
            try mapped(try await client.createVocabulary(body: .json(.init(requestId: requestID, language: language,
                fields: .init(lemma: fields.lemma, definition: fields.definition,
                    etymology: fields.etymology, cognates: fields.cognates, original: fields.original)))).ok.body.json, to: SavedVocabulary.self)
        }
    }
    public func deleteAccount(requestID: String, receiptToken: String, expectedUserID: String) async throws -> AccountDeletionReceipt {
        try await MutationRetry.run {
            try mapped(try await client.accountDeletion(body: .json(.init(requestId: requestID, receiptToken: receiptToken, expectedUserId: expectedUserID))).ok.body.json, to: AccountDeletionReceipt.self)
        }
    }
    public func accountDeletionStatus(requestID: String) async throws -> AccountDeletionReceipt {
        try mapped(try await client.accountDeletionStatus(path: .init(requestId: requestID)).ok.body.json, to: AccountDeletionReceipt.self)
    }
    public func retryAccountDeletion(requestID: String) async throws -> AccountDeletionReceipt {
        try mapped(try await client.accountDeletionRetry(path: .init(requestId: requestID)).ok.body.json, to: AccountDeletionReceipt.self)
    }
    public func libraries(cursor: String? = nil) async throws -> CatalogPage<CatalogLibrary> {
        try mapped(try await client.libraries(query: .init(cursor: cursor)).ok.body.json, to: CatalogPage<CatalogLibrary>.self)
    }
    public func setLibraryArchived(libraryID: String, archived: Bool) async throws {
        _ = try await MutationRetry.run {
            try await client.libraryArchive(path: .init(libraryId: libraryID), body: .json(.init(archived: archived))).ok.body.json
        }
        await localStore?.setArchived(libraryID: libraryID, archived: archived)
    }
    public func texts(libraryID: String, cursor: String? = nil) async throws -> CatalogPage<CatalogText> {
        try mapped(try await client.texts(path: .init(libraryId: libraryID), query: .init(cursor: cursor)).ok.body.json, to: CatalogPage<CatalogText>.self)
    }
    public func suggestEbookImport(requestID: String, field: String, filename: String, title: String,
                                   author: String, language: String, sample: String) async throws -> String? {
        guard let field = Operations.suggestEbookImport.Input.Body.jsonPayload.fieldPayload(rawValue: field) else { return nil }
        return try await client.suggestEbookImport(body: .json(.init(requestId: requestID, field: field, filename: filename,
            title: title, author: author, language: language, sample: sample))).ok.body.json.value
    }
    public struct ArticlePreview: Codable, Sendable { public let title: String; public let content: String }
    public func extractArticle(libraryID: String, url: String) async throws -> ArticlePreview {
        try mapped(try await client.extractArticle(path: .init(libraryId: libraryID), body: .json(.init(url: url))).ok.body.json, to: ArticlePreview.self)
    }
    public func createBookmark(libraryID: String, url: String, requestID: String = UUID().uuidString, title: String? = nil) async throws -> CatalogText {
        let text = try await MutationRetry.run {
            try mapped(try await client.createBookmark(path: .init(libraryId: libraryID),
                body: .json(.init(url: url, requestId: requestID, title: title))).ok.body.json, to: CatalogText.self)
        }
        await localStore?.upsertText(text)
        return text
    }
    public func allHomePins() async throws -> [HomePin] {
        var result: [HomePin] = []
        var cursor: String?
        repeat {
            let page = try mapped(try await client.homePins(query: .init(cursor: cursor)).ok.body.json, to: CatalogPage<HomePin>.self)
            result.append(contentsOf: page.items)
            cursor = page.nextCursor
        } while cursor != nil
        return result
    }
    public func saveHomePin(_ mutation: HomePinMutation) async throws -> HomePin {
        let destination = try mapped(mutation.destination, to: Operations.saveHomePin.Input.Body.jsonPayload.destinationPayload.self)
        let payload = Operations.saveHomePin.Input.Body.jsonPayload(title: mutation.title, destination: destination,
            faviconURL: mutation.faviconURL, sortOrder: mutation.sortOrder, revision: mutation.revision,
            expectedRevision: mutation.expectedRevision, deleted: mutation.deleted)
        return try mapped(try await client.saveHomePin(path: .init(pinId: mutation.id), body: .json(payload)).ok.body.json, to: HomePin.self)
    }
    public func browserRules() async throws -> [BrowserRule] {
        struct Rules: Decodable { let items: [BrowserRule] }
        return try mapped(try await client.browserRules().ok.body.json, to: Rules.self).items
    }
    public func setBrowserRule(domain: String, libraryID: String?) async throws {
        _ = try await client.browserRule(body: .json(.init(domain: domain, libraryId: libraryID))).ok.body.json
    }
    public func createFolder(name: String, language: String, requestID: String) async throws -> CatalogLibrary {
        guard let language = Operations.createFolder.Input.Body.jsonPayload.languagePayload(rawValue: language) else { throw URLError(.cannotParseResponse) }
        let library = try await MutationRetry.run {
            try mapped(try await client.createFolder(body: .json(.init(name: name, language: language, requestId: requestID))).ok.body.json, to: CatalogLibrary.self)
        }
        await cacheFolder(library)
        return library
    }
    public func renameFolder(libraryID: String, name: String) async throws -> CatalogLibrary {
        let library = try mapped(try await client.renameFolder(path: .init(libraryId: libraryID), body: .json(.init(name: name))).ok.body.json, to: CatalogLibrary.self)
        await cacheFolder(library)
        return library
    }
    private func cacheFolder(_ library: CatalogLibrary) async {
        var libraries = await localStore?.value([CatalogLibrary].self, for: "libraries") ?? []
        if let index = libraries.firstIndex(where: { $0.id == library.id }) { libraries[index] = library }
        else { libraries.append(library) }
        await localStore?.save(libraries, for: "libraries")
    }
    /// Registers a webpage selection for 猫忆查. `components` are the UTF-16 ranges, in `context`, of a
    /// discontinuous English expression that `quote` belongs to, such as "ruled" and "out" in
    /// "They ruled further intervention out"; nil for a literal or contiguous selection.
    public func browserSelection(url: String, quote: String, context: String, offset: Int, bookmarkID: String?, libraryID: String?,
                                 components: [NSRange]? = nil) async throws -> BrowserTarget {
        let parts = components.map { $0.map { Operations.browserSelection.Input.Body.jsonPayload.componentsPayloadPayload(offset: $0.location, length: $0.length) } }
        return try await MutationRetry.run {
            try mapped(try await client.browserSelection(body: .json(.init(quote: quote, context: context, offset: offset,
                url: url, bookmarkId: bookmarkID, libraryId: libraryID, components: parts))).ok.body.json, to: BrowserTarget.self)
        }
    }
    public func browserDefinitions(selectionID: String) -> AsyncThrowingStream<DefinitionEvent, Error> {
        definitionStream {
            try await client.browserDefinitions(body: .json(.init(selectionId: selectionID))).ok.body.application_x_hyphen_ndjson
        }
    }
    public func saveShortcutWord(_ word: String) async throws -> ShortcutWordResult {
        let requestID = UUID().uuidString
        return try await MutationRetry.run {
            try mapped(try await client.saveShortcutWord(body: .json(.init(word: word, requestId: requestID))).ok.body.json, to: ShortcutWordResult.self)
        }
    }
    public func annotateShortcutSelection(jpeg: Data) async throws -> ShortcutWordResult? {
        let response = try await client.annotateShortcutSelection(
            body: .json(.init(image: Base64EncodedData(jpeg), format: .definition))
        ).ok.body.json
        guard let result = response.annotation else { return nil }
        guard let lookup = result.lookup else { throw URLError(.cannotParseResponse) }
        let definition = lookup.annotation
        return ShortcutWordResult(
            language: lookup.language.rawValue,
            annotation: Definition(lemma: definition.lemma, definition: definition.definition,
                                   etymology: definition.etymology, cognates: definition.cognates)
        )
    }
    /// Repeating a `requestID` returns the word it already saved, so an unconfirmed save can be replayed safely.
    public func saveBrowserVocabulary(completionID: String, requestID: String = UUID().uuidString) async throws -> SavedVocabulary {
        try await MutationRetry.run {
            try mapped(try await client.browserVocabulary(body: .json(.init(completionId: completionID, requestId: requestID))).ok.body.json, to: SavedVocabulary.self)
        }
    }
    public func vocabulary(libraryID: String, cursor: String? = nil) async throws -> CatalogPage<SavedWord> {
        try mapped(try await client.vocabularyList(path: .init(libraryId: libraryID), query: .init(cursor: cursor)).ok.body.json, to: CatalogPage<SavedWord>.self)
    }
    public func savedWord(id: String) async throws -> SavedWord {
        let version = await localStore?.version(for: "word/\(id)") ?? 0
        let word = try mapped(try await client.savedWord(path: .init(wordId: id)).ok.body.json, to: SavedWord.self)
        await localStore?.upsertWord(word, ifUnchanged: version)
        return word
    }
    public func editWord(id: String, fields: VocabularyFields) async throws -> SavedWord {
        guard fields.isValid else { throw URLError(.cannotParseResponse) }
        let word = try mapped(try await client.editWord(path: .init(wordId: id), body: .json(.init(
            lemma: fields.lemma, definition: fields.definition, etymology: fields.etymology,
            cognates: fields.cognates, original: fields.original))).ok.body.json, to: SavedWord.self)
        await localStore?.upsertWord(word)
        return word
    }
    public func importArticle(libraryID: String, title: String, content: String, annotate: Bool, onlyComments: Bool, generateTitle: Bool, requestID: String = UUID().uuidString) async throws -> CatalogText {
        let text = try await MutationRetry.run {
            try mapped(try await client.importArticle(path: .init(libraryId: libraryID), body: .json(.init(
                requestId: requestID, title: title, content: content, annotate: annotate, onlyComments: onlyComments, generateTitle: generateTitle))).ok.body.json, to: CatalogText.self)
        }
        await localStore?.upsertText(text)
        return text
    }
    public func uploadEbook(libraryID: String, title: String, filename: String, data: Data, requestID: String = UUID().uuidString) async throws -> CatalogText {
        guard !data.isEmpty, data.count <= EbookFileLimit.subscriberBytes else { throw URLError(.dataLengthExceedsMaximum) }
        let uploadID = try await stageEbook(kind: ._import, targetID: libraryID, title: title, filename: filename, data: data, requestID: requestID)
        let text = try await MutationRetry.run {
            try mapped(try await client.uploadEbook(
                path: .init(libraryId: libraryID),
                query: .init(title: title, filename: filename, requestId: requestID, uploadId: uploadID),
                body: uploadID == nil ? .binary(HTTPBody(data)) : nil
            ).ok.body.json, to: CatalogText.self)
        }
        await localStore?.upsertText(text)
        return text
    }
    public func editableText(id: String) async throws -> EditableText {
        try await MutationRetry.run {
            try mapped(try await client.editableText(path: .init(textId: id)).ok.body.json, to: EditableText.self)
        }
    }
    public func editText(id: String, revision: String, fields: TextEdit) async throws -> CatalogText {
        let text = try await MutationRetry.run {
            do {
                return try mapped(try await client.editText(path: .init(textId: id), body: .json(.init(
                    title: fields.title, topics: fields.topics, emoji: fields.emoji, content: fields.content, revision: revision))).ok.body.json, to: CatalogText.self)
            } catch {
                // Confirm a lost save response without overwriting a concurrent edit.
                if let current = try? await editableText(id: id), TextEdit(current) == fields { return current.text }
                throw error
            }
        }
        await localStore?.applyTextEdit(text, content: fields.content)
        return text
    }
    public func removeText(_ text: CatalogText) async throws {
        try await MutationRetry.run {
            _ = try await client.removeText(path: .init(textId: text.id), body: .json(.init(libraryId: text.libraryId))).ok
        }
        await localStore?.deleteText(text)
        try? await notesStore?.revokeSources(textID: text.id)
    }
    public func removeWord(_ word: SavedWord) async throws {
        try await MutationRetry.run {
            _ = try await client.removeWord(path: .init(wordId: word.id), body: .json(.init(libraryId: word.libraryId))).ok
        }
        await localStore?.deleteWord(id: word.id, libraryID: word.libraryId)
    }
    public func replaceEbook(id: String, filename: String, data: Data, requestID: String = UUID().uuidString, requestedAt: Date = .now) async throws -> CatalogText {
        guard !data.isEmpty, data.count <= EbookFileLimit.subscriberBytes else { throw URLError(.dataLengthExceedsMaximum) }
        let uploadID = try await stageEbook(kind: .replace, targetID: id, title: nil, filename: filename, data: data, requestID: requestID, requestedAt: requestedAt)
        let text = try await MutationRetry.run {
            try mapped(try await client.replaceEbook(
                path: .init(textId: id),
                query: .init(filename: filename, uploadId: uploadID),
                body: uploadID == nil ? .binary(HTTPBody(data)) : nil
            ).ok.body.json, to: CatalogText.self)
        }
        await localStore?.removeText(id)
        await localStore?.upsertText(text)
        return text
    }
    /// Replaces a PDF with a revision made on this device. The uploaded bytes are cached under the
    /// new version, so the reader can switch to it without downloading the same file again. The
    /// returned book opens at `location`, or the server's position without one. It is nil when the
    /// replacement succeeded but its new descriptor could not be read.
    public func replacePDF(textID: String, data: Data, location: String?, requestID: String = UUID().uuidString) async throws -> (text: CatalogText, book: LocalEbook?) {
        let text = try await replaceEbook(id: textID, filename: "\(textID).pdf", data: data, requestID: requestID)
        let version = await localStore?.version(for: "book/\(textID)") ?? 0
        guard let descriptor = try? await MutationRetry.run(operation: { try await self.ebook(textID: textID) }),
              descriptor.format == "pdf" else { return (text, nil) }
        await localStore?.save(descriptor, for: "ebook/\(textID)")
        try? await localStore?.saveBook(data, source: Self.bookSource(descriptor.url), textID: textID, ifUnchanged: version)
        return (text, LocalEbook(descriptor: descriptor, data: data, location: location ?? descriptor.location))
    }
    private func stageEbook(kind:Operations.prepareEbookUpload.Input.Body.jsonPayload.kindPayload, targetID: String, title: String?, filename: String, data: Data, requestID: String, requestedAt: Date? = nil) async throws -> String? {
        guard data.count > EbookFileLimit.standardBytes else { return nil }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let grant = try await MutationRetry.run {
            try await client.prepareEbookUpload(body: .json(.init(kind: kind, targetId: targetID, title: title,
                filename: filename, requestId: requestID, size: data.count, sha256: digest,
                requestedAt: requestedAt.map { Int($0.timeIntervalSince1970 * 1000) }))).ok.body.json
        }
        if let upload = grant.upload {
            guard let endpoint = URL(string: upload.url) else { throw URLError(.unsupportedURL) }
            try await EbookResumableUpload(endpoint: endpoint, token: upload.token, publicKey: upload.publicKey, bucket: upload.bucket, path: upload.path)
                .upload(data, filename: filename)
        }
        return grant.id
    }
    public func removeEbook(id: String) async throws -> CatalogText {
        let text = try await MutationRetry.run {
            try mapped(try await client.removeEbook(path: .init(textId: id)).ok.body.json, to: CatalogText.self)
        }
        try? await notesStore?.revokeSources(textID: id)
        await localStore?.removeText(id)
        await localStore?.upsertText(text)
        return text
    }
    public func documentDetails(textID: String) async throws -> RemoteDocument {
        let version = await localStore?.version(for: "document/\(textID)") ?? 0
        let payload = try await client.document(path: .init(textId: textID)).ok.body.json
        let result = try mapped(payload, to: RemoteDocument.self)
        try result.document?.validate()
        await localStore?.saveDocument(result, ifUnchanged: version)
        return result
    }
    public func document(textID: String) async throws -> ReadingDocument {
        guard let document = try await documentDetails(textID: textID).document else { throw URLError(.unsupportedURL) }
        return document
    }
    public func generateArticleAudio(textID: String, revision: String) async throws -> String {
        let original = await cachedDocument(textID: textID)?.document
        let id = try await MutationRetry.run {
            try await client.generateArticleAudio(path: .init(textId: textID), body: .json(.init(revision: revision))).ok.body.json.audioId
        }
        await localStore?.recordArticleAudio(id, textID: textID, revision: revision,
                                            original: original?.revision == revision ? original : nil)
        return id
    }
    public func audio(textID: String, audioID: String) async throws -> AudioDescriptor {
        try mapped(try await client.audio(path: .init(textId: textID, audioId: audioID)).ok.body.json, to: AudioDescriptor.self)
    }
    public func generatePDFOutline(textID: String, sourceVersion: String, pages: [String], requestID: UUID) async throws -> [PDFOutlineEntry] {
        let result = try await MutationRetry.run {
            try await client.generatePDFOutline(path: .init(textId: textID), body: .json(.init(requestId: requestID.uuidString, sourceVersion: sourceVersion, pages: pages))).ok.body.json
        }
        return try mapped(result.entries, to: [PDFOutlineEntry].self)
    }
    public func savePDFOutline(textID: String, sourceVersion: String, baseRevision: String?, generationID: UUID?, requestID: UUID, data: Data) async throws -> SavedPDFOutline {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let result = try await MutationRetry.run {
            try await client.savePDFOutline(path: .init(textId: textID), body: .json(.init(requestId: requestID.uuidString, sourceVersion: sourceVersion, baseRevision: baseRevision, generationId: generationID?.uuidString, pdfDigest: digest))).ok.body.json
        }
        guard let publishedURL = URL(string: result.url) else { throw URLError(.badServerResponse) }
        let published: Data
        if generationID == nil { published = data }
        else { published = try await MutationRetry.run { try await LocalAssetDownloads.shared.load(publishedURL, limit: 80 * 1024 * 1024) } }
        // Cache the exact published file under its new URL while retaining the PDF note source identity.
        if let previous = await localStore?.value(EbookDescriptor.self, for: "ebook/\(textID)"), let url = URL(string: result.url) {
            let descriptor = EbookDescriptor(text: previous.text, library: previous.library, url: url, format: previous.format,
                expiresAt: Date().addingTimeInterval(3600), location: previous.location, bookmarks: previous.bookmarks,
                outlineRevision: result.revision, sourceVersion: sourceVersion)
            await localStore?.save(descriptor, for: "ebook/\(textID)")
            let version = await localStore?.version(for: "book/\(textID)") ?? 0
            try? await localStore?.saveBook(published, source: Self.bookSource(url), textID: textID, ifUnchanged: version)
            try? await notesStore?.retain(LocalEbook(descriptor: descriptor, data: published, location: descriptor.location))
        }
        return SavedPDFOutline(data: published, revision: result.revision)
    }
    public func ebook(textID: String) async throws -> EbookDescriptor {
        let version = await localStore?.version(for: "ebook/\(textID)") ?? 0
        let remote = try await remoteEbook(textID: textID)
        return await localStore?.integrateHighlights(remote, textID: textID, baseline: version) ?? remote
    }
    public func remoteEbook(textID: String) async throws -> EbookDescriptor {
        try mapped(try await client.ebook(path: .init(textId: textID)).ok.body.json, to: EbookDescriptor.self)
    }
    public func editHighlight(textID: String, bookmark: EbookBookmark, removed: Bool = false) async {
        await localStore?.editHighlight(textID: textID, bookmark: bookmark, removed: removed)
        try? await synchronizeHighlights()
    }
    public func synchronizeHighlights() async throws { try await localStore?.syncHighlights(client: self) }
    func saveRemoteHighlight(textID: String, bookmark: EbookBookmark, remoteID: Int?) async throws -> EbookBookmark {
        try mapped(try await client.ebookBookmark(path: .init(textId: textID), body: .json(.init(quote: bookmark.quote, chapter: bookmark.chapter, location: bookmark.location, color: bookmark.color, bookmarkId: remoteID))).ok.body.json, to: EbookBookmark.self)
    }
    func deleteRemoteHighlight(textID: String, bookmarkID: Int) async throws {
        _ = try await client.removeEbookBookmark(path: .init(textId: textID), body: .json(.init(bookmarkId: bookmarkID))).ok
    }
    public func saveEbookPosition(textID: String, location: String) async throws {
        try await saveRemoteEbookPosition(textID: textID, location: location)
        await localStore?.updateEbookLocation(textID: textID, location: location)
    }
    func saveRemoteEbookPosition(textID: String, location: String) async throws {
        _ = try await client.ebookPosition(path: .init(textId: textID), body: .json(.init(location: location))).ok
    }
    /// Keeps the position on this device until `synchronizeEbookPosition` confirms it with the server.
    public func recordEbookPosition(textID: String, url: URL, location: String) async {
        await localStore?.recordEbookPosition(textID: textID, source: Self.bookSource(url), location: location)
    }
    public func synchronizeEbookPosition(textID: String) async throws {
        try await localStore?.syncEbookPosition(textID: textID, client: self)
    }
    public func recordPDFReadingSpot(textID: String, url: URL, spot: PDFReadingSpot) async {
        await localStore?.recordReadingSpot(textID: textID, source: Self.bookSource(url), spot: spot)
    }
    /// The spot last read on `page` of this edition, if this device remembers one.
    public func pdfReadingSpot(textID: String, url: URL, page: Int) async -> PDFReadingSpot? {
        guard let spot = await localStore?.readingSpot(textID: textID, source: Self.bookSource(url)), spot.page == page else { return nil }
        return spot
    }
    public func pdfNotes(textID: String, pdfVersion: String, after: Int? = nil) async throws -> PDFNotePage {
        try mapped(try await client.pdfNotes(path: .init(textId: textID), query: .init(pdfVersion: pdfVersion, after: after)).ok.body.json, to: PDFNotePage.self)
    }
    public func savePDFNote(_ upload: PDFNoteUpload) async throws -> PDFPageDrawing {
        let note = upload.note
        return try mapped(try await client.savePDFNote(path: .init(textId: upload.key.document.textID), body: .json(.init(
            pageIndex: note.pageIndex, drawingBase64: note.drawing.base64EncodedString(),
            canvasWidth: note.canvasWidth, canvasHeight: note.canvasHeight, formatVersion: note.formatVersion,
            revision: note.revision.uuidString.lowercased(), pdfVersion: upload.key.document.pdfVersion,
            baseRevision: upload.baseRevision?.uuidString.lowercased()
        ))).ok.body.json, to: PDFPageDrawing.self)
    }
    public func saveEbookBookmark(textID: String, quote: String, chapter: String?, location: String?, color: EbookHighlightColor = .sage, bookmarkID: Int? = nil) async throws -> EbookBookmark {
        let bookmark = try mapped(try await client.ebookBookmark(path: .init(textId: textID), body: .json(.init(quote: quote, chapter: chapter, location: location, color: color, bookmarkId: bookmarkID))).ok.body.json, to: EbookBookmark.self)
        await localStore?.saveEbookBookmark(textID: textID, bookmark: bookmark)
        // Refresh authoritative private bookmark metadata after a confirmed save.
        _ = try? await ebook(textID: textID)
        return bookmark
    }
    public func removeEbookBookmark(textID: String, bookmarkID: Int) async throws {
        _ = try await client.removeEbookBookmark(path: .init(textId: textID), body: .json(.init(bookmarkId: bookmarkID))).ok
        await localStore?.removeEbookBookmark(textID: textID, bookmarkID: bookmarkID)
    }
    public func ebookDefinitions(textID: String, quote: String, context: String, offset: Int) -> AsyncThrowingStream<DefinitionEvent, Error> {
        definitionStream {
            try await client.ebookDefinitions(path: .init(textId: textID), body: .json(.init(quote: quote, context: context, offset: offset))).ok.body.application_x_hyphen_ndjson
        }
    }
    public func saveEbookVocabulary(textID: String, completionID: String, requestID: String = UUID().uuidString) async throws -> SavedVocabulary {
        try await MutationRetry.run {
            try mapped(try await client.ebookVocabulary(path: .init(textId: textID), body: .json(.init(completionId: completionID, requestId: requestID))).ok.body.json, to: SavedVocabulary.self)
        }
    }
    private func ebookAnnotationCacheKey(textID: String, version: String, unit: EbookAnnotationUnit) -> String {
        "ebook-annotations-v2/\(textID)/\(version)/\(unit.id)"
    }
    public func ebookPreannotationEnabled() async -> Bool {
        await localStore?.value(Bool.self, for: "ebook-annotation-enabled") ?? true
    }
    public func setEbookPreannotationEnabled(_ value: Bool) async {
        await localStore?.save(value, for: "ebook-annotation-enabled")
    }
    public func cachedEbookAnnotations(textID: String, version: String, unit: EbookAnnotationUnit) async -> EbookAnnotationPage? {
        await localStore?.value(EbookAnnotationPage.self, for: ebookAnnotationCacheKey(textID: textID, version: version, unit: unit))
    }
    public func ebookAnnotations(textID: String, version: String, unit: EbookAnnotationUnit) -> AsyncThrowingStream<EbookAnnotationEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let key = ebookAnnotationCacheKey(textID: textID, version: version, unit: unit)
                var page = await cachedEbookAnnotations(textID: textID, version: version, unit: unit)
                do {
                    let body = try await client.ebookAnnotations(path: .init(textId: textID), body: .json(.init(sourceVersion: version, location: unit.location, text: unit.text))).ok.body.application_x_hyphen_ndjson
                    var frames = EbookAnnotationFrames()
                    for try await bytes in body {
                        try Task.checkCancellation()
                        for event in try frames.append(Data(bytes)) {
                            switch event {
                            case .annotation(let id, let annotation):
                                let source = unit.text as NSString
                                guard annotation.start <= source.length, annotation.length <= source.length - annotation.start,
                                      source.substring(with: NSRange(location: annotation.start, length: annotation.length)) == annotation.quote else { throw URLError(.cannotParseResponse) }
                                if page?.unitId != id { page = EbookAnnotationPage(unitId: id) }
                                if page?.annotations.contains(where: { $0.id == annotation.id }) != true { page?.annotations.append(annotation) }
                            case .complete(let id):
                                if page?.unitId != id { page = EbookAnnotationPage(unitId: id) }
                                page?.complete = true
                            case .failed: break
                            }
                            if let page { await localStore?.save(page, for: key) }
                            continuation.yield(event)
                        }
                    }
                    try frames.finish()
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    public func saveEbookAnnotation(textID: String, unitID: String, annotationID: String, requestID: String = UUID().uuidString) async throws -> SavedVocabulary {
        try await MutationRetry.run {
            try mapped(try await client.ebookAnnotationVocabulary(path: .init(textId: textID), body: .json(.init(unitId: unitID, annotationId: annotationID, requestId: requestID))).ok.body.json, to: SavedVocabulary.self)
        }
    }
    public func definitions(selection: ReadingSelection) -> AsyncThrowingStream<DefinitionEvent, Error> {
        definitionStream {
            try await client.definitions(path: .init(textId: selection.textID.rawValue),
                body: .json(.init(revision: selection.revision, blockId: selection.blockID,
                    range: .init(location: selection.range.location, length: selection.range.length)))).ok.body.application_x_hyphen_ndjson
        }
    }
    public func elaborateDefinition(completionID: String, browser: Bool, requestID: String) -> AsyncThrowingStream<DefinitionEvent, Error> {
        definitionStream {
            try await client.elaborateDefinition(body: .json(.init(completionId: completionID,
                requestId: requestID, source: browser ? .browser : .text))).ok.body.application_x_hyphen_ndjson
        }
    }

    private func definitionStream(body: @escaping @Sendable () async throws -> HTTPBody) -> AsyncThrowingStream<DefinitionEvent, Error> {
        DefinitionStreaming.events(body: body)
    }
    @discardableResult public func save(selection: ReadingSelection, completionID: String?, requestID: String = UUID().uuidString) async throws -> SavedVocabulary {
        try await MutationRetry.run {
            let result = try await client.vocabulary(path: .init(textId: selection.textID.rawValue), body: .json(.init(
                occurrence: .init(textId: selection.textID.rawValue, revision: selection.revision, blockId: selection.blockID,
                    range: .init(location: selection.range.location, length: selection.range.length)), completionId: completionID, requestId: requestID))).ok.body.json
            return try mapped(result, to: SavedVocabulary.self)
        }
    }

    public static func isAccessFailure(_ error: any Error) -> Bool {
        guard let failure = cause(of: error) as? MobileFailure else { return false }
        return ["inaccessible", "unauthenticated"].contains(failure.error.code)
    }
    public static func isConnectionFailure(_ error: any Error) -> Bool {
        guard let error = cause(of: error) as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed].contains(error.code)
    }
    public func cachedDocument(textID: String) async -> RemoteDocument? {
        guard let details = await localStore?.value(RemoteDocument.self, for: "document/\(textID)"),
              (try? details.document?.validate()) != nil || details.document == nil else { return nil }
        return details
    }
    public func cachedLibraries() async -> [CatalogLibrary]? {
        guard await localStore?.value(Bool.self, for: "complete/libraries") == true else { return nil }
        return await localStore?.value([CatalogLibrary].self, for: "libraries")
    }
    public func cachedTexts(libraryID: String) async -> [CatalogText]? {
        guard await localStore?.value(Bool.self, for: "complete/texts/\(libraryID)") == true else { return nil }
        return await localStore?.value([CatalogText].self, for: "texts/\(libraryID)")
    }
    public func allLibraries() async throws -> [CatalogLibrary] {
        let version = await localStore?.version(for: "libraries")
        let items = try await collectPages { try await libraries(cursor: $0) }
        let result = await localStore?.reconcileLibraries(items, ifUnchanged: version) ?? items
        try await notesStore?.reconcileSources(libraryIDs: Set(result.map(\.id)))
        return result
    }
    public func allTexts(libraryID: String) async throws -> [CatalogText] {
        let version = await localStore?.version(for: "texts/\(libraryID)")
        let items = try await collectPages { try await texts(libraryID: libraryID, cursor: $0) }
        let result = await localStore?.reconcileTexts(items, libraryID: libraryID, ifUnchanged: version) ?? items
        try await notesStore?.reconcileSources(libraryID: libraryID, textIDs: Set(result.map(\.id)))
        return result
    }
    public func allVocabulary(libraryID: String) async throws -> [SavedWord] {
        let version = await localStore?.version(for: "words/\(libraryID)") ?? 0
        let items = try await collectPages { try await vocabulary(libraryID: libraryID, cursor: $0) }
        await localStore?.save(items, for: "words/\(libraryID)", ifUnchanged: version)
        return items
    }
    private func collectPages<Item: Codable & Identifiable & Sendable>(_ fetch: (String?) async throws -> CatalogPage<Item>) async throws -> [Item] where Item.ID: Sendable {
        var items: [Item] = [], cursor: String?, seen = Set<String>(), ids = Set<Item.ID>()
        repeat {
            let page = try await fetch(cursor)
            try Task.checkCancellation()
            items.append(contentsOf: page.items.filter { ids.insert($0.id).inserted })
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { throw URLError(.badServerResponse) }
        } while cursor != nil
        return items
    }
    static func bookSource(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let version = components?.queryItems?.filter { $0.name == "v" }
        components?.queryItems = version
        if components?.queryItems?.isEmpty == true { components?.query = nil }
        components?.fragment = nil
        return components?.string ?? url.absoluteString
    }
    public func cachedEbook(textID: String) async -> LocalEbook? {
        guard let descriptor = await localStore?.value(EbookDescriptor.self, for: "ebook/\(textID)"),
              let data = await localStore?.data(for: "book/\(textID)"),
              await localStore?.value(String.self, for: "book-source/\(textID)") == Self.bookSource(descriptor.url) else {
            guard let retained = try? await notesStore?.retainedBook(textID: textID) else { return nil }
            return await withPendingLocation(retained, textID: textID)
        }
        return await localEbook(descriptor: descriptor, data: data, textID: textID)
    }
    public func downloadEbook(textID: String) async throws -> LocalEbook {
        let version = await localStore?.version(for: "book/\(textID)") ?? 0
        let descriptor = try await ebook(textID: textID)
        guard await localStore?.version(for: "book/\(textID)") ?? 0 == version else { throw CancellationError() }
        if let data = await localStore?.data(for: "book/\(textID)"),
           await localStore?.value(String.self, for: "book-source/\(textID)") == Self.bookSource(descriptor.url) {
            return await localEbook(descriptor: descriptor, data: data, textID: textID)
        }
        if let retained = try? await notesStore?.retainedBook(textID: textID),
           retained.descriptor.pdfSourceVersion == descriptor.pdfSourceVersion,
           retained.descriptor.outlineRevision == descriptor.outlineRevision {
            return await localEbook(descriptor: descriptor, data: retained.data, textID: textID)
        }
        let data = try await LocalAssetDownloads.shared.load(descriptor.url, limit: 80 * 1024 * 1024)
        try Task.checkCancellation()
        guard await localStore?.version(for: "book/\(textID)") ?? 0 == version else { throw CancellationError() }
        try await localStore?.saveBook(data, source: Self.bookSource(descriptor.url), textID: textID, ifUnchanged: version)
        return await localEbook(descriptor: descriptor, data: data, textID: textID)
    }
    private func localEbook(descriptor: EbookDescriptor, data: Data, textID: String) async -> LocalEbook {
        let location = if let localStore { await localStore.ebookLocation(descriptor, textID: textID) } else { descriptor.location }
        return LocalEbook(descriptor: descriptor, data: data, location: location)
    }
    /// A book kept with its notes carries the position from when it was kept; one recorded since wins.
    private func withPendingLocation(_ book: LocalEbook, textID: String) async -> LocalEbook {
        guard let pending = await localStore?.lastEbookLocation(textID: textID, source: Self.bookSource(book.descriptor.url)) else { return book }
        return LocalEbook(descriptor: book.descriptor, data: book.data, location: pending)
    }
}

extension MobileClient: PDFNotesRemote {}

/// Where on a PDF page the reader was: the point in the middle of the view, in
/// fractions of the page from its top-left corner. It stays on this device; the
/// server keeps the page number.
public struct PDFReadingSpot: Codable, Sendable, Equatable {
    public let page: Int
    public let x: Double
    public let y: Double
    public init(page: Int, x: Double, y: Double) { self.page = page; self.x = x; self.y = y }
}

public struct LocalEbook: Sendable {
    public let descriptor: EbookDescriptor
    public let data: Data
    public let location: String?
}

public actor LocalAssetDownloads {
    public static let shared = LocalAssetDownloads()
    private var requests: [URL: Task<Data, Error>] = [:]
    public func load(_ url: URL, limit: Int) async throws -> Data {
        guard url.scheme == "https" || url.scheme == "http" && url.host == "localhost" else { throw URLError(.unsupportedURL) }
        if let task = requests[url] {
            let data = try await task.value
            guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
            return data
        }
        let task = Task {
            var request = URLRequest(url: url); request.timeoutInterval = 30
            let (file, response) = try await URLSession.shared.download(for: request)
            defer { try? FileManager.default.removeItem(at: file) }
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max) <= limit else { throw URLError(.badServerResponse) }
            return try Data(contentsOf: file)
        }
        requests[url] = task
        defer { requests[url] = nil }
        return try await task.value
    }

}
