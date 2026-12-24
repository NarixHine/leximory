#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import PDFKit
import LeximoryCore
import OpenAPIRuntime
import HTTPTypes

struct BrowserWorkspacePreview: View {
    let playback: PlaybackController
    var incomingEbooks: IncomingEbookInbox? = nil
    @State private var client: MobileClient?
    @State private var workspace: BrowserWorkspaceModel?
    @State private var pendingText: TextID?
    var body: some View {
        Group {
            if let client, let workspace {
                BrowserWorkspaceView(client: client, namespace: "workspace-fixture", playback: playback,
                    pendingText: $pendingText, incomingEbooks: incomingEbooks, initialWorkspace: workspace)
                    .environment(\.makePDFOutline, Self.outlineModel)
                    .environment(\.browserHomeActivityFixture, ProcessInfo.processInfo.arguments.contains("--workspace-recent-card-fixtures") ? .sample(dayCount: 100) : nil)
            } else { ReadingLoadingIndicator(String(localized: "正在打开")) }
        }.onChange(of: workspace?.ebookReader?.ready) { _, ready in
            guard ready == true, ProcessInfo.processInfo.environment["LEXIMORY_FIXTURE_PDF_ACTIVE_CANVAS"] == "1" else { return }
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                scene.windows.forEach(exposeDrawingCanvas)
            }
        }.task {
            guard client == nil else { return }
            do {
                let payloads = try Self.payloads()
                let root = FileManager.default.temporaryDirectory.appending(path: "browser-workspace-fixture", directoryHint: .isDirectory)
                try? FileManager.default.removeItem(at: root)
                let origin = URL(string: "https://workspace-fixture.invalid")!
                let store = try LocalReadingStore(root: root, origin: origin, accountID: "fixture")
                let notes = try PDFNotesStore(root: root.appending(path: "notes"), origin: origin, accountID: "fixture")
                let transport = BrowserWorkspaceFixtureTransport(payloads: payloads, store: store)
                let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "fixture" }, localStore: store, notesStore: notes)
                for library in try await client.allLibraries() {
                    for text in try await client.allTexts(libraryID: library.id) {
                        _ = try await client.documentDetails(textID: text.id)
                        if text.format == "ebook", let descriptorData = payloads["ebook/" + text.id] {
                            let decoder = JSONDecoder()
                            decoder.dateDecodingStrategy = .iso8601
                            let descriptor = try decoder.decode(EbookDescriptor.self, from: descriptorData)
                            await store.save(descriptor, for: "ebook/" + text.id)
                            let filename = text.id == "workspace-japanese" ? "japanese-fixture.epub" : text.id == "workspace-pdf" ? "reader-fixture.pdf" : "reader-fixture.epub"
                            if let url = Bundle.main.url(forResource: filename, withExtension: nil) {
                                let suppliedPDF = text.id == "workspace-pdf"
                                    ? ProcessInfo.processInfo.environment["LEXIMORY_FIXTURE_PDF"].flatMap { Data(base64Encoded: $0) } : nil
                                let example: String? = switch text.id {
                                case "workspace-pdf": UserDefaults.standard.string(forKey: "LEXIMORY_EXAMPLE_PDF")
                                case "workspace-japanese": ProcessInfo.processInfo.environment["LEXIMORY_EXAMPLE_EPUB"]
                                default: nil
                                }
                                let source = example.map { URL(fileURLWithPath: $0) } ?? url
                                try await store.saveData(suppliedPDF ?? Data(contentsOf: source), for: "book/" + text.id)
                                await store.save(descriptor.url.absoluteString, for: "book-source/" + text.id)
                            }
                        }
                    }
                }
                UserDefaults.standard.removeObject(forKey: "browser.hidden-home-recents.workspace-fixture")
                UserDefaults.standard.removeObject(forKey: "browser.home-pins.workspace-fixture")
                for key in UserDefaults.standard.dictionaryRepresentation().keys
                    where key.hasSuffix(".workspace-fixture") && (key.hasPrefix("browser.home-pins.") || key.hasPrefix("browser.pin-sync."))
                        || key.hasPrefix("pdfTextRepair.workspace-pdf.") {
                    UserDefaults.standard.removeObject(forKey: key)
                }
                UserDefaults.standard.removeObject(forKey: "browser.annotations.workspace-fixture")
                UserDefaults.standard.removeObject(forKey: "browser.recent.workspace-fixture")
                UserDefaults.standard.removeObject(forKey: "recent-access.workspace-fixture")
                let workspace = BrowserWorkspaceModel(client: client, namespace: "workspace-fixture")
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--workspace-no-pins") || arguments.contains("--workspace-no-recents") {
                    UserDefaults.standard.removeObject(forKey: "browser.recent-web.workspace-fixture")
                }
                if arguments.contains("--workspace-recent-card-fixtures"),
                   let data = payloads["texts/workspace-folder"],
                   let page = try? JSONDecoder().decode(CatalogPage<CatalogText>.self, from: data) {
                    if !arguments.contains("--workspace-no-recents") {
                        for id in ["fixture-reader", "fixture-forest", "workspace-epub"] {
                            if let text = page.items.first(where: { $0.id == id }) { await workspace.open(text) }
                        }
                    }
                    let countArgument = arguments.first { $0.hasPrefix("--workspace-pin-count=") }
                    let requestedCount = countArgument.flatMap { Int($0.dropFirst("--workspace-pin-count=".count)) }
                    let pinCount = if arguments.contains("--workspace-no-pins") {
                        0
                    } else if let requestedCount {
                        min(8, max(0, requestedCount))
                    } else if arguments.contains("--workspace-eight-pins") {
                        8
                    } else if arguments.contains("--workspace-multiple-pins") {
                        3
                    } else {
                        1
                    }
                    let documents = [page.items.first, page.items.first { $0.id == "fixture-forest" },
                        page.items.first { $0.id == "workspace-epub" }].compactMap { $0 }
                    for text in documents.prefix(pinCount) {
                        workspace.savePin(BrowserHomePin(id: UUID(), title: text.title, destination: .document(text)))
                    }
                    let webpages = ["Notebook", "The garden", "Field guide", "Harbor", "Voyage"]
                    for (index, title) in webpages.prefix(max(0, pinCount - documents.count)).enumerated() {
                        let url = origin.appending(path: "pin/\(index)")
                        workspace.savePin(BrowserHomePin(id: UUID(), title: title, destination: .webpage(url)))
                    }
                    workspace.visit(.home)
                }
                if let index = arguments.firstIndex(of: "--workspace-open"), arguments.indices.contains(index + 1) {
                    let id = arguments[index + 1]
                    let details = try await client.documentDetails(textID: id)
                    workspace.visit(.bookmarks)
                    await workspace.open(details.text)
                }
                if let index = arguments.firstIndex(of: "--workspace-webpage-url"), arguments.indices.contains(index + 1),
                   let url = TextBrowserModel.address(arguments[index + 1]) { workspace.openURL(url) }
                if ProcessInfo.processInfo.arguments.contains("--workspace-hold-annotations") {
                    await transport.setCompletionGate { [weak workspace] in workspace?.current.textID != "workspace-import" }
                }
                self.workspace = workspace
                self.client = client
            } catch { assertionFailure("Browser workspace fixture could not be prepared: \(error)") }
        }
    }
    /// Simulate publication for the bundled book only. Supplied books keep their original bytes.
    private static func outlineModel(_ book: LocalEbook, client: MobileClient) -> PDFOutlineModel {
        let id = book.descriptor.text.id
        guard id == "workspace-pdf", !ProcessInfo.processInfo.arguments.contains("--pdf-outline-failure-fixture"),
              let url = Bundle.main.url(forResource: "reader-fixture", withExtension: "pdf"),
              book.data == (try? Data(contentsOf: url)) else { return PDFOutlineModel(book: book, client: client) }
        let sections = [PDFOutlineEntry(title: "The river", page: 1), PDFOutlineEntry(title: "The final page", page: 2)]
        return PDFOutlineModel(textID: id, data: book.data, revision: nil, writable: true,
            generate: { _, _ in sections },
            save: { bytes, request, generation, _ in
                guard generation != nil else { return SavedPDFOutline(data: bytes, revision: request.uuidString) }
                guard let source = CGPDFDocument(url as CFURL) else { throw CocoaError(.fileReadCorruptFile) }
                let result = NSMutableData()
                var box = CGRect(x: 0, y: 0, width: 600, height: 800)
                guard let consumer = CGDataConsumer(data: result),
                      let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
                let children: [[String: Any]] = sections.map {
                    [kCGPDFOutlineTitle as String: $0.title, kCGPDFOutlineDestination as String: $0.page]
                }
                for section in sections {
                    guard let page = source.page(at: section.page) else { throw CocoaError(.fileReadCorruptFile) }
                    context.beginPDFPage(nil)
                    context.drawPDFPage(page)
                    context.endPDFPage()
                }
                CGPDFContextSetOutline(context, [kCGPDFOutlineChildren as String: children] as CFDictionary)
                context.closePDF()
                return SavedPDFOutline(data: result as Data, revision: request.uuidString)
            }, usage: { try await client.accountSettings().definitions })
    }

    private func exposeDrawingCanvas(in view: UIView) {
        if let pdf = view as? PDFView, let provider = pdf.pageOverlayViewProvider as? PDFDrawingOverlays {
            for overlay in provider.overlays.values {
                let updateInput = overlay.updateInput
                overlay.updateInput = { [weak overlay] in
                    updateInput?()
                    overlay?.isUserInteractionEnabled = true
                    overlay?.canvas.isUserInteractionEnabled = true
                }
                overlay.isUserInteractionEnabled = true
                overlay.canvas.isUserInteractionEnabled = true
            }
        }
        view.subviews.forEach(exposeDrawingCanvas)
    }
    static func payloads() throws -> [String: Data] {
        func encode(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
        let audioReadOnly = ProcessInfo.processInfo.arguments.contains("--workspace-audio-readonly")
        let folder: [String: Any] = ["id": "workspace-folder", "name": "Field notes", "language": "en", "owned": !audioReadOnly, "archived": false, "shadow": false]
        let japanese: [String: Any] = ["id": "workspace-japanese-folder", "name": "日本語", "language": "ja", "owned": true, "archived": false, "shadow": false]
        let archive: [String: Any] = ["id": "workspace-archive", "name": "Past reading", "language": "en", "owned": true, "archived": true, "shadow": false]
        let samples = FixtureLibrary.samples[0].articles
        var rows: [[String: Any]] = samples.map { ["id": $0.id.rawValue, "libraryId": "workspace-folder", "title": $0.title, "topics": $0.topics, "emoji": NSNull(), "createdAt": NSNull(), "format": "article"] }
        let epub: [String: Any] = ["id": "workspace-epub", "libraryId": "workspace-folder", "title": "A river journey", "topics": [], "emoji": NSNull(), "createdAt": NSNull(), "format": "ebook"]
        let pdf: [String: Any] = ["id": "workspace-pdf", "libraryId": "workspace-folder", "title": "River pages", "topics": [], "emoji": NSNull(), "createdAt": NSNull(), "format": "ebook"]
        let ja: [String: Any] = ["id": "workspace-japanese", "libraryId": "workspace-japanese-folder", "title": "日本語の本", "topics": [], "emoji": NSNull(), "createdAt": NSNull(), "format": "ebook"]
        rows += [epub, pdf]
        var payloads = ["libraries": try encode(["items": [folder, japanese, archive], "nextCursor": NSNull()]),
            "texts/workspace-folder": try encode(["items": rows, "nextCursor": NSNull()]),
            "texts/workspace-japanese-folder": try encode(["items": [ja], "nextCursor": NSNull()]),
            "texts/workspace-archive": try encode(["items": [], "nextCursor": NSNull()]),
            "browserRules": try encode(["items": []]), "vocabularyList": try encode(["items": [], "nextCursor": NSNull()])]
        if let url = Bundle.main.url(forResource: "account-preview", withExtension: "json") {
            payloads["accountSettings"] = try Data(contentsOf: url)
        }
        if ProcessInfo.processInfo.arguments.contains("--fixtures") {
            var folders = [folder, japanese]
            for library in FixtureLibrary.samples.dropFirst() {
                let isJapanese = library.language == "Japanese"
                let id = isJapanese ? "workspace-japanese-folder" : library.id.rawValue
                let metadata: [String: Any] = isJapanese ? japanese : [
                    "id": id, "name": library.name, "language": library.language == "French" ? "fr" : "zh",
                    "owned": true, "archived": false, "shadow": false
                ]
                if !isJapanese { folders.append(metadata) }
                var texts = isJapanese ? [ja] : []
                for article in library.articles {
                    let row: [String: Any] = ["id": article.id.rawValue, "libraryId": id, "title": article.title,
                        "topics": article.topics, "format": "article"]
                    texts.append(row)
                    payloads["document/" + article.id.rawValue] = try encode(["text": row, "library": metadata,
                        "document": try JSONSerialization.jsonObject(with: JSONEncoder().encode(article.document()))])
                }
                payloads["texts/" + id] = try encode(["items": texts, "nextCursor": NSNull()])
            }
            payloads["libraries"] = try encode(["items": folders + [archive], "nextCursor": NSNull()])
        }
        if ProcessInfo.processInfo.arguments.contains("--workspace-shelf-fixtures") {
            // A full shelf beside a larger archive, for checking how the two tiers pack.
            let extra: [(String, String, Bool)] = [("Essays", "en", false), ("Notes de lecture", "fr", false), ("读书笔记", "zh", false),
                ("Old clippings", "en", true), ("旧文章", "zh", true), ("Carnet 2023", "fr", true), ("過去の記事", "ja", true),
                ("A very long archived folder name", "en", true), ("Drafts", "en", true)]
            var items = [folder, japanese, archive]
            for (index, entry) in extra.enumerated() {
                let id = "workspace-shelf-\(index)"
                items.append(["id": id, "name": entry.0, "language": entry.1, "owned": true, "archived": entry.2, "shadow": false])
                payloads["texts/" + id] = try encode(["items": [], "nextCursor": NSNull()])
            }
            payloads["libraries"] = try encode(["items": items, "nextCursor": NSNull()])
        }
        for (index, article) in samples.enumerated() {
            guard let url = Bundle.main.url(forResource: article.resource, withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
            let hasAudio = index == 0 && ProcessInfo.processInfo.arguments.contains("--workspace-audio-fixtures")
                && !ProcessInfo.processInfo.arguments.contains("--workspace-audio-annotation-race")
            payloads["document/" + article.id.rawValue] = try encode(["text": rows[index], "library": folder,
                "document": try JSONSerialization.jsonObject(with: Data(contentsOf: url)), "annotationProgress": NSNull(),
                "fullArticleAudioId": hasAudio ? "fixture_recording" : NSNull()])
        }
        for (text, library, format) in [(epub, folder, "epub"), (pdf, folder, "pdf"), (ja, japanese, "epub")] {
            guard let id = text["id"] as? String else { continue }
            payloads["document/" + id] = try encode(["text": text, "library": library, "document": NSNull(), "annotationProgress": NSNull()])
            var bookmarks: [EbookBookmark] = []
            if ProcessInfo.processInfo.arguments.contains("--ebook-bookmark-fixtures") {
                if id == "workspace-pdf" {
                    bookmarks = [EbookBookmark(id: 1, quote: "The final PDF page", chapter: "The final page", location: "2")]
                } else if id == "workspace-epub" {
                    bookmarks = [
                        EbookBookmark(id: 1, quote: "We walked along the bank. The river was calm.", chapter: "The river", location: "one.xhtml"),
                        EbookBookmark(id: 2, quote: "The final chapter remains readable after rotation.", chapter: "The garden", location: "two.xhtml", color: .pink)
                    ]
                }
            }
            payloads["ebook/" + id] = try encode(["text": text, "library": library, "url": "https://workspace-fixture.invalid/books/\(id).\(format)", "format": format,
                "expiresAt": "2099-01-01T00:00:00Z", "location": NSNull(), "bookmarks": try JSONSerialization.jsonObject(with: JSONEncoder().encode(bookmarks)), "sourceVersion": "fixture-original"])
        }
        return payloads
    }
}

private actor BrowserWorkspaceFixtureTransport: ClientTransport {
    private let review = ReviewFixtureTransport()
    var payloads: [String: Data]
    private var pendingReads = 0
    private var definitionAttempts = 0
    private var importFailures = Int(ProcessInfo.processInfo.environment["LEXIMORY_FIXTURE_IMPORT_FAILURES"] ?? "0") ?? 0
    private var completionGate: (@MainActor @Sendable () -> Bool)?
    private let audioAnnotationRace = ProcessInfo.processInfo.arguments.contains("--workspace-audio-annotation-race")
    private let completesAfterAudioStarts = ProcessInfo.processInfo.arguments.contains("--workspace-annotations-after-audio")
    private var audioRequested = false
    private var completionTime: ContinuousClock.Instant?
    private var servedAnnotations = false
    private let store: LocalReadingStore
    init(payloads: [String: Data], store: LocalReadingStore) { self.payloads = payloads; self.store = store }
    func setCompletionGate(_ gate: @escaping @MainActor @Sendable () -> Bool) { completionGate = gate }
    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        if operationID == "ebookAnnotations", let body {
            struct Input: Decodable { let location: String; let text: String }
            let input = try JSONDecoder().decode(Input.self, from: await Data(collecting: body, upTo: 120000))
            let unitID = EbookAnnotationUnit(location: input.location, text: input.text).id
            var frames: [Data] = []
            if let range = input.text.range(of: "bank") {
                let offset = NSRange(range, in: input.text)
                let annotation = EbookAnnotation(id: unitID, quote: "bank", start: offset.location, length: offset.length,
                    definition: Definition(lemma: "bank", definition: "**n. 河岸** the land beside a river"))
                frames.append(try JSONSerialization.data(withJSONObject: ["kind":"annotation","unitId":unitID,
                    "annotation":try JSONSerialization.jsonObject(with: JSONEncoder().encode(annotation))]))
            }
            frames.append(Data("{\"kind\":\"complete\",\"unitId\":\"\(unitID)\"}".utf8))
            return (.init(status: .ok, headerFields: [.contentType:"application/x-ndjson"]), HTTPBody(frames.reduce(Data()) { $0 + $1 + Data([10]) }))
        }
        if operationID == "review" { return try await review.send(request, body: body, baseURL: baseURL, operationID: operationID) }
        if ProcessInfo.processInfo.arguments.contains("--workspace-definition-fixtures") {
            if operationID == "definitions" {
                definitionAttempts += 1
                return Self.definitionResponse(recovering: definitionAttempts > 1)
            }
            if operationID == "vocabulary" {
                try await Task.sleep(for: .milliseconds(300))
                return (.init(status: .ok), HTTPBody(#"{"id":"fixture-word","libraryId":"workspace-folder"}"#))
            }
        }
        let path = (request.path ?? "").split(separator: "?")[0].split(separator: "/").map(String.init)
        var key = operationID
        if operationID == "texts", path.count >= 2 { key += "/" + path[path.count - 2] }
        if operationID == "document", let id = path.last { key += "/" + id }
        if operationID == "ebook", path.count >= 2 { key += "/" + path[path.count - 2] }
        if operationID == "generatePDFOutline" {
            throw URLError(.cannotConnectToHost)
        }
        if ["ebookBookmark", "removeEbookBookmark"].contains(operationID), let body,
           let id = path.first(where: { payloads["ebook/" + $0] != nil }),
           let original = payloads["ebook/" + id],
           var descriptor = try JSONSerialization.jsonObject(with: original) as? [String: Any],
           var bookmarks = descriptor["bookmarks"] as? [[String: Any]],
           var input = try JSONSerialization.jsonObject(with: await Data(collecting: body, upTo: 120000)) as? [String: Any] {
            let bookmarkID = input.removeValue(forKey: "bookmarkId") as? Int ?? (bookmarks.compactMap { $0["id"] as? Int }.max() ?? 0) + 1
            bookmarks.removeAll { $0["id"] as? Int == bookmarkID }
            input["id"] = bookmarkID
            if operationID == "ebookBookmark" { bookmarks.append(input) }
            descriptor["bookmarks"] = bookmarks
            payloads["ebook/" + id] = try JSONSerialization.data(withJSONObject: descriptor)
            let response: [String: Any] = operationID == "ebookBookmark" ? input : ["removed": true]
            return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(try JSONSerialization.data(withJSONObject: response)))
        }
        if operationID == "uploadEbook" {
            guard let body else { throw URLError(.badServerResponse) }
            let data = try await Data(collecting: body, upTo: BrowserEbookFile.maximumSize)
            guard data.starts(with: Data("%PDF-".utf8)),
                  let url = URL(string: request.path ?? "", relativeTo: baseURL),
                  let query = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems,
                  let title = query.first(where: { $0.name == "title" })?.value,
                  let libraries = try JSONSerialization.jsonObject(with: payloads["libraries"] ?? Data()) as? [String: Any],
                  let folders = libraries["items"] as? [[String: Any]],
                  let folder = folders.first(where: { $0["id"] as? String == path[path.count - 2] }) else { throw URLError(.badServerResponse) }
            let id = "workspace-pdf-import"
            let source = "https://workspace-fixture.invalid/books/\(id).pdf"
            let text: [String: Any] = ["id": id, "libraryId": path[path.count - 2], "title": title, "topics": [], "format": "ebook"]
            payloads["document/" + id] = try JSONSerialization.data(withJSONObject: ["text": text, "library": folder, "document": NSNull(), "annotationProgress": NSNull()])
            payloads["ebook/" + id] = try JSONSerialization.data(withJSONObject: ["text": text, "library": folder, "url": source, "format": "pdf", "expiresAt": "2099-01-01T00:00:00Z", "location": NSNull(), "bookmarks": []])
            try await store.saveData(data, for: "book/" + id)
            await store.save(source, for: "book-source/" + id)
            return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(try JSONSerialization.data(withJSONObject: text)))
        }
        if operationID == "pdfNotes" {
            return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(#"{"notes":[],"nextCursor":null}"#))
        }
        if operationID == "replaceEbook", path.count >= 2, let body {
            // A replaced file is a new source version; the device keeps the bytes it uploaded.
            let id = path[path.count - 2]
            let data = try await Data(collecting: body, upTo: BrowserEbookFile.maximumSize)
            guard data.starts(with: Data("%PDF-".utf8)), let stored = payloads["ebook/" + id],
                  var descriptor = try JSONSerialization.jsonObject(with: stored) as? [String: Any] else { throw URLError(.badServerResponse) }
            descriptor["sourceVersion"] = "fixture-" + UUID().uuidString
            payloads["ebook/" + id] = try JSONSerialization.data(withJSONObject: descriptor)
            return (.init(status: .ok, headerFields: [.contentType: "application/json"]),
                    HTTPBody(try JSONSerialization.data(withJSONObject: descriptor["text"] ?? [:])))
        }
        if operationID == "generateArticleAudio", path.count >= 2 {
            let key = "document/" + path[path.count - 2]
            if audioAnnotationRace, key == "document/fixture-reader", !audioRequested {
                audioRequested = true
                if completesAfterAudioStarts {
                    completionTime = ContinuousClock.now.advanced(by: .seconds(3))
                } else {
                    let deadline = ContinuousClock.now.advanced(by: .seconds(22))
                    while !servedAnnotations && ContinuousClock.now < deadline {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    return (.init(status: .conflict, headerFields: [.contentType: "application/json"]),
                        HTTPBody(#"{"error":{"code":"stale_revision","message":"文章已更新，请重新打开。","retryable":false}}"#))
                }
            }
            if let data = payloads[key], var document = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                document["fullArticleAudioId"] = "fixture_recording"
                payloads[key] = try JSONSerialization.data(withJSONObject: document)
            }
            return (.init(status: .ok), HTTPBody(#"{"audioId":"fixture_recording"}"#))
        }
        if operationID == "importArticle" || operationID == "createBookmark" {
            if importFailures > 0 {
                importFailures -= 1
                return (.init(status: .serviceUnavailable, headerFields: [.contentType: "application/json"]),
                    HTTPBody(#"{"error":{"code":"service_unavailable","message":"服务暂时不可用，请稍后重试。","retryable":true}}"#))
            }
            guard let body else { throw URLError(.badServerResponse) }
            let input = try await JSONSerialization.jsonObject(with: Data(collecting: body, upTo: 65536)) as? [String: Any] ?? [:]
            let folderID = path[path.count - 2]
            let text: [String: Any] = ["id": "workspace-import", "libraryId": folderID, "title": input["title"] ?? "A quiet forest", "topics": [], "emoji": NSNull(), "createdAt": NSNull(),
                "format": operationID == "createBookmark" ? "bookmark" : "article", "bookmarkURL": input["url"] ?? NSNull()]
            let folder: [String: Any] = ["id": folderID, "name": "Field notes", "language": "en", "owned": true, "archived": false, "shadow": false]
            guard let documentData = payloads["document/fixture-reader"], let document = try JSONSerialization.jsonObject(with: documentData) as? [String: Any] else { throw URLError(.badServerResponse) }
            payloads["document/workspace-import"] = try JSONSerialization.data(withJSONObject: ["text": text, "library": folder, "document": operationID == "createBookmark" ? NSNull() : document["document"] ?? NSNull(), "annotationProgress": operationID == "createBookmark" ? NSNull() : "annotating"])
            pendingReads = 0
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(try JSONSerialization.data(withJSONObject: text)))
        }
        if key == "document/workspace-import", let data = payloads[key], var document = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            pendingReads += 1
            let mayComplete = await completionGate?() ?? true
            if pendingReads > 3 && mayComplete { document["annotationProgress"] = "completed" }
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(try JSONSerialization.data(withJSONObject: document)))
        }
        if operationID == "browserRule" || operationID == "ebookPosition" { return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody("{\"saved\":true}")) }
        guard let data = payloads[key] else { throw URLError(.unsupportedURL) }
        if audioAnnotationRace, key == "document/fixture-reader",
           var payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           var document = payload["document"] as? [String: Any],
           let blocks = document["blocks"] as? [[String: Any]] {
            if audioRequested, completionTime.map({ ContinuousClock.now >= $0 }) != false {
                payload["annotationProgress"] = "completed"
                servedAnnotations = true
                if completesAfterAudioStarts { payload["fullArticleAudioId"] = NSNull() }
                if var text = payload["text"] as? [String: Any] {
                    text["title"] = "Noticing the small things"
                    text["topics"] = ["观察", "语言"]
                    payload["text"] = text
                }
            } else {
                payload["annotationProgress"] = "annotating"
                document["revision"] = String(repeating: "1", count: 64)
                let completed = "A quiet page, a little time, and a word that stays with you."
                let pending = "A quiet page — a little time, and a word that stays with you."
                let delta = pending.utf16.count - completed.utf16.count
                if let source = document["source"] as? String {
                    document["source"] = source.replacingOccurrences(of: completed, with: pending)
                }
                var pastOpening = false
                document["blocks"] = blocks.map { block in
                    var block = block
                    if var range = block["sourceRange"] as? [String: Int] {
                        if pastOpening { range["location", default: 0] += delta }
                        if block["displayText"] as? String == completed {
                            block["displayText"] = pending
                            range["length", default: 0] += delta
                            pastOpening = true
                        }
                        block["sourceRange"] = range
                    }
                    if let id = block["id"] as? String { block["id"] = "pending-" + id }
                    block["spans"] = (block["spans"] as? [[String: Any]])?.filter { $0["kind"] as? String != "definition" }
                    return block
                }
                payload["document"] = document
            }
            return (.init(status: .ok), HTTPBody(try JSONSerialization.data(withJSONObject: payload)))
        }
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(data))
    }
    private static func definitionResponse(recovering: Bool) -> (HTTPResponse, HTTPBody) {
        let frames = recovering ? [
            #"{"kind":"started","requestId":"recovered"}"#,
            #"{"kind":"delta","requestId":"recovered","text":"{{bank||bank||REPLAY"}"#,
            #"{"kind":"completed","requestId":"recovered","definition":{"lemma":"bank","definition":"河岸，河流两侧的陆地。","etymology":"源自古英语。","cognates":"bench"}}"#
        ] : [
            #"{"kind":"started","requestId":"first"}"#,
            #"{"kind":"delta","requestId":"first","text":"{{bank||bank||河岸，河流两侧的陆地。"}"#,
            #"{"kind":"delta","requestId":"first","text":"||源自古英语。||bench}}"}"#
        ]
        let bytes = AsyncThrowingStream<ArraySlice<UInt8>, Error> { continuation in
            let task = Task {
                do {
                    for frame in frames {
                        try await Task.sleep(for: .seconds(1))
                        continuation.yield(Array((frame + "\n").utf8)[...])
                    }
                    if recovering { continuation.finish() }
                    else { continuation.finish(throwing: URLError(.networkConnectionLost)) }
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (.init(status: .ok, headerFields: [.contentType: "application/x-ndjson"]),
                HTTPBody(bytes, length: .unknown, iterationBehavior: .single))
    }
}
#endif
