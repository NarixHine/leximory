import Foundation
import CryptoKit

/// One backend/account partition. Closing a partition prevents late requests from recreating it.
public actor LocalReadingStore {
    private var syncingHighlights = false
    private var syncingPositions: Set<String> = []
    public struct Status: Sendable {
        public let online: Bool
        public let bytes: Int
        public let savedBooks: Int
        public let lastSync: Date?
        public let storageFailure: Bool
        public let downloadedTextIDs: Set<String>
    }
    private struct Entry: Codable {
        let digest: String
        let bytes: Int
        var accessed: Date
        var readable: Bool?
    }
    private struct Manifest: Codable {
        var version = 1
        var entries: [String: Entry] = [:]
        var lastSync: Date?
    }
    private let directory: URL
    private let budget: Int
    private var manifest: Manifest
    private var closed = false
    private var online = true
    private var storageFailure = false
    private var versions: [String: Int] = [:]
    private var listeners: [UUID: AsyncStream<Status>.Continuation] = [:]
    public init(root: URL, origin: URL, accountID: String, budget: Int = 512 * 1024 * 1024) throws {
        self.budget = budget
        directory = root.appending(path: Self.digest(Data((origin.absoluteString + "\n" + accountID).utf8)), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var excluded = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: directory.path)
        #endif
        let loaded = (try? Data(contentsOf: directory.appending(path: "manifest.json"))).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        manifest = loaded?.version == 1 ? loaded! : Manifest()
        // Unreferenced files can remain after an interrupted atomic manifest commit.
        let referenced = Set(manifest.entries.keys.map { Self.digest(Data($0.utf8)) }).union(["manifest.json"])
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] where !referenced.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
    public static func applicationRoot() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appending(path: "Leximory/Offline", directoryHint: .isDirectory)
    }
    private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func file(_ key: String) -> URL { directory.appending(path: Self.digest(Data(key.utf8))) }
    private func persist() throws {
        try JSONEncoder().encode(manifest).write(to: directory.appending(path: "manifest.json"), options: .atomic)
    }
    public func status() -> Status {
        let books = manifest.entries.keys.filter {
                   guard $0.hasPrefix("book/") else { return false }
                   let id = String($0.dropFirst(5))
                   return manifest.entries["ebook/\(id)"] != nil && manifest.entries["book-source/\(id)"] != nil
               }
        let articles = manifest.entries.filter { $0.key.hasPrefix("document/") && $0.value.readable == true }.map { String($0.key.dropFirst(9)) }
        return Status(online: online && !closed, bytes: manifest.entries.values.reduce(0) { $0 + $1.bytes },
                      savedBooks: books.count, lastSync: manifest.lastSync, storageFailure: storageFailure,
                      downloadedTextIDs: Set(articles).union(books.map { String($0.dropFirst(5)) }))
    }
    public func updates() -> AsyncStream<Status> {
        let id = UUID()
        return AsyncStream { continuation in
            listeners[id] = continuation
            continuation.yield(status())
            continuation.onTermination = { [weak self] _ in Task { await self?.removeListener(id) } }
        }
    }
    private func removeListener(_ id: UUID) { listeners[id] = nil }
    private func notify() { for listener in listeners.values { listener.yield(status()) } }
    public func setOnline(_ value: Bool) { if !closed { online = value; notify() } }
    public func requireOnline() throws {
        guard !closed else { throw CancellationError() }
        guard online else { throw URLError(.notConnectedToInternet) }
    }
    public func data(for key: String) -> Data? {
        guard !closed, var entry = manifest.entries[key] else { return nil }
        guard let data = try? Data(contentsOf: file(key)), data.count == entry.bytes, Self.digest(data) == entry.digest else {
            remove(key); return nil
        }
        entry.accessed = Date(); manifest.entries[key] = entry
        return data
    }
    public func value<T: Decodable & Sendable>(_ type: T.Type, for key: String) -> T? {
        guard let data = data(for: key) else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let value = try? decoder.decode(type, from: data) else { remove(key); return nil }
        return value
    }
    public func save<T: Encodable & Sendable>(_ value: T, for key: String) {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970; encoder.outputFormatting = [.sortedKeys]
        let readable = (value as? RemoteDocument)?.document != nil
        do { try saveData(encoder.encode(value), for: key, readable: readable) } catch { storageFailure = true; notify() }
    }
    public func version(for key: String) -> Int { versions[key, default: 0] }
    public func save<T: Encodable & Sendable>(_ value: T, for key: String, ifUnchanged version: Int) {
        guard versions[key, default: 0] == version else { return }
        save(value, for: key)
    }
    public func saveData(_ data: Data, for key: String, readable: Bool = false) throws {
        guard !closed else { throw CancellationError() }
        guard data.count <= budget else { throw URLError(.dataLengthExceedsMaximum) }
        guard key == "account" || data.count + (manifest.entries["account"]?.bytes ?? 0) <= budget else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        let digest = Self.digest(data)
        if manifest.entries[key]?.digest == digest, self.data(for: key) != nil {
            if manifest.entries[key]?.readable != readable { manifest.entries[key]?.readable = readable; try persist(); notify() }
            return
        }
        try data.write(to: file(key), options: .atomic)
        versions[key, default: 0] += 1
        manifest.entries[key] = Entry(digest: digest, bytes: data.count, accessed: Date(), readable: readable)
        while manifest.entries.values.reduce(0, { $0 + $1.bytes }) > budget,
              let oldest = manifest.entries.filter({ $0.key != key && $0.key != "account" && $0.key != "highlight-edits" && !$0.key.hasPrefix("ebook-position/") && !$0.key.hasPrefix("pdf-spot/") }).min(by: {
                  let left = Self.isCatalog($0.key), right = Self.isCatalog($1.key)
                  return left == right ? $0.value.accessed < $1.value.accessed : !left
              })?.key {
            remove(oldest)
        }
        try persist(); storageFailure = false; notify()
    }
    private static func isCatalog(_ key: String) -> Bool {
        key == "libraries" || key.hasPrefix("texts/") || key.hasPrefix("words/") || key.hasPrefix("complete/")
    }
    public func remove(_ key: String) {
        guard !closed else { return }
        if key == "libraries" || key.hasPrefix("texts/") { remove("complete/\(key)") }
        manifest.entries.removeValue(forKey: key)
        versions[key, default: 0] += 1
        try? FileManager.default.removeItem(at: file(key)); try? persist(); notify()
    }
    public func removeText(_ id: String) {
        for key in ["document/\(id)", "ebook/\(id)", "book/\(id)", "book-source/\(id)", "ebook-position/\(id)", "pdf-spot/\(id)"] { remove(key) }
    }
    public func saveBook(_ data: Data, source: String, textID: String, ifUnchanged version: Int) throws {
        guard versions["book/\(textID)", default: 0] == version else { throw CancellationError() }
        try saveData(data, for: "book/\(textID)")
        save(source, for: "book-source/\(textID)")
    }
    public func applyTextEdit(_ text: CatalogText, content: String) {
        let documentKey = "document/\(text.id)"
        if let cached = value(RemoteDocument.self, for: documentKey), cached.document?.source == content {
            save(RemoteDocument(text: text, library: cached.library, document: cached.document, annotationProgress: cached.annotationProgress, fullArticleAudioId: cached.fullArticleAudioId), for: documentKey)
        } else { remove(documentKey) }
        let bookKey = "ebook/\(text.id)"
        if let book = value(EbookDescriptor.self, for: bookKey) {
            save(EbookDescriptor(text: text, library: book.library, url: book.url, format: book.format,
                                 expiresAt: book.expiresAt, location: book.location, bookmarks: book.bookmarks, outlineRevision: book.outlineRevision, sourceVersion: book.sourceVersion), for: bookKey)
        }
        upsertText(text)
    }
    public func deleteText(_ text: CatalogText) {
        removeText(text.id)
        let key = "texts/\(text.libraryId)"
        save((value([CatalogText].self, for: key) ?? []).filter { $0.id != text.id }, for: key)
    }
    public func deleteWord(id: String, libraryID: String) {
        let key = "words/\(libraryID)"
        remove("word/\(id)")
        save((value([SavedWord].self, for: key) ?? []).filter { $0.id != id }, for: key)
        if let timeline = value(ReviewTimeline.self, for: "review-timeline") {
            save(ReviewTimeline(days: timeline.days.removingWord(id), nextCursor: timeline.nextCursor, reviewedDates: timeline.reviewedDates), for: "review-timeline")
        }
    }
    public func removeLibrary(_ id: String) {
        if let texts = value([CatalogText].self, for: "texts/\(id)") { for text in texts { removeText(text.id) } }
        remove("texts/\(id)"); remove("words/\(id)")
    }
    @discardableResult public func reconcileLibraries(_ libraries: [CatalogLibrary], ifUnchanged version: Int? = nil) -> [CatalogLibrary] {
        if let version, versions["libraries", default: 0] != version { return value([CatalogLibrary].self, for: "libraries") ?? [] }
        let ids = Set(libraries.map(\.id))
        for key in Array(manifest.entries.keys) where key.hasPrefix("texts/") || key.hasPrefix("words/") {
            let id = String(key.split(separator: "/").last ?? "")
            if !ids.contains(id) { removeLibrary(id) }
        }
        // Include directly opened documents whose library was revoked.
        for key in Array(manifest.entries.keys) where key.hasPrefix("document/") {
            if let document = value(RemoteDocument.self, for: key), !ids.contains(document.library.id) { removeText(document.text.id) }
        }
        for key in Array(manifest.entries.keys) where key.hasPrefix("ebook/") {
            if let book = value(EbookDescriptor.self, for: key), !ids.contains(book.library.id) { removeText(book.text.id) }
        }
        save(libraries, for: "libraries")
        save(true, for: "complete/libraries")
        return libraries
    }
    @discardableResult public func reconcileTexts(_ texts: [CatalogText], libraryID: String, ifUnchanged version: Int? = nil) -> [CatalogText] {
        if let version, versions["texts/\(libraryID)", default: 0] != version { return value([CatalogText].self, for: "texts/\(libraryID)") ?? [] }
        let ids = Set(texts.map(\.id))
        if let previous = value([CatalogText].self, for: "texts/\(libraryID)") {
            for text in previous where !ids.contains(text.id) { removeText(text.id) }
        }
        save(texts, for: "texts/\(libraryID)")
        save(true, for: "complete/texts/\(libraryID)")
        return texts
    }
    public func setArchived(libraryID: String, archived: Bool) {
        guard var libraries = value([CatalogLibrary].self, for: "libraries"),
              let index = libraries.firstIndex(where: { $0.id == libraryID }) else { return }
        libraries[index].archived = archived
        save(libraries, for: "libraries")
    }
    public func upsertText(_ text: CatalogText) {
        var texts = value([CatalogText].self, for: "texts/\(text.libraryId)") ?? []
        texts.removeAll { $0.id == text.id }; texts.insert(text, at: 0)
        save(texts, for: "texts/\(text.libraryId)")
    }
    public func saveDocument(_ details: RemoteDocument, ifUnchanged version: Int) {
        let key = "document/\(details.text.id)"
        guard !closed, versions[key, default: 0] == version else { return }
        let text = details.text
        var texts = value([CatalogText].self, for: "texts/\(text.libraryId)") ?? []
        if let index = texts.firstIndex(where: { $0.id == text.id }) { texts[index] = text }
        else { texts.insert(text, at: 0) }
        save(texts, for: "texts/\(text.libraryId)")
        save(details.preservingArticleAudio(from: value(RemoteDocument.self, for: key)), for: key)
    }
    func recordArticleAudio(_ audioID: String, textID: String, revision: String, original: ReadingDocument?) {
        let key = "document/\(textID)"
        guard var details = value(RemoteDocument.self, for: key), let document = details.document,
              document.revision == revision || original.map({ document.hasSameArticleText(as: $0) }) == true else { return }
        details.fullArticleAudioId = audioID
        save(details, for: key)
    }
    public func upsertWord(_ word: SavedWord, ifUnchanged version: Int? = nil) {
        if let version, versions["word/\(word.id)", default: 0] != version { return }
        versions["word/\(word.id)", default: 0] += 1
        var words = value([SavedWord].self, for: "words/\(word.libraryId)") ?? []
        if let index = words.firstIndex(where: { $0.id == word.id }) { words[index] = word }
        else { words.insert(word, at: 0) }
        save(words, for: "words/\(word.libraryId)")
    }
    public func completeSync() { guard !closed else { return }; manifest.lastSync = Date(); try? persist(); notify() }
    public func updateEbookLocation(textID: String, location: String) {
        guard let book = value(EbookDescriptor.self, for: "ebook/\(textID)") else { return }
        save(EbookDescriptor(text: book.text, library: book.library, url: book.url, format: book.format,
                             expiresAt: book.expiresAt, location: location, bookmarks: book.bookmarks, outlineRevision: book.outlineRevision, sourceVersion: book.sourceVersion), for: "ebook/\(textID)")
    }
    /// The reading position last recorded on this device. It belongs to one edition of the
    /// book (`source`), so a replaced file never restores a position from the previous one.
    /// It is kept once the server confirms it (`synced`), because a book kept with its PDF
    /// notes carries the position from when it was kept.
    private struct PendingPosition: Codable, Equatable {
        let source: String
        let location: String
        var synced: Bool?
    }
    /// Whether two book sources have the same pages. Saving a PDF outline publishes a new
    /// file whose `v` is `<source version>:<outline revision>`, but leaves the pages alone,
    /// so a reading position and spot carry over to it.
    static func sameEdition(_ first: String, _ second: String) -> Bool {
        func edition(_ source: String) -> String {
            guard let version = URLComponents(string: source)?.queryItems?.first(where: { $0.name == "v" })?.value else { return source }
            return "v=" + (version.split(separator: ":", maxSplits: 1).first.map(String.init) ?? version)
        }
        return edition(first) == edition(second)
    }
    /// Records the reader's position before any request is made, so leaving
    /// the reader, losing the connection or a failed upload cannot lose it.
    func recordEbookPosition(textID: String, source: String, location: String) {
        if let descriptor = value(EbookDescriptor.self, for: "ebook/\(textID)"),
           !Self.sameEdition(MobileClient.bookSource(descriptor.url), source) { return }
        save(PendingPosition(source: source, location: location), for: "ebook-position/\(textID)")
    }
    /// The position this device last recorded for that edition, if the server has not confirmed it yet.
    func pendingEbookLocation(textID: String, source: String) -> String? {
        guard let pending = value(PendingPosition.self, for: "ebook-position/\(textID)"), Self.sameEdition(pending.source, source), pending.synced != true else { return nil }
        return pending.location
    }
    /// The position this device last recorded for that edition, confirmed or not.
    func lastEbookLocation(textID: String, source: String) -> String? {
        guard let last = value(PendingPosition.self, for: "ebook-position/\(textID)"), Self.sameEdition(last.source, source) else { return nil }
        return last.location
    }
    private struct StoredReadingSpot: Codable {
        let source: String
        let spot: PDFReadingSpot
    }
    func recordReadingSpot(textID: String, source: String, spot: PDFReadingSpot) {
        if let descriptor = value(EbookDescriptor.self, for: "ebook/\(textID)"),
           !Self.sameEdition(MobileClient.bookSource(descriptor.url), source) { return }
        save(StoredReadingSpot(source: source, spot: spot), for: "pdf-spot/\(textID)")
    }
    func readingSpot(textID: String, source: String) -> PDFReadingSpot? {
        guard let stored = value(StoredReadingSpot.self, for: "pdf-spot/\(textID)"), Self.sameEdition(stored.source, source) else { return nil }
        return stored.spot
    }
    func ebookLocation(_ descriptor: EbookDescriptor, textID: String) -> String? {
        pendingEbookLocation(textID: textID, source: MobileClient.bookSource(descriptor.url)) ?? descriptor.location
    }
    func syncEbookPosition(textID: String, client: MobileClient) async throws {
        guard syncingPositions.insert(textID).inserted else { return }
        defer { syncingPositions.remove(textID) }
        let key = "ebook-position/\(textID)"
        while let pending = value(PendingPosition.self, for: key), pending.synced != true {
            // A position from another edition stays unsent; the next position recorded replaces it.
            if let descriptor = value(EbookDescriptor.self, for: "ebook/\(textID)"),
               !Self.sameEdition(MobileClient.bookSource(descriptor.url), pending.source) { return }
            try requireOnline()
            try await client.saveRemoteEbookPosition(textID: textID, location: pending.location)
            guard value(PendingPosition.self, for: key) == pending else { continue }
            if let current = value(EbookDescriptor.self, for: "ebook/\(textID)"),
               Self.sameEdition(MobileClient.bookSource(current.url), pending.source) {
                updateEbookLocation(textID: textID, location: pending.location)
            }
            save(PendingPosition(source: pending.source, location: pending.location, synced: true), for: key)
        }
    }
    public func saveEbookBookmark(textID: String, bookmark: EbookBookmark) {
        guard let book = value(EbookDescriptor.self, for: "ebook/\(textID)") else { return }
        var bookmarks = book.bookmarks
        if let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) { bookmarks[index] = bookmark }
        else { bookmarks.append(bookmark) }
        save(EbookDescriptor(text: book.text, library: book.library, url: book.url, format: book.format,
                             expiresAt: book.expiresAt, location: book.location, bookmarks: bookmarks,
                             outlineRevision: book.outlineRevision, sourceVersion: book.sourceVersion), for: "ebook/\(textID)")
    }
    public func removeEbookBookmark(textID: String, bookmarkID: Int) {
        guard let book = value(EbookDescriptor.self, for: "ebook/\(textID)") else { return }
        save(EbookDescriptor(text: book.text, library: book.library, url: book.url, format: book.format,
                             expiresAt: book.expiresAt, location: book.location,
                             bookmarks: book.bookmarks.filter { $0.id != bookmarkID }, outlineRevision: book.outlineRevision, sourceVersion: book.sourceVersion), for: "ebook/\(textID)")
    }
    private struct HighlightEdit: Codable, Sendable {
        var textID: String
        var bookmark: EbookBookmark
        var remoteID: Int?
        var removed: Bool
        var revision = UUID()
        var dirty = true
    }
    private var highlightEdits: [HighlightEdit] {
        get { value([HighlightEdit].self, for: "highlight-edits") ?? [] }
        set { save(newValue, for: "highlight-edits") }
    }
    public func editHighlight(textID: String, bookmark: EbookBookmark, removed: Bool = false) {
        guard !closed else { return }
        var edits = highlightEdits
        let index = edits.firstIndex { $0.textID == textID && $0.bookmark.id == bookmark.id }
        let edit = HighlightEdit(textID: textID, bookmark: bookmark,
                                 remoteID: index.flatMap { edits[$0].remoteID } ?? (bookmark.id > 0 ? bookmark.id : nil), removed: removed)
        if let index { edits[index] = edit } else { edits.append(edit) }
        highlightEdits = edits
        if removed { removeEbookBookmark(textID: textID, bookmarkID: bookmark.id) }
        else { saveEbookBookmark(textID: textID, bookmark: bookmark) }
    }
    public func integrateHighlights(_ remote: EbookDescriptor, textID: String, baseline: Int) -> EbookDescriptor {
        if version(for: "ebook/\(textID)") != baseline,
           let cached = value(EbookDescriptor.self, for: "ebook/\(textID)") { return cached }
        let result = overlayHighlights(remote, textID: textID)
        save(result, for: "ebook/\(textID)")
        return result
    }
    public func overlayHighlights(_ book: EbookDescriptor, textID: String) -> EbookDescriptor {
        var bookmarks = book.bookmarks
        for edit in highlightEdits where edit.textID == textID {
            bookmarks.removeAll { $0.id == edit.bookmark.id || $0.id == edit.remoteID }
            if !edit.removed { bookmarks.append(edit.bookmark) }
        }
        return EbookDescriptor(text: book.text, library: book.library, url: book.url, format: book.format,
                               expiresAt: book.expiresAt, location: book.location, bookmarks: bookmarks,
                               outlineRevision: book.outlineRevision, sourceVersion: book.sourceVersion)
    }
    public func syncHighlights(client: MobileClient) async throws {
        guard !syncingHighlights, !closed else { return }
        syncingHighlights = true
        defer { syncingHighlights = false }
        while let edit = highlightEdits.first(where: { $0.dirty }) {
            try requireOnline()
            var remoteID = edit.remoteID
            if remoteID == nil {
                // Recover a create whose response was lost before attempting another insert.
                let remote = try await client.remoteEbook(textID: edit.textID)
                remoteID = remote.bookmarks.first { $0.quote == edit.bookmark.quote && $0.location == edit.bookmark.location }?.id
            }
            if edit.removed {
                if let remoteID {
                    let remote = try await client.remoteEbook(textID: edit.textID)
                    if remote.bookmarks.contains(where: { $0.id == remoteID }) {
                        try await client.deleteRemoteHighlight(textID: edit.textID, bookmarkID: remoteID)
                    }
                }
            } else {
                remoteID = try await client.saveRemoteHighlight(textID: edit.textID, bookmark: edit.bookmark, remoteID: remoteID).id
            }
            guard !closed else { return }
            var edits = highlightEdits
            if let index = edits.firstIndex(where: { $0.textID == edit.textID && $0.bookmark.id == edit.bookmark.id }) {
                edits[index].remoteID = remoteID
                if edits[index].revision == edit.revision { edits[index].dirty = false }
                highlightEdits = edits
            }
        }
    }
    public func close(preservingData: Bool = false) {
        closed = true; online = false
        if !preservingData {
            manifest = Manifest()
            try? FileManager.default.removeItem(at: directory)
        }
        notify(); for listener in listeners.values { listener.finish() }; listeners.removeAll()
    }
    public func purge() throws {
        close(preservingData: true)
        manifest = Manifest()
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }
}
