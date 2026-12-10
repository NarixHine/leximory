import Foundation
import Testing
import HTTPTypes
import OpenAPIRuntime
@testable import LeximoryCore

struct LocalReadingStoreTests {
    @Test func documentMetadataUpdatesTheCatalogWithoutReorderingAndRejectsRemovedDocuments() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "metadata")
        let first = CatalogText(id: "first", libraryId: "library", title: "First", topics: [], emoji: nil, createdAt: nil, format: "article")
        let initial = CatalogText(id: "article", libraryId: "library", title: "Forest", topics: [], emoji: nil, createdAt: nil, format: "article")
        let updated = CatalogText(id: "article", libraryId: "library", title: "Forest", topics: ["Nature"], emoji: "🌲", createdAt: nil, format: "article")
        let library = CatalogLibrary(id: "library", name: "Reading", language: "en", owned: true, archived: false, shadow: false)
        await store.reconcileTexts([first, initial], libraryID: "library")
        let details = RemoteDocument(text: updated, library: library, document: nil, annotationProgress: "completed")
        await store.saveDocument(details, ifUnchanged: 0)
        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "metadata")
        #expect(await reopened.value([CatalogText].self, for: "texts/library") == [first, updated])
        #expect(await reopened.value(RemoteDocument.self, for: "document/article")?.text == updated)
        let version = await store.version(for: "document/article")
        await store.deleteText(updated)
        await store.saveDocument(details, ifUnchanged: version)
        #expect(await store.value([CatalogText].self, for: "texts/library") == [first])
        #expect(await store.value(RemoteDocument.self, for: "document/article") == nil)
    }
    @Test func onlyCompleteCollectionsCanSkipTheNetworkAcrossRelaunches() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "collections")
        let text = CatalogText(id: "new", libraryId: "library", title: "New import", topics: [], emoji: nil, createdAt: nil, format: "article")
        let client = MobileClient(baseURL: origin, transport: CountingTransport(), token: { _ in "test" }, localStore: store)
        await store.upsertText(text)
        #expect(await client.cachedTexts(libraryID: "library") == nil)
        await store.reconcileTexts([text], libraryID: "library")
        await store.reconcileLibraries([])
        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "collections")
        let restored = MobileClient(baseURL: origin, transport: CountingTransport(), token: { _ in "test" }, localStore: reopened)
        #expect(await restored.cachedLibraries()?.isEmpty == true)
        // The empty library snapshot revoked the old folder and its completeness marker.
        #expect(await restored.cachedTexts(libraryID: "library") == nil)
        await reopened.reconcileTexts([], libraryID: "empty")
        #expect(await restored.cachedTexts(libraryID: "empty")?.isEmpty == true)
        await reopened.reconcileTexts([text], libraryID: "library")
        #expect(await restored.cachedTexts(libraryID: "library") == [text])
        await reopened.remove("texts/library")
        await reopened.upsertText(text)
        #expect(await restored.cachedTexts(libraryID: "library") == nil)
    }

    @Test func removedEbookBookmarkStaysRemovedAfterCacheReopens() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "book", libraryId: "library", title: "Book", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        let library = CatalogLibrary(id: "library", name: "Books", language: "en", owned: true, archived: false, shadow: false)
        let bookmark = EbookBookmark(id: 42, quote: "Two lines of text", chapter: nil, location: "3")
        await store.save(EbookDescriptor(text: text, library: library, url: origin.appending(path: "book.pdf"), format: "pdf",
                                        expiresAt: .distantFuture, location: "3", bookmarks: [bookmark]), for: "ebook/book")
        let client = MobileClient(baseURL: origin, transport: BookmarkRemovalTransport(), token: { _ in "test" }, localStore: store)
        try await client.removeEbookBookmark(textID: "book", bookmarkID: 42)
        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let book = try #require(await reopened.value(EbookDescriptor.self, for: "ebook/book"))
        #expect(book.bookmarks.isEmpty)
        #expect(book.location == "3")
    }
    @Test func epubPositionSurvivesRelaunchBeforeTheServerConfirmsIt() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "book", libraryId: "library", title: "Book", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        let library = CatalogLibrary(id: "library", name: "Books", language: "en", owned: true, archived: false, shadow: false)
        let url = origin.appending(path: "book.epub")
        await store.save(EbookDescriptor(text: text, library: library, url: url, format: "epub",
                                        expiresAt: .distantFuture, location: "epubcfi(/6/2!/4/2/1:0)", bookmarks: []), for: "ebook/book")
        await store.setOnline(false)
        let transport = PositionTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store)
        let exit = "epubcfi(/6/4!/4/2/1:812)"
        await client.recordEbookPosition(textID: "book", url: url, location: exit)
        await #expect(throws: (any Error).self) { try await client.synchronizeEbookPosition(textID: "book") }
        #expect(await transport.saved.isEmpty)

        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let descriptor = try #require(await reopened.value(EbookDescriptor.self, for: "ebook/book"))
        #expect(await reopened.ebookLocation(descriptor, textID: "book") == exit, "Reopening must not fall back to the older server position")

        let online = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: reopened)
        try await online.synchronizeEbookPosition(textID: "book")
        #expect(await transport.saved == [exit])
        #expect(await reopened.value(EbookDescriptor.self, for: "ebook/book")?.location == exit)
        #expect(await reopened.pendingEbookLocation(textID: "book", source: MobileClient.bookSource(url)) == nil, "A confirmed position must leave no pending checkpoint")
    }
    @Test func pdfPositionSurvivesRelaunchAndReplacesTheServerPositionOnceConfirmed() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "book", libraryId: "library", title: "Book", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        let library = CatalogLibrary(id: "library", name: "Books", language: "en", owned: true, archived: false, shadow: false)
        let url = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "one"), .init(name: "token", value: "a")])
        await store.save(EbookDescriptor(text: text, library: library, url: url, format: "pdf",
                                        expiresAt: .distantFuture, location: "4", bookmarks: []), for: "ebook/book")
        try await store.saveBook(Data("%PDF".utf8), source: MobileClient.bookSource(url), textID: "book", ifUnchanged: 0)
        await store.setOnline(false)
        let transport = PositionTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store)
        // A freshly signed URL for the same edition records against the same book.
        let resigned = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "one"), .init(name: "token", value: "b")])
        await client.recordEbookPosition(textID: "book", url: resigned, location: "37")
        await #expect(throws: (any Error).self) { try await client.synchronizeEbookPosition(textID: "book") }
        #expect(await transport.saved.isEmpty)

        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let offline = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: reopened)
        #expect(await offline.cachedEbook(textID: "book")?.location == "37", "Reopening must not fall back to the older server position")

        let spot = PDFReadingSpot(page: 37, x: 0.5, y: 0.82)
        await offline.recordPDFReadingSpot(textID: "book", url: resigned, spot: spot)
        #expect(await offline.pdfReadingSpot(textID: "book", url: url, page: 37) == spot)
        #expect(await offline.pdfReadingSpot(textID: "book", url: url, page: 36) == nil, "A spot only refines the page it was read on")
        let nextEdition = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "two")])
        #expect(await offline.pdfReadingSpot(textID: "book", url: nextEdition, page: 37) == nil)

        await reopened.setOnline(true)
        try await offline.synchronizeEbookPosition(textID: "book")
        #expect(await transport.saved == ["37"])
        #expect(await reopened.value(EbookDescriptor.self, for: "ebook/book")?.location == "37")
        #expect(await reopened.pendingEbookLocation(textID: "book", source: MobileClient.bookSource(url)) == nil, "A confirmed position must leave no pending checkpoint")
    }
    @Test func pdfPositionCarriesOverAnOutlineSaveAndOutlivesConfirmation() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "book", libraryId: "library", title: "Book", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        let library = CatalogLibrary(id: "library", name: "Books", language: "en", owned: true, archived: false, shadow: false)
        let source = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "one")])
        let outlined = origin.appending(path: "pdf-outlines/book/one/rev.pdf").appending(queryItems: [.init(name: "v", value: "one:r2"), .init(name: "token", value: "a")])
        let transport = PositionTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store)
        await store.save(EbookDescriptor(text: text, library: library, url: source, format: "pdf",
                                        expiresAt: .distantFuture, location: "4", bookmarks: []), for: "ebook/book")
        await client.recordEbookPosition(textID: "book", url: source, location: "12")
        let spot = PDFReadingSpot(page: 12, x: 0.4, y: 0.6)
        await client.recordPDFReadingSpot(textID: "book", url: source, spot: spot)

        // Saving an outline republishes the file under a new URL with the same pages.
        await store.save(EbookDescriptor(text: text, library: library, url: outlined, format: "pdf",
                                        expiresAt: .distantFuture, location: "4", bookmarks: [], outlineRevision: "r2"), for: "ebook/book")
        let descriptor = try #require(await store.value(EbookDescriptor.self, for: "ebook/book"))
        #expect(await store.ebookLocation(descriptor, textID: "book") == "12")
        #expect(await client.pdfReadingSpot(textID: "book", url: outlined, page: 12) == spot)
        // A reader opened before the save still records against the URL it opened.
        await client.recordEbookPosition(textID: "book", url: source, location: "13")
        #expect(await store.ebookLocation(descriptor, textID: "book") == "13")

        try await client.synchronizeEbookPosition(textID: "book")
        #expect(await transport.saved == ["13"])
        #expect(await store.pendingEbookLocation(textID: "book", source: MobileClient.bookSource(outlined)) == nil)
        // A copy kept with the PDF notes carries an older position; the confirmed one still wins.
        #expect(await store.lastEbookLocation(textID: "book", source: MobileClient.bookSource(outlined)) == "13")
        #expect(await store.lastEbookLocation(textID: "book", source: MobileClient.bookSource(origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "two")]))) == nil)
    }
    @Test func evictedPDFReopensFromItsNotesCopyAtTheConfirmedPosition() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root.appending(path: "cache"), origin: origin, accountID: "first")
        let notes = try PDFNotesStore(root: root.appending(path: "notes"), origin: origin, accountID: "first")
        let text = CatalogText(id: "book", libraryId: "library", title: "Book", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        let library = CatalogLibrary(id: "library", name: "Books", language: "en", owned: true, archived: false, shadow: false)
        let url = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "one")])
        let descriptor = EbookDescriptor(text: text, library: library, url: url, format: "pdf",
                                         expiresAt: .distantFuture, location: "4", bookmarks: [], sourceVersion: "one")
        await store.save(descriptor, for: "ebook/book")
        try await notes.retain(LocalEbook(descriptor: descriptor, data: Data("%PDF".utf8), location: "4"))
        let transport = PositionTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store, notesStore: notes)
        await client.recordEbookPosition(textID: "book", url: url, location: "20")
        try await client.synchronizeEbookPosition(textID: "book")
        #expect(await transport.saved == ["20"])
        // The book's file is not in the cache, so it opens from the copy kept with its notes.
        #expect(await client.cachedEbook(textID: "book")?.location == "20", "The notes copy must not reopen at the page it was kept on")
    }
    @Test func positionFromAnotherEditionIsNeitherRestoredNorSent() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "book", libraryId: "library", title: "Book", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        let library = CatalogLibrary(id: "library", name: "Books", language: "en", owned: true, archived: false, shadow: false)
        let first = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "one")])
        let second = origin.appending(path: "book.pdf").appending(queryItems: [.init(name: "v", value: "two")])
        let transport = PositionTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store)
        await store.save(EbookDescriptor(text: text, library: library, url: first, format: "pdf",
                                        expiresAt: .distantFuture, location: nil, bookmarks: []), for: "ebook/book")
        await store.setOnline(false)
        await client.recordEbookPosition(textID: "book", url: first, location: "12")
        let replaced = EbookDescriptor(text: text, library: library, url: second, format: "pdf",
                                       expiresAt: .distantFuture, location: nil, bookmarks: [])
        await store.save(replaced, for: "ebook/book")
        #expect(await store.ebookLocation(replaced, textID: "book") == nil)
        await client.recordEbookPosition(textID: "book", url: first, location: "13")
        await store.setOnline(true)
        try await client.synchronizeEbookPosition(textID: "book")
        #expect(await transport.saved.isEmpty)
    }
    private actor PositionTransport: ClientTransport {
        var saved: [String] = []
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            #expect(operationID == "ebookPosition")
            let data = try await Data(collecting: try #require(body), upTo: 4096)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            saved.append(json?["location"] as? String ?? "")
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"saved":true}"#))
        }
    }
    private struct BookmarkRemovalTransport: ClientTransport {
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            #expect(operationID == "removeEbookBookmark")
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"removed":true}"#))
        }
    }
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private let origin = URL(string: "https://leximory.example")!
    @Test func persistedDocumentPreservesRubyAnnotationsAndEveryUTF16Range() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let document = try ReadingTests().fixture()
        await store.save(document, for: "document")
        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let restored = try #require(await reopened.value(ReadingDocument.self, for: "document"))
        #expect(restored == document)
        try restored.validate()
    }
    @Test func partitionsIsolateAccountsAndBackendOrigins() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let first = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        await first.save("private", for: "secret")
        let second = try LocalReadingStore(root: root, origin: origin, accountID: "second")
        let staging = try LocalReadingStore(root: root, origin: URL(string: "https://staging.example")!, accountID: "first")
        #expect(await second.value(String.self, for: "secret") == nil)
        #expect(await staging.value(String.self, for: "secret") == nil)
        await first.close()
        await first.save("late response", for: "secret")
        let reopened = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        #expect(await reopened.value(String.self, for: "secret") == nil)
    }
    @Test func corruptionIsDiscardedAndDiskBudgetEvictsOldContent() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first", budget: 20)
        try await store.saveData(Data(repeating: 1, count: 12), for: "old")
        try await store.saveData(Data(repeating: 2, count: 12), for: "new")
        #expect(await store.data(for: "old") == nil)
        #expect(await store.status().bytes <= 20)
        let directory = try #require(FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).first)
        let file = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first { $0.lastPathComponent != "manifest.json" })
        try Data(repeating: 9, count: 12).write(to: file)
        #expect(await store.data(for: "new") == nil)
    }
    @Test func ebookEvictionPreservesOfflineAccountAndCatalog() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first", budget: 32)
        let metadata = Data(repeating: 3, count: 4)
        try await store.saveData(metadata, for: "account")
        try await store.saveData(metadata, for: "libraries")
        try await store.saveData(metadata, for: "texts/library")
        try await store.saveData(Data(repeating: 1, count: 20), for: "book/old")
        try await store.saveData(Data(repeating: 2, count: 20), for: "book/new")
        #expect(await store.data(for: "book/old") == nil)
        #expect(await store.data(for: "account") == metadata)
        #expect(await store.data(for: "libraries") == metadata)
        #expect(await store.data(for: "texts/library") == metadata)
        #expect(await store.status().bytes <= 32)
    }
    @Test func offlineReadsKeepSnapshotsAndWritesNeverReachAuthOrTransport() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        await store.save("saved", for: "position/book")
        await store.setOnline(false)
        let transport = CountingTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in
            Issue.record("Offline operation attempted authentication")
            return "unused"
        }, localStore: store)
        do { try await client.saveEbookPosition(textID: "book", location: "changed"); Issue.record("Offline write succeeded") }
        catch { #expect(MobileClient.isConnectionFailure(error)) }
        #expect(await transport.calls == 0)
        #expect(await store.value(String.self, for: "position/book") == "saved")
    }
    @Test func successfulFullSnapshotsRemoveDeletedTextsAndRevokedLibraries() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "gone", libraryId: "library", title: "Gone", topics: [], emoji: nil, createdAt: nil, format: "ebook")
        await store.reconcileTexts([text], libraryID: "library")
        try await store.saveData(Data([1]), for: "book/gone")
        await store.reconcileTexts([], libraryID: "library")
        #expect(await store.data(for: "book/gone") == nil)
        await store.save([SavedWord](), for: "words/library")
        await store.reconcileLibraries([])
        #expect(await store.value([SavedWord].self, for: "words/library") == nil)
    }
    @Test func failedPaginationNeverReplacesTheLastCompleteCatalog() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let old = CatalogLibrary(id: "old", name: "Old", language: "ja", owned: true, archived: false, shadow: false)
        await store.reconcileLibraries([old])
        let client = MobileClient(baseURL: origin, transport: PartialCatalogTransport(), token: { _ in "test" }, localStore: store)
        do { _ = try await client.allLibraries(); Issue.record("Partial snapshot succeeded") } catch { }
        #expect(await store.value([CatalogLibrary].self, for: "libraries")?.map(\.id) == ["old"])
    }
    @Test func lateMetadataCannotOverwriteAConfirmedReadingPosition() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let version = await store.version(for: "position")
        await store.save("confirmed", for: "position")
        await store.save("stale", for: "position", ifUnchanged: version)
        #expect(await store.value(String.self, for: "position") == "confirmed")
    }
    @Test func accessRevocationPurgesDocumentsInsteadOfFallingBackToThem() async throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "first")
        let text = CatalogText(id: "gone", libraryId: "library", title: "Gone", topics: [], emoji: nil, createdAt: nil, format: "article")
        let library = CatalogLibrary(id: "library", name: "Private", language: "ja", owned: true, archived: false, shadow: false)
        await store.save(RemoteDocument(text: text, library: library, document: try ReadingTests().fixture(), annotationProgress: nil), for: "document/gone")
        let client = MobileClient(baseURL: origin, transport: RevokedTransport(), token: { _ in "test" }, localStore: store)
        #expect(await client.cachedDocument(textID: "gone") != nil)
        do { _ = try await client.documentDetails(textID: "gone"); Issue.record("Revoked read succeeded") }
        catch { #expect(MobileClient.isAccessFailure(error)) }
        #expect(await client.cachedDocument(textID: "gone") == nil)
    }
    @Test func concurrentReadsShareOneNetworkResponse() async throws {
        let transport = DelayedAccountTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" })
        async let first = client.account()
        async let second = client.account()
        let accounts = try await [first, second]
        #expect(accounts.map(\.userId) == ["first", "first"])
        #expect(await transport.calls == 1)
    }
    private struct RevokedTransport: ClientTransport {
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            (HTTPResponse(status: .notFound, headerFields: [.contentType: "application/json"]),
             HTTPBody(#"{"error":{"code":"inaccessible","message":"此内容暂不可用。","retryable":false}}"#))
        }
    }
    private actor DelayedAccountTransport: ClientTransport {
        var calls = 0
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            calls += 1
            try await Task.sleep(for: .milliseconds(100))
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    HTTPBody(#"{"userId":"first","plan":"beginner","definitions":{"used":0,"limit":10,"resetsIn":100}}"#))
        }
    }
    private actor CountingTransport: ClientTransport {
        var calls = 0
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            calls += 1
            return (HTTPResponse(status: .ok), nil)
        }
    }
    private actor PartialCatalogTransport: ClientTransport {
        var calls = 0
        func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
            calls += 1
            if calls == 2 { throw URLError(.notConnectedToInternet) }
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    HTTPBody(#"{"items":[{"id":"new","name":"New","language":"ja","owned":true,"archived":false,"shadow":false}],"nextCursor":"next"}"#))
        }
    }
}
