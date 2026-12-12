import Foundation
import Observation
import LeximoryCore

enum DefinitionSource {
    case article(ReadingSelection)
    case ebook(textID: String, quote: String, context: String, offset: Int)
    case ebookAnnotation(textID: String, unitID: String, annotation: EbookAnnotation)
    case browser(quote: String, target: BrowserTarget)
    case webpage(id: UUID, selection: BrowserSelection, bookmarkID: String?, libraryID: String?)
    var text: String {
        switch self { case .article(let selection): selection.text; case .ebook(_, let quote, _, _): quote; case .ebookAnnotation(_, _, let annotation): annotation.quote; case .browser(let quote, _): quote; case .webpage(_, let selection, _, _): selection.quote }
    }
    var id: String {
        switch self { case .article(let selection): selection.id; case .ebook(let id, let quote, let context, let offset): id + quote + context + String(offset); case .ebookAnnotation(_, _, let annotation): annotation.id; case .browser(_, let target): target.selectionId; case .webpage(let id, _, _, _): id.uuidString }
    }
    func stream(client: MobileClient) async throws -> (events: AsyncThrowingStream<DefinitionEvent, Error>, target: BrowserTarget?) {
        switch self {
        case .article(let selection): return (client.definitions(selection: selection), nil)
        case .ebook(let id, let quote, let context, let offset): return (client.ebookDefinitions(textID: id, quote: quote, context: context, offset: offset), nil)
        case .ebookAnnotation: throw URLError(.unsupportedURL)
        case .browser(_, let target): return (client.browserDefinitions(selectionID: target.selectionId), target)
        case .webpage(_, let selection, let bookmarkID, let libraryID):
            let target = try await client.browserSelection(url: selection.url, quote: selection.quote, context: selection.context,
                offset: selection.offset, bookmarkID: bookmarkID, libraryID: libraryID)
            try Task.checkCancellation()
            return (client.browserDefinitions(selectionID: target.selectionId), target)
        }
    }
    func save(client: MobileClient, completionID: String?, requestID: String) async throws -> SavedVocabulary {
        switch self {
        case .article(let selection): return try await client.save(selection: selection, completionID: completionID, requestID: requestID)
        case .ebook(let id, _, _, _):
            guard let completionID else { throw URLError(.badServerResponse) }
            return try await client.saveEbookVocabulary(textID: id, completionID: completionID, requestID: requestID)
        case .ebookAnnotation(let id, let unitID, let annotation):
            return try await client.saveEbookAnnotation(textID: id, unitID: unitID, annotationID: annotation.id, requestID: requestID)
        case .browser, .webpage:
            guard let completionID else { throw URLError(.badServerResponse) }
            return try await client.saveBrowserVocabulary(completionID: completionID, requestID: requestID)
        }
    }
}

@MainActor @Observable final class DefinitionModel {
    enum State {
        case generating(Definition)
        case ready(Definition, completionID: String?)
        case failed(String, preview: Definition?)
    }
    enum ElaborationState {
        case idle
        case streaming(String)
        case ready(String)
        case failed(String, preview: String)
        var text: String {
            switch self {
            case .idle: ""
            case .streaming(let text), .ready(let text): text
            case .failed(_, let preview): preview
            }
        }
        var isStreaming: Bool { if case .streaming = self { true } else { false } }
    }
    private(set) var elaboration: ElaborationState = .idle
    private(set) var elaborationQuotaExhausted = false
    @ObservationIgnored private var elaborationTask: Task<Void, Never>?
    private var elaborationRequestID = UUID().uuidString
    var completionID: String? { if case .ready(_, let id) = state { id } else { nil } }

    @discardableResult func elaborate(stream: @escaping @MainActor () -> AsyncThrowingStream<DefinitionEvent, Error>) -> Task<Void, Never>? {
        guard elaborationTask == nil, isReady else { return nil }
        if case .ready = elaboration { return nil }
        let retained = elaboration.text
        elaborationQuotaExhausted = false
        elaboration = .streaming(retained)
        let task = Task {
            defer { elaborationTask = nil }
            var buffer = ""
            var recovering = !retained.isEmpty
            do {
                for try await event in stream() {
                    try Task.checkCancellation()
                    switch event {
                    case .started:
                        recovering = !elaboration.text.isEmpty
                        buffer = ""
                    case .delta(_, let text):
                        buffer += text
                        if !recovering { elaboration = .streaming(buffer) }
                    case .completed(_, let result):
                        elaboration = .ready(result.definition)
                        return
                    case .failed(_, let error): throw DefinitionFailure(message: error.message)
                    }
                }
                throw URLError(.cannotParseResponse)
            } catch {
                guard !Task.isCancelled else { return }
                let cause = MobileClient.cause(of: error)
                elaborationQuotaExhausted = (cause as? MobileFailure)?.error.code == "quota_exceeded"
                elaboration = .failed((cause as? MobileFailure)?.error.message ?? (error as? DefinitionFailure)?.message
                    ?? "暂时未能获取更多信息。", preview: elaboration.text)
            }
        }
        elaborationTask = task
        return task
    }
    func elaborate(client: MobileClient, source: DefinitionSource) {
        guard let completionID else { return }
        let browser: Bool
        switch source { case .browser, .webpage: browser = true; case .article, .ebook, .ebookAnnotation: browser = false }
        elaborate { client.elaborateDefinition(completionID: completionID, browser: browser, requestID: self.elaborationRequestID) }
    }
    enum SaveState: Equatable { case idle, queued, saving, saved }
    /// Pauses before replaying a save whose result never arrived. The spinner stays up meanwhile.
    static let saveRecoveryDelays: [Duration] = [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(30)]
    /// One identity for this definition's vocabulary save. The server keeps one word per request ID,
    /// so replaying an unconfirmed save, automatically or by tapping again, never creates a duplicate.
    let saveRequestID = UUID().uuidString
    private let saveRecoveryDelays: [Duration]
    private(set) var state: State
    private(set) var browserTarget: BrowserTarget?
    private(set) var savedWord: SavedVocabulary?
    private(set) var editor: VocabularyEditModel?
    private(set) var saveError: String?
    private(set) var saveState: SaveState = .idle
    private(set) var quotaExhausted = false
    @ObservationIgnored private var saveRequest: Task<SavedVocabulary, Error>?
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var queuedSave: SaveOperation?
    typealias SaveOperation = @MainActor (_ completionID: String?, _ requestID: String) async throws -> SavedVocabulary
    private var creationDefinition: Definition?
    var visibleDefinition: Definition? {
        switch state {
        case .generating(let preview): preview.definition.isEmpty ? nil : preview
        case .ready(let definition, _): definition
        case .failed(_, let preview): preview
        }
    }
    var isReady: Bool { if case .ready = state { true } else { false } }
    var isGenerating: Bool { if case .generating = state { true } else { false } }
    init(embedded: Definition?, saveRecoveryDelays: [Duration] = DefinitionModel.saveRecoveryDelays) {
        state = embedded.map { .ready($0, completionID: nil) } ?? .generating(Definition(lemma: "", definition: ""))
        self.saveRecoveryDelays = saveRecoveryDelays
    }
    func offline() { state = .failed("离线时可以查看已保存的释义。语境查词需要联网。", preview: visibleDefinition) }
    @discardableResult func startGeneration(client: MobileClient, source: DefinitionSource) -> Task<Void, Never>? {
        startGeneration { try await source.stream(client: client) }
    }
    @discardableResult func startGeneration(stream: @escaping @MainActor () async throws -> (events: AsyncThrowingStream<DefinitionEvent, Error>, target: BrowserTarget?)) -> Task<Void, Never>? {
        guard generationTask == nil, !isReady else { return nil }
        let task = Task {
            await generate(stream: stream)
            generationTask = nil
        }
        generationTask = task
        return task
    }
    func dismiss() {
        elaborationTask?.cancel()
        // An explicit save outlives the tray. An ordinary lookup does not.
        if saveState != .queued && saveState != .saving { generationTask?.cancel() }
    }
    func generate(stream: @MainActor () async throws -> (events: AsyncThrowingStream<DefinitionEvent, Error>, target: BrowserTarget?)) async {
        if case .ready = state { return }
        let retained = visibleDefinition
        quotaExhausted = false
        state = .generating(retained ?? Definition(lemma: "", definition: ""))
        let buffer = DefinitionPreviewBuffer { [weak self] preview in self?.state = .generating(preview) }
        defer { buffer.cancel() }
        var started = false
        var recovering = retained != nil
        do {
            try Task.checkCancellation()
            let stream = try await stream()
            browserTarget = stream.target
            for try await event in stream.events {
                try Task.checkCancellation()
                switch event {
                case .started:
                    // A retry can produce different wording. Retain the visible response
                    // until its replacement completes instead of replaying its opening.
                    if started { recovering = visibleDefinition != nil }
                    started = true
                    buffer.restart(retaining: recovering)
                case .delta(_, let text):
                    buffer.append(text)
                case .completed(let id, let definition):
                    buffer.cancel()
                    state = .ready(definition, completionID: id)
                    if let operation = queuedSave {
                        queuedSave = nil
                        saveState = .idle
                        save(operation: operation)
                    }
                    return
                case .failed(_, let error): throw DefinitionFailure(message: error.message)
                }
            }
            try Task.checkCancellation()
            throw URLError(.cannotParseResponse)
        } catch {
            guard !Task.isCancelled else { return }
            quotaExhausted = (MobileClient.cause(of: error) as? MobileFailure)?.error.code == "quota_exceeded"
            buffer.flush()
            state = .failed((MobileClient.cause(of: error) as? MobileFailure)?.error.message ?? (error as? DefinitionFailure)?.message ?? "释义未能完成，请关闭后重试。", preview: visibleDefinition)
            if saveState == .queued {
                queuedSave = nil
                saveState = .idle
                saveError = "词汇尚未收藏，请在释义完成后重试。"
            }
        }
    }
    func requestSave(client: MobileClient, source: DefinitionSource) {
        requestSave { completionID, requestID in
            let receipt = try await source.save(client: client, completionID: completionID, requestID: requestID)
            SavedWordsWidgetSync.schedule(client: client)
            return receipt
        }
    }
    func requestSave(operation: @escaping SaveOperation) {
        guard saveState == .idle else { return }
        if isGenerating, visibleDefinition != nil {
            saveError = nil
            queuedSave = operation
            saveState = .queued
        } else { save(operation: operation) }
    }
    @discardableResult func save(operation: @escaping SaveOperation) -> Task<Void, Never>? {
        guard case .ready(let definition, let completionID) = state, case .idle = saveState else { return nil }
        let original = creationDefinition ?? definition
        creationDefinition = original
        if editor == nil { editor = VocabularyEditModel(fields: VocabularyFields(original: original.lemma, definition: original)) }
        saveError = nil
        saveState = .saving
        let requestID = saveRequestID
        let delays = saveRecoveryDelays
        let request = Task<SavedVocabulary, Error> {
            var attempt = 0
            while true {
                do { return try await operation(completionID, requestID) }
                catch {
                    // An unconfirmed save may have landed. Replaying its request ID returns that word instead of adding another.
                    guard Self.isUnconfirmed(error), attempt < delays.count else { throw error }
                    try await Task.sleep(for: delays[attempt])
                    attempt += 1
                }
            }
        }
        saveRequest = request
        return Task {
            do {
                let receipt = try await request.value
                savedWord = receipt
                editor?.resolve(word: SavedWord(id: receipt.id, libraryId: receipt.libraryId,
                    fields: VocabularyFields(original: original.lemma, definition: original)))
                saveState = .saved
            } catch {
                // Recovery is exhausted. Saving stays available and reuses the same request ID.
                saveState = .idle
                if let failure = MobileClient.cause(of: error) as? MobileFailure, !failure.error.retryable {
                    saveError = failure.error.message
                } else {
                    saveError = "收藏未能完成，请重试。"
                }
            }
        }
    }
    @discardableResult func submitEdit(client: MobileClient) -> Task<Void, Never>? {
        submitEdit(persist: { receipt, fields in try await client.editWord(id: receipt.id, fields: fields) },
            reload: { receipt in try await client.savedWord(id: receipt.id) })
    }
    @discardableResult func submitEdit(
        persist: @escaping @MainActor (SavedVocabulary, VocabularyFields) async throws -> SavedWord,
        reload: @escaping @MainActor (SavedVocabulary) async throws -> SavedWord
    ) -> Task<Void, Never>? {
        guard let editor, let request = saveRequest else { return nil }
        return editor.submit(persist: { fields in
            let receipt = try await Self.confirmedReceipt(request)
            return try await persist(receipt, fields)
        }, reload: {
            let receipt = try await Self.confirmedReceipt(request)
            return try await reload(receipt)
        }, changed: { [weak self] fields in
            guard let self, case .ready(_, let completionID) = self.state else { return }
            self.state = .ready(fields.note, completionID: completionID)
        })
    }
    private static func isUnconfirmed(_ error: any Error) -> Bool {
        let cause = MobileClient.cause(of: error)
        if cause is CancellationError { return false }
        if let failure = cause as? MobileFailure { return failure.error.retryable }
        return true
    }
    private static func confirmedReceipt(_ request: Task<SavedVocabulary, Error>) async throws -> SavedVocabulary {
        do { return try await request.value }
        catch { throw CreationFailed() }
    }
    private struct CreationFailed: Error {}
    private struct DefinitionFailure: Error { let message: String }
}
