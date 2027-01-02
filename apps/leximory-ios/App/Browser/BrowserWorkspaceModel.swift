import CryptoKit
import ImageIO
import SwiftUI
import WebKit
import LeximoryCore

enum BrowserWorkspaceFailure {
    case openText(CatalogText), openArticle(TextID), archiveFolder(CatalogLibrary)
    case openFile(oversized: Bool), guestEbookTooLarge, savePDF(oversized: Bool)
    var dismissal: String { if case .savePDF(true) = self { String(localized: "好") } else { String(localized: "取消") } }

    var title: String {
        switch self {
        case .openText(let text): text.format == "ebook" ? String(localized: "未能打开电子书") : text.format == "bookmark" ? String(localized: "未能打开书签") : String(localized: "未能打开文章")
        case .openArticle: String(localized: "未能打开文章")
        case .archiveFolder: String(localized: "未能更新文件夹")
        case .openFile, .guestEbookTooLarge: String(localized: "未能打开电子书")
        case .savePDF: String(localized: "未能保存 PDF")
        }
    }
    var message: String {
        switch self {
        case .openText, .openArticle: String(localized: "请稍后重试。")
        case .archiveFolder: String(localized: "更改尚未完成，请重试。")
        case .openFile(let oversized):
            oversized ? BrowserEbookFile.oversizedMessage : String(localized: "请选择有效的 EPUB 或 PDF 文件")
        case .guestEbookTooLarge: String(localized: "电子书超过 4.5 MB，提高上限至 15 MB 请升级")
        case .savePDF(let oversized): oversized ? BrowserEbookFile.oversizedMessage : String(localized: "请稍后重试。")
        }
    }
}

struct WebResource {
    let url: URL
    var bookmarkID: String?
    var item: WKBackForwardListItem?
    var offset: CGFloat?
    /// The tab this page belongs to. Links followed from a page stay in its tab.
    var tabID = UUID()
}

private struct RecentReading: Codable {
    var ids: [String] = []
    var texts: [CatalogText] = []
    var libraryNames: [String: String]? = nil
}

struct HiddenHomeRecents: Codable {
    var textIDs: Set<String> = []
    var webpageURLs: Set<URL> = []
}

struct RecentWebpage: Codable, Equatable, Identifiable {
    let url: URL
    var title: String? = nil
    var bookmarkID: String? = nil
    var faviconURL: URL? = nil
    var previewImageURL: URL? = nil
    var iconURL: URL? {
        if let faviconURL { return faviconURL }
        var origin = URLComponents(url: url, resolvingAgainstBaseURL: false)
        origin?.path = "/favicon.ico"; origin?.query = nil; origin?.fragment = nil
        return origin?.url
    }
    var id: URL { url }
    var displayTitle: String { Self.normalizedTitle(title) ?? String(localized: "网页") }
    static func normalizedTitle(_ title: String?) -> String? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title
    }
}

struct BrowserWebVisit: Codable, Equatable {
    var page: RecentWebpage
    var visitedAt: Date
    static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    func isRecent(at now: Date) -> Bool {
        visitedAt > now.addingTimeInterval(-Self.lifetime) && visitedAt <= now
    }
}

enum BrowserAddressMatch: Identifiable {
    case text(CatalogText)
    case webpage(RecentWebpage)

    var id: String {
        switch self {
        case .text(let text): text.id
        case .webpage(let page): "webpage:" + page.url.absoluteString
        }
    }
    var title: String {
        switch self {
        case .text(let text): text.title
        case .webpage(let page): RecentWebpage.normalizedTitle(page.title) ?? page.url.absoluteString
        }
    }
    @MainActor var webpageURL: URL? {
        switch self {
        case .text(let text): text.bookmarkURL.flatMap(TextBrowserModel.address)
        case .webpage(let page): page.url
        }
    }
}

struct BrowserHomePin: Codable, Equatable, Identifiable {
    enum Destination: Codable, Equatable {
        case webpage(URL, bookmarkID: String? = nil)
        case document(CatalogText)
    }
    let id: UUID
    var title: String
    var destination: Destination
    var faviconURL: URL? = nil
    var faviconData: Data? = nil
    var iconURL: URL? {
        guard case .webpage(let url, _) = destination else { return nil }
        if let faviconURL { return faviconURL }
        var origin = URLComponents(url: url, resolvingAgainstBaseURL: false)
        origin?.path = "/favicon.ico"
        origin?.query = nil
        origin?.fragment = nil
        return origin?.url
    }
    var symbol: String {
        switch destination {
        case .webpage: "globe"
        case .document(let text): text.format == "ebook" ? "book.closed" : "doc.text"
        }
    }
}

enum BrowserResource {
    case home, bookmarks, review
    case reviewSession(ReviewModel)
    case web(WebResource)
    case document(RemoteDocument)
}

struct BrowserEntry: Identifiable {
    let id = UUID()
    var resource: BrowserResource
    @MainActor var title: String {
        switch resource {
        case .home: "Leximory"
        case .bookmarks: String(localized: "我的书签")
        case .review: String(localized: "每日复习")
        case .reviewSession(let model):
            String(localized: "\(model.selection.date.split(separator: "-").suffix(2).joined(separator: "/")) 每日复习")
        case .web(let page): page.item?.title ?? BrowserAddressDisplay.host(page.url) ?? String(localized: "网页")
        case .document(let document): document.text.title
        }
    }
    var symbol: String {
        switch resource {
        case .home: "house"
        case .bookmarks: "bookmark"
        case .review, .reviewSession: ReviewStyle.symbol
        case .web: "globe"
        case .document(let document): document.text.format == "ebook" ? "book.closed" : "doc.text"
        }
    }
    var textID: String? { if case .document(let document) = resource { document.text.id } else { nil } }
    /// Every text, ebook and webpage the reader opens is a tab; Home, My Bookmarks and review are places.
    var tabID: String? {
        switch resource {
        case .web(let page): "web/" + page.tabID.uuidString
        case .document(let document): "text/" + document.text.id
        default: nil
        }
    }
    /// Entries for the same destination, so closing a tab can merge the runs it leaves in history.
    var destination: String {
        switch resource {
        case .home: "home"
        case .bookmarks: "bookmarks"
        case .review: "review"
        case .reviewSession(let model): "review/" + model.selection.id
        case .web(let page): "web/" + page.tabID.uuidString + "/" + page.url.absoluteString
        case .document(let document): "text/" + document.text.id
        }
    }
    var isReviewLawn: Bool { if case .reviewSession = resource { true } else { false } }
    var isWeb: Bool { if case .web = resource { true } else { false } }
}

/// A successful UIKit or WebKit capture can still contain only paper and browser controls.
enum TabPreviewContent {
    nonisolated static func isVisible(_ image: CGImage) -> Bool {
        let width = 128, height = 160
        var pixels = [UInt8](repeating: 255, count: width * height)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            // Ignore the status bar, bottom toolbar and scroll indicators. A single line of
            // type is enough, but a solid fill or a horizontal divider is not.
            var detailedRows = 0
            for row in 10..<132 {
                let start = row * width
                let line = bytes[(start + 4)..<(start + width - 4)]
                if Int(line.max() ?? 0) - Int(line.min() ?? 0) > 12 {
                    detailedRows += 1
                    if detailedRows >= 2 { return true }
                }
            }
            return false
        }
    }

    nonisolated static func read(_ file: URL) -> Data? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 384]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              isVisible(image) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return data
    }
}

/// An open resource. It stays open, apart from Back and Forward, until the reader closes it.
struct BrowserTab: Identifiable {
    let id: String
    var resource: BrowserResource
    var needsDocumentLoad = false
    var isWeb: Bool { if case .web = resource { true } else { false } }
    @MainActor var title: String { BrowserEntry(resource: resource).title }
}

private enum SavedBrowserTab: Codable {
    case web(id: UUID, url: URL, bookmarkID: String?, offset: CGFloat?)
    case document(RemoteDocument)

    init?(_ tab: BrowserTab, localOnly: Bool) {
        switch tab.resource {
        case .web(let page) where ["https", "http"].contains(page.url.scheme?.lowercased() ?? ""):
            self = .web(id: page.tabID, url: page.url, bookmarkID: page.bookmarkID, offset: page.offset)
        case .document(let details) where !localOnly:
            self = .document(details.metadataOnly)
        default: return nil
        }
    }

    var tab: BrowserTab {
        switch self {
        case let .web(id, url, bookmarkID, offset):
            let page = WebResource(url: url, bookmarkID: bookmarkID, offset: offset, tabID: id)
            return BrowserTab(id: "web/" + id.uuidString, resource: .web(page))
        case .document(let details):
            return BrowserTab(id: "text/" + details.text.id, resource: .document(details), needsDocumentLoad: true)
        }
    }
}

enum AnnotationActivityState: String, Codable { case pending, ready, failed }
struct AnnotationPoll {
    /// Stop checking an article that has stayed pending this long.
    static let giveUpAfter: TimeInterval = 10 * 60
    var started: Date
    var checked: Date?
    var attempts = 0
    static func interval(after attempts: Int, visible: Bool) -> TimeInterval {
        if visible { return min(8, 3 + Double(attempts) / 2) }
        return min(60, 5 * pow(2, Double(max(0, attempts - 1))))
    }
}
struct AnnotationActivity: Identifiable, Codable {
    var text: CatalogText
    var state: AnnotationActivityState
    var seen = false
    var id: String { text.id }
}

@MainActor @Observable final class BrowserWorkspaceModel {
    static let maximumAddressMatches = 5
    let client: MobileClient
    let localOnly: Bool
    private(set) var browser = TextBrowserModel()
    private(set) var homePins: [BrowserHomePin] = []
    private(set) var pinMutationRevision = 0
    @ObservationIgnored private var pinSync = HomePinSyncState()
    @ObservationIgnored private let pinDefaults: UserDefaults
    @ObservationIgnored private let pinPersistence: HomePinPersistence
    @ObservationIgnored private var guestPinGeneration: UUID?
    @ObservationIgnored private var syncingPins = false
    private var pinSyncKey: String { "browser.pin-sync." + client.webURL.absoluteString + "." + namespace }
    private(set) var pinImages: [URL: UIImage] = [:]
    private(set) var recentImages: [URL: UIImage] = [:]
    private(set) var hiddenHomeRecents = HiddenHomeRecents()
    private(set) var recentWebpages: [RecentWebpage] = []
    private(set) var webVisits: [BrowserWebVisit] = []
    private var recentReading = RecentReading()
    private var historyStorage = ResourceHistory(home: BrowserEntry(resource: .home))
    /// One Back and Forward sequence across every resource. Whatever it shows becomes or updates a tab.
    private(set) var history: ResourceHistory<BrowserEntry> {
        get { historyStorage }
        set {
            if let id = historyStorage.current.tabID, id != newValue.current.tabID {
                captureLeavingReader?(id)
            }
            historyStorage = newValue
            adoptCurrentTab()
        }
    }
    @ObservationIgnored var captureLeavingReader: ((String) -> Void)?
    /// Open resources in the order they were opened.
    private(set) var tabs: [BrowserTab] = [] {
        didSet { saveTabs() }
    }
    private var tabsKey: String { "browser.tabs." + client.webURL.absoluteString + "." + namespace }
    private func saveTabs() {
        guard !namespace.isEmpty else { return }
        let saved = tabs.compactMap { SavedBrowserTab($0, localOnly: localOnly) }
        if saved.isEmpty { pinDefaults.removeObject(forKey: tabsKey) }
        else if let data = try? JSONEncoder().encode(saved) { pinDefaults.set(data, forKey: tabsKey) }
    }
    /// Keep JPEGs out of defaults. Order reads, writes and deletions across workspace launches.
    private static let snapshotQueue = DispatchQueue(label: "leximory.tab-previews", qos: .utility)
    @ObservationIgnored private var snapshotRequests: [String: UUID] = [:]

    private static var deletedPreviewDirectories: Set<URL> = []

    static func previewDirectory(origin: URL, namespace: String) -> URL {
        let key = origin.absoluteString + "/" + namespace
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.cachesDirectory.appending(path: "AccountTabPreviews", directoryHint: .isDirectory)
            .appending(path: name, directoryHint: .isDirectory)
    }

    static func purgePreviews(origin: URL, namespace: String) async throws {
        let directory = previewDirectory(origin: origin, namespace: namespace)
        deletedPreviewDirectories.insert(directory)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            snapshotQueue.async {
                continuation.resume(with: Result {
                    // Older flat, hashed filenames cannot be attributed to individual accounts.
                    for url in [directory, URL.cachesDirectory.appending(path: "TabPreviews")] {
                        do { try FileManager.default.removeItem(at: url) }
                        catch CocoaError.fileNoSuchFile { continue }
                    }
                })
            }
        }
    }

    private func snapshotFile(_ tab: BrowserTab) -> URL? {
        guard !namespace.isEmpty, SavedBrowserTab(tab, localOnly: localOnly) != nil else { return nil }
        let directory = Self.previewDirectory(origin: client.webURL, namespace: namespace)
        guard !Self.deletedPreviewDirectories.contains(directory) else { return nil }
        let key = tabsKey + "/" + BrowserEntry(resource: tab.resource).destination
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name + ".jpg")
    }

    private func loadSnapshot(for id: String, work: @escaping @Sendable () -> Data?) {
        let request = UUID()
        snapshotRequests[id] = request
        Self.snapshotQueue.async { [weak self] in
            let data = work()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.snapshotRequests[id] == request else { return }
                self.snapshotRequests[id] = nil
                if let data { self.tabSnapshots[id] = data }
            }
        }
    }

    private nonisolated static func legacyFile(for file: URL) -> URL {
        URL.cachesDirectory.appending(path: "TabPreviews").appending(path: file.lastPathComponent)
    }

    private func restoreSnapshots() {
        for tab in tabs {
            guard let file = snapshotFile(tab) else { continue }
            loadSnapshot(for: tab.id) {
                if let data = TabPreviewContent.read(file) { return data }
                // Only migrate the exact account, origin and destination saved in this workspace.
                let legacy = Self.legacyFile(for: file)
                guard let data = TabPreviewContent.read(legacy) else { return nil }
                let manager = FileManager.default
                try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? manager.moveItem(at: legacy, to: file)
                return data
            }
        }
    }

    private func discardSnapshots(_ removed: [BrowserTab]) {
        for tab in removed {
            snapshotRequests[tab.id] = nil
            tabSnapshots[tab.id] = nil
            if let file = snapshotFile(tab) {
                Self.snapshotQueue.async {
                    try? FileManager.default.removeItem(at: file)
                    try? FileManager.default.removeItem(at: Self.legacyFile(for: file))
                }
            }
        }
    }

    private(set) var tabSnapshots: [String: Data] = [:]
    /// Bumped when a text's reader must start over, so its retained view is rebuilt.
    private(set) var readerGenerations: [String: Int] = [:]
    private(set) var libraries: [CatalogLibrary] = []
    private(set) var archivingLibraries: Set<String> = []
    private(set) var texts: [String: [CatalogText]] = [:]
    var folderFailures: Set<String> = []
    private(set) var activities: [AnnotationActivity] = []
    private(set) var documents: [String: RemoteDocument] = [:]
    private(set) var recentlyOpened: [String: FixtureArticle] = [:]
    private(set) var reviewProgress: [String: ReviewDay.Progress] = [:]
    var openFolderID: String?
    var error: BrowserWorkspaceFailure?
    var loading = true
    var opening = false
    var completionID: String?
    var ebookReader: EbookReaderState?
    var ebookTextID: String?
    @ObservationIgnored private var restoringWeb = false
    @ObservationIgnored private var openRequest = UUID() { didSet { restoringTabID = nil } }
    @ObservationIgnored private var restoringTabID: String?
    @ObservationIgnored private let namespace: String
    /// When each pending article was first and last checked this session, and how often.
    @ObservationIgnored private var pollSchedule: [String: AnnotationPoll] = [:]
    @ObservationIgnored private var catalogRequest = UUID()
    @ObservationIgnored private var catalogMutation = 0
    @ObservationIgnored private var folderRequests: [String: UUID] = [:]
    var current: BrowserEntry { history.current }
    var addressLabel: String {
        if let id = current.textID { return documents[id]?.text.title ?? current.title }
        if case .web(let page) = current.resource {
            let liveURL = page.item != nil && page.item === browser.web.backForwardList.currentItem ? browser.url : nil
            return BrowserAddressDisplay.host(liveURL ?? page.url) ?? String(localized: "网页")
        }
        return current.title
    }
    var readyCount: Int { activities.filter { $0.state == .ready && !$0.seen }.count }
    var hasPending: Bool { activities.contains { $0.state == .pending } }
    var writableFolders: [CatalogLibrary] { libraries.filter { $0.owned && !$0.shadow } }
    var addressSearchFolders: [CatalogLibrary] { libraries.filter { !$0.archived && !$0.shadow } }
    func addressMatches(_ query: String, limit: Int, now: Date = Date()) -> [BrowserAddressMatch] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, limit > 0 else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let needle = query.folding(options: options, locale: .current)
        func score(_ value: String) -> (Int, Int, Int)? {
            let value = value.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: options, locale: .current)
            guard let range = value.range(of: needle) else { return nil }
            let offset = value.distance(from: value.startIndex, to: range.lowerBound)
            return (value == needle ? 0 : offset == 0 ? 1 : 2, offset, value.count)
        }
        var matches: [(entry: BrowserAddressMatch, rank: Int, offset: Int, length: Int, order: Int)] = []
        var seen = Set<String>()
        for folder in addressSearchFolders {
            for text in texts[folder.id] ?? [] where text.libraryId == folder.id {
                guard let rank = score(text.title), seen.insert(text.id).inserted else { continue }
                matches.append((.text(text), rank.0, rank.1, rank.2, matches.count))
            }
        }
        for visit in webVisits where visit.isRecent(at: now) {
            let page = visit.page
            let fields = [page.title, BrowserAddressDisplay.host(page.url), BrowserAddressDisplay.editable(page.url)].compactMap { $0 }
            guard let rank = fields.compactMap(score).min(by: { $0 < $1 }) else { continue }
            matches.append((.webpage(page), rank.0, rank.1, rank.2, matches.count))
        }
        var seenURLs = Set<URL>()
        return Array(matches.sorted {
            ($0.rank, $0.offset, $0.length, $0.order) < ($1.rank, $1.offset, $1.length, $1.order)
        }.compactMap { match -> BrowserAddressMatch? in
            if let url = match.entry.webpageURL, !seenURLs.insert(url).inserted { return nil }
            return match.entry
        }.prefix(min(limit, Self.maximumAddressMatches)))
    }
    func openAddressMatch(_ match: BrowserAddressMatch) async {
        switch match {
        case .text(let text): await open(text)
        case .webpage(let page): openURL(page.url, bookmarkID: page.bookmarkID)
        }
    }
    func prepareAddressSearch(online: Bool) async {
        guard !localOnly else { return }
        for folder in addressSearchFolders {
            guard !Task.isCancelled else { return }
            await loadFolder(folder, online: online, reportsFailure: false)
        }
    }
    var recentTexts: [CatalogText] {
        let all = Array(texts.values.joined())
        let ids = recentReading.ids + libraries.compactMap { recentlyOpened[$0.id]?.id.rawValue }
        var seen = Set<String>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return all.first { $0.id == id } ?? recentReading.texts.first { $0.id == id }
        }
    }
    init(client: MobileClient, namespace: String, now: Date = Date(), localOnly: Bool = false, pinDefaults: UserDefaults = .standard) {
        self.client = client; self.namespace = namespace; self.localOnly = localOnly
        self.pinDefaults = pinDefaults
        pinPersistence = HomePinPersistence(origin: client.webURL, defaults: pinDefaults)
        if let data = pinDefaults.data(forKey: "browser.pin-sync." + client.webURL.absoluteString + "." + namespace),
           let saved = try? JSONDecoder().decode(HomePinSyncState.self, from: data) { pinSync = saved }
        if let data = UserDefaults.standard.data(forKey: "browser.hidden-home-recents." + namespace),
           let hidden = try? JSONDecoder().decode(HiddenHomeRecents.self, from: data) { hiddenHomeRecents = hidden }
        let readingKey = "browser.recent." + namespace
        if let data = UserDefaults.standard.data(forKey: readingKey),
           let saved = try? JSONDecoder().decode(RecentReading.self, from: data) {
            var seen = Set<String>()
            recentReading.ids = Array(saved.ids.filter { seen.insert($0).inserted }.prefix(5))
            recentReading.texts = saved.texts.filter { seen.contains($0.id) }
            recentReading.libraryNames = saved.libraryNames
        } else {
            recentReading.ids = UserDefaults.standard.stringArray(forKey: readingKey)
                ?? UserDefaults.standard.string(forKey: readingKey).map { [$0] } ?? []
        }
        if let data = UserDefaults.standard.data(forKey: "browser.recent-web." + namespace) {
            let pages = (try? JSONDecoder().decode([RecentWebpage].self, from: data))
                ?? (try? JSONDecoder().decode(RecentWebpage.self, from: data)).map { [$0] } ?? []
            var seen = Set<URL>()
            recentWebpages = Array(pages.filter { TextBrowserModel.address($0.url.absoluteString) != nil && seen.insert($0.url).inserted }.prefix(1))
        }
        if let data = UserDefaults.standard.data(forKey: "browser.web-history." + namespace),
           let saved = try? JSONDecoder().decode([BrowserWebVisit].self, from: data) {
            var seen = Set<URL>()
            webVisits = saved.sorted { $0.visitedAt > $1.visitedAt }.filter {
                $0.isRecent(at: now) && TextBrowserModel.address($0.page.url.absoluteString) != nil && seen.insert($0.page.url).inserted
            }
            persistWebVisits()
        }
        if let data = UserDefaults.standard.data(forKey: "recent-access." + namespace),
           let saved = try? JSONDecoder().decode([String: FixtureArticle].self, from: data) { recentlyOpened = saved }
        if let data = UserDefaults.standard.data(forKey: "browser.annotations." + namespace),
           let saved = try? JSONDecoder().decode([AnnotationActivity].self, from: data) { activities = saved }
        if localOnly {
            let guest = pinPersistence.guestPins(namespace: namespace)
            homePins = guest.pins; guestPinGeneration = guest.generation
        } else {
            homePins = pinPersistence.accountPins(namespace)
            pinSync.seed(homePins.enumerated().map { cloudPin($0.element, order: $0.offset) })
            let claimed = pinPersistence.claimGuestPins(account: namespace)
            pinSync.importPins(claimed.enumerated().map { cloudPin($0.element, order: $0.offset) })
            var destinations = Set(homePins.map(\.destinationIdentity))
            homePins += claimed.filter { destinations.insert($0.destinationIdentity).inserted }
            if persistPinSync() {
                applyCloudPins()
                pinPersistence.completeGuestClaim(account: namespace)
            }
        }
        for pin in homePins {
            if let url = pin.iconURL, let data = pin.faviconData, let image = UIImage(data: data) { pinImages[url] = image }
        }
        if !namespace.isEmpty, let data = pinDefaults.data(forKey: tabsKey),
           let saved = try? JSONDecoder().decode([SavedBrowserTab].self, from: data) {
            tabs = saved.map(\.tab)
            restoreSnapshots()
        }
        connectBrowser()
    }
    var currentPin: BrowserHomePin? {
        let destination: BrowserHomePin.Destination
        let title: String
        switch current.resource {
        case .web(let page):
            let url = page.url
            destination = .webpage(url, bookmarkID: page.bookmarkID)
            title = (browser.url == url ? RecentWebpage.normalizedTitle(browser.title) : nil) ?? BrowserAddressDisplay.host(url) ?? String(localized: "网页")
        case .document(let document):
            destination = .document(document.text)
            title = document.text.title
        default: return nil
        }
        let candidate = BrowserHomePin(id: UUID(), title: title, destination: destination)
        return homePins.first { $0.destinationIdentity == candidate.destinationIdentity } ?? candidate
    }
    func savePin(_ pin: BrowserHomePin) {
        guard !pin.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var pin = pin
        if !homePins.contains(where: { $0.id == pin.id }),
           let existing = homePins.first(where: { $0.destinationIdentity == pin.destinationIdentity }) {
            pin = BrowserHomePin(id: existing.id, title: pin.title, destination: pin.destination,
                faviconURL: pin.faviconURL, faviconData: pin.faviconData)
        }
        if let index = homePins.firstIndex(where: { $0.id == pin.id }) {
            let existing = homePins[index]
            if existing.destination == pin.destination, pin.faviconURL == nil { pin.faviconURL = existing.faviconURL }
            pin.faviconData = existing.iconURL == pin.iconURL ? existing.faviconData ?? pin.faviconData : nil
            homePins[index] = pin
        } else { homePins.append(pin) }
        persistPins()
        stagePin(pin)
        if case .webpage(let url, _) = pin.destination, browser.url == url {
            let browser = browser
            let navigation = browser.navigationID
            Task { [weak self] in
                let value = try? await browser.web.callAsyncJavaScript("""
                    const icon = document.querySelector('link[rel~="apple-touch-icon"]')
                        || document.querySelector('link[rel~="icon"]');
                    return icon ? icon.href : null;
                    """, arguments: [:], in: nil, contentWorld: .defaultClient)
                guard let self, browser.navigationID == navigation,
                      let address = value as? String, let iconURL = TextBrowserModel.address(address),
                      let index = self.homePins.firstIndex(where: { $0.id == pin.id && $0.destination == pin.destination }) else { return }
                if self.homePins[index].iconURL != iconURL { self.homePins[index].faviconData = nil }
                self.homePins[index].faviconURL = iconURL
                self.persistPins()
                self.stagePin(self.homePins[index])
            }
        }
    }
    func cachePinIcons(load: ((URL) async throws -> UIImage)? = nil) async {
        for pin in homePins {
            guard !Task.isCancelled else { return }
            guard let url = pin.iconURL, pinImages[url] == nil else { continue }
            do {
                let image: UIImage
                if let load { image = try await load(url) }
                else { image = try await ReaderImage.load(url, store: client.localStore) }
                guard !Task.isCancelled,
                      let index = homePins.firstIndex(where: { $0.id == pin.id && $0.iconURL == url }) else { continue }
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                let size = CGSize(width: 96, height: 96)
                let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    let scale = min(size.width / max(1, image.size.width), size.height / max(1, image.size.height))
                    let width = image.size.width * scale, height = image.size.height * scale
                    image.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
                }
                guard let data = thumbnail.pngData() else { continue }
                pinImages[url] = thumbnail
                homePins[index].faviconData = data
                persistPins()
            } catch {
                // Keep the resource icon. Icon failures never interrupt browsing.
            }
        }
    }
    func hideRecentText(_ text: CatalogText) {
        hiddenHomeRecents.textIDs.insert(text.id)
        persistHiddenHomeRecents()
    }
    func hideRecentWebpage(_ page: RecentWebpage) {
        hiddenHomeRecents.webpageURLs.insert(page.url)
        persistHiddenHomeRecents()
    }
    private func persistHiddenHomeRecents() {
        if let data = try? JSONEncoder().encode(hiddenHomeRecents) {
            UserDefaults.standard.set(data, forKey: "browser.hidden-home-recents." + namespace)
        }
    }
    private func restoreHomeRecent(textID: String? = nil, webpageURL: URL? = nil) {
        let removedText = textID.flatMap { hiddenHomeRecents.textIDs.remove($0) }
        let removedWebpage = webpageURL.flatMap { hiddenHomeRecents.webpageURLs.remove($0) }
        if removedText != nil || removedWebpage != nil { persistHiddenHomeRecents() }
    }
    func deletePin(_ pin: BrowserHomePin) {
        stagePin(pin, deleted: true)
        homePins.removeAll { $0.destinationIdentity == pin.destinationIdentity }
        let retainedURLs = Set(homePins.compactMap(\.iconURL))
        pinImages = pinImages.filter { retainedURLs.contains($0.key) }
        persistPins()
    }
    func openPin(_ pin: BrowserHomePin) async {
        switch pin.destination {
        case .webpage(let url, let bookmarkID): openURL(url, bookmarkID: bookmarkID)
        case .document(let text): await open(text)
        }
    }
    private func persistPins() {
        if localOnly, let generation = guestPinGeneration {
            pinPersistence.saveGuestPins(homePins, namespace: namespace, generation: generation)
        } else if !localOnly { pinPersistence.saveAccountPins(homePins, account: namespace) }
    }
    private func cloudPin(_ pin: BrowserHomePin, order: Int) -> HomePin {
        let destination: HomePinDestination
        switch pin.destination {
        case .webpage(let url, let bookmarkID): destination = .webpage(url: url.absoluteString, bookmarkId: bookmarkID)
        case .document(let text): destination = .document(text: text)
        }
        return HomePin(id: pin.id.uuidString.lowercased(), title: pin.title, destination: destination,
            faviconURL: pin.faviconURL?.absoluteString, sortOrder: order)
    }
    private func stagePin(_ pin: BrowserHomePin, deleted: Bool = false) {
        guard !localOnly else { return }
        pinSync.stage(cloudPin(pin, order: homePins.firstIndex(where: { $0.id == pin.id }) ?? homePins.count), deleted: deleted)
        persistPinSync(); applyCloudPins()
        pinMutationRevision += 1
    }
    @discardableResult private func persistPinSync() -> Bool {
        guard let data = try? JSONEncoder().encode(pinSync) else { return false }
        pinDefaults.set(data, forKey: pinSyncKey)
        return true
    }
    private func applyCloudPins() {
        let previous = Dictionary(uniqueKeysWithValues: homePins.map { ($0.id, $0) })
        homePins = pinSync.visible.compactMap { row in
            guard let id = UUID(uuidString: row.id) else { return nil }
            let destination: BrowserHomePin.Destination
            switch row.destination {
            case .webpage(let address, let bookmarkID):
                guard let url = TextBrowserModel.address(address) else { return nil }
                destination = .webpage(url, bookmarkID: bookmarkID)
            case .document(let text): destination = .document(text)
            }
            var pin = BrowserHomePin(id: id, title: row.title, destination: destination,
                faviconURL: row.faviconURL.flatMap(TextBrowserModel.address))
            if let old = previous[id], old.iconURL == pin.iconURL { pin.faviconData = old.faviconData }
            return pin
        }
        persistPins()
    }
    /// Returns false while local changes remain unsent, so the caller can retry later.
    @discardableResult func syncPins() async -> Bool {
        guard !localOnly else { return true }
        guard !syncingPins, !Task.isCancelled else { return false }
        syncingPins = true
        defer { syncingPins = false }
        do {
            let remote = try await client.allHomePins()
            try Task.checkCancellation()
            pinSync.receive(remote)
            persistPinSync(); applyCloudPins()
            for _ in 0..<3 {
                let pending = Array(pinSync.pending.values)
                guard !pending.isEmpty else { break }
                for change in pending {
                    try Task.checkCancellation()
                    guard pinSync.pending[change.id]?.revision == change.revision else { continue }
                    do {
                        let saved = try await client.saveHomePin(change)
                        try Task.checkCancellation()
                        pinSync.receive(saved)
                        persistPinSync(); applyCloudPins()
                    } catch {
                        try Task.checkCancellation()
                        // Retain this edit without holding up unrelated pins.
                    }
                }
            }
            return pinSync.pending.isEmpty
        } catch {
            // Keep local pins and queued changes; retry after a pause or when the workspace reconnects.
            return false
        }
    }
    private func connectBrowser() {
        browser.web.allowsBackForwardNavigationGestures = canSwipe(-1) || canSwipe(1)
        browser.web.search = { [weak self] query in self?.search(query) }
        browser.committed = { [weak self] item in self?.committed(item) }
        browser.historyChanged = { [weak self] in self?.synchronizeWebHistory() }
        browser.historyGesture = { [weak self] url in self?.handleWebGesture(url) ?? false }
        browser.navigationBegan = { [weak self] in
            guard let self, !restoringWeb else { return }
            rememberWebPosition()
        }
    }
    func visit(_ resource: BrowserResource, rememberingWebPosition: Bool = true) {
        openRequest = UUID(); opening = false
        if rememberingWebPosition {
            synchronizeWebHistory()
            rememberWebPosition()
        }
        history.visit(BrowserEntry(resource: resource))
        rememberCurrentReading()
        rememberCurrentWebpage()
        error = nil
    }
    private func adoptCurrentTab() {
        let entry = historyStorage.current
        guard let id = entry.tabID else { return }
        if let index = tabs.firstIndex(where: { $0.id == id }) {
            if case .web(let old) = tabs[index].resource, case .web(let page) = entry.resource, old.url != page.url {
                discardSnapshots([tabs[index]])
            }
            tabs[index] = BrowserTab(id: id, resource: entry.resource)
        }
        else { tabs.append(BrowserTab(id: id, resource: entry.resource)) }
    }
    var currentTabID: String? { current.tabID }
    func selectTab(_ id: String) {
        guard id != current.tabID, let tab = tabs.first(where: { $0.id == id }) else { return }
        switch tab.resource {
        case .web(let page):
            let enteringWeb = !current.isWeb
            visit(.web(page))
            show(page, enteringWeb: enteringWeb)
        case .document(let document) where tab.needsDocumentLoad:
            let request = UUID()
            openRequest = request
            Task { [weak self] in
                guard let self, openRequest == request, tabs.contains(where: { $0.id == id }) else { return }
                await open(document.text, restoring: id)
            }
        case .document(let document): visit(.document(documents[document.text.id] ?? document))
        default: break
        }
    }
    /// Selects the neighbouring tab, wrapping around, as Control-Tab does in Safari.
    func selectAdjacentTab(_ offset: Int) {
        guard !tabs.isEmpty else { return }
        let index = current.tabID.flatMap { id in tabs.firstIndex { $0.id == id } } ?? (offset > 0 ? -1 : 0)
        selectTab(tabs[(index + offset + tabs.count) % tabs.count].id)
    }
    /// Closes resources and removes them from Back and Forward. The page before them takes their place.
    func closeTabs(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        if let restoringTabID, ids.contains(restoringTabID) {
            openRequest = UUID(); opening = false; self.restoringTabID = nil
        }
        let leaving = current.tabID.map(ids.contains) ?? false
        let leavingWeb = leaving && current.isWeb
        if leaving { synchronizeWebHistory() }
        discardSnapshots(tabs.filter { ids.contains($0.id) })
        tabs.removeAll { ids.contains($0.id) }
        history.removeAll { $0.tabID.map(ids.contains) ?? false }
        history.removeConsecutiveDuplicates { $0.destination == $1.destination }
        guard leaving else { return }
        openRequest = UUID(); opening = false; error = nil
        if case .web(let page) = current.resource { show(page, enteringWeb: !leavingWeb) }
        else if leavingWeb { browser.web.stopLoading() }
        rememberCurrentWebpage()
        acknowledgeCurrent()
        rememberCurrentReading()
    }
    func closeTab(_ id: String) { closeTabs([id]) }
    func closeAllTabs() { closeTabs(Set(tabs.map(\.id))) }
    /// Wide enough for the overview's largest sheet at two pixels per point.
    static let snapshotPixels: CGFloat = 1100
    /// Keeps how a tab looks, scaled to its sheet and compressed away from the main thread.
    @discardableResult func setSnapshot(_ image: UIImage, for id: String) -> Bool {
        guard let tab = tabs.first(where: { $0.id == id }),
              let bitmap = image.cgImage, TabPreviewContent.isVisible(bitmap) else { return false }
        let limit = Self.snapshotPixels, file = snapshotFile(tab)
        loadSnapshot(for: id) {
            let pixels = image.size.width * image.scale
            let factor = min(1, limit / max(1, pixels))
            let format = UIGraphicsImageRendererFormat.preferred(); format.scale = 1
            let size = CGSize(width: (pixels * factor).rounded(), height: (image.size.height * image.scale * factor).rounded())
            let scaled = factor < 1 ? UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            } : image
            guard let data = scaled.jpegData(compressionQuality: 0.72) else { return nil }
            if let file {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                do {
                    try data.write(to: file, options: [.atomic, .completeFileProtection])
                    try? FileManager.default.removeItem(at: Self.legacyFile(for: file))
                } catch { return data }
            }
            return data
        }
        return true
    }
    /// Shows a webpage the history already holds, from WebKit's back list when it still has it.
    private func show(_ page: WebResource, enteringWeb: Bool) {
        restoringWeb = true
        if let item = page.item, browser.web.backForwardList.currentItem !== item {
            if enteringWeb { browser.concealPreviousPage() }
            if browser.go(to: item, offset: page.offset) == nil { browser.load(page.url, offset: page.offset) }
        }
        else if browser.web.url != page.url {
            if enteringWeb { browser.concealPreviousPage() }
            browser.load(page.url, offset: page.offset)
        }
        else {
            restoringWeb = false
            if let offset = page.offset { browser.restoreScrollPosition(offset) }
        }
    }
    func openReview(_ selection: ReviewSelection) {
        let existing = history.entries.compactMap { entry -> ReviewModel? in
            if case .reviewSession(let model) = entry.resource, model.selection == selection { return model }
            return nil
        }.first
        visit(.reviewSession(existing ?? ReviewModel(client: client, selection: selection)))
    }
    func updateReview(_ model: ReviewModel) {
        guard let snapshot = model.snapshot else { return }
        reviewProgress[model.selection.id] = .init(percentage: snapshot.percentage, conversationCompleted: snapshot.conversation?.status == .complete)
    }
    func go(_ distance: Int, rememberingWebPosition: Bool = true) {
        if distance < 0, case .reviewSession(let model) = current.resource, model.exercise != nil {
            model.exercise = nil
            return
        }
        if rememberingWebPosition {
            synchronizeWebHistory()
            rememberWebPosition()
        }
        let enteringWeb = !current.isWeb
        guard history.go(distance) else { return }
        openRequest = UUID(); opening = false; error = nil
        if case .web(let page) = current.resource { show(page, enteringWeb: enteringWeb) }
        rememberCurrentWebpage()
        acknowledgeCurrent()
        rememberCurrentReading()
    }
    /// A search opens its own tab, unless the address bar edits the webpage on screen.
    func search(_ query: String, inCurrentTab: Bool = false) {
        guard let url = TextBrowserModel.searchURL(query) else { return }
        if !current.isWeb { browser.concealPreviousPage() }
        visit(.web(webResource(url, bookmarkID: nil, inCurrentTab: inCurrentTab)))
        restoringWeb = true
        browser.load(url, animateSearch: true)
    }
    /// Opens a webpage in a new tab, or switches to the tab already showing it. The address bar passes
    /// `inCurrentTab` so editing the address of a webpage navigates that page, as in Safari.
    func openURL(_ url: URL, bookmarkID: String? = nil, inCurrentTab: Bool = false) {
        if !inCurrentTab || !current.isWeb, let tab = tabs.first(where: { tab in
            if case .web(let page) = tab.resource { return page.url == url }; return false
        }) {
            if tab.id != current.tabID { selectTab(tab.id) }
            return
        }
        if !current.isWeb { browser.concealPreviousPage() }
        visit(.web(webResource(url, bookmarkID: bookmarkID, inCurrentTab: inCurrentTab)))
        restoringWeb = true
        browser.load(url)
    }
    private func webResource(_ url: URL, bookmarkID: String?, inCurrentTab: Bool) -> WebResource {
        var page = WebResource(url: url, bookmarkID: bookmarkID)
        if inCurrentTab, case .web(let shown) = current.resource { page.tabID = shown.tabID }
        return page
    }
    private func synchronizeWebHistory() {
        let web = browser.web
        guard !web.isLoading, browser.error == nil,
              case .web(let page) = current.resource, let anchor = page.item,
              let item = web.backForwardList.currentItem else { return }
        if restoringWeb {
            guard anchor === item else { return }
            restoringWeb = false
        }
        guard anchor !== item || page.url != web.url else { return }
        committed(item)
    }
    private func committed(_ item: WKBackForwardListItem) {
        guard case .web(let page) = current.resource else { return }
        let url = browser.web.url ?? item.url
        if restoringWeb || page.item === item {
            restoringWeb = false
            let updated = WebResource(url: url, bookmarkID: page.bookmarkID, item: item, offset: page.offset, tabID: page.tabID)
            var entry = current; entry.resource = .web(updated); history.replaceCurrent(entry)
            rememberCurrentWebpage()
            return
        }
        if let index = history.entries.firstIndex(where: { entry in
            if case .web(let page) = entry.resource { return page.item === item }; return false
        }) { go(index - history.index, rememberingWebPosition: false); return }
        // A single-page app can add several entries before WebKit's observable URL changes.
        let backList = browser.web.backForwardList.backList
        if let anchor = backList.lastIndex(where: { $0 === page.item }) {
            for intermediate in backList.dropFirst(anchor + 1) {
                history.visit(BrowserEntry(resource: .web(WebResource(url: intermediate.url, item: intermediate, tabID: page.tabID))))
            }
        }
        visit(.web(WebResource(url: url, item: item, tabID: page.tabID)), rememberingWebPosition: false)
    }
    func rememberCurrentWebpage() {
        guard case .web(let page) = current.resource, page.item != nil else { return }
        restoreHomeRecent(textID: page.bookmarkID, webpageURL: page.url)
        let title = browser.url == page.url ? browser.title : page.item?.title
        let savedTitle = recentWebpages.first(where: { $0.url == page.url })?.title
            ?? webVisits.first(where: { $0.page.url == page.url })?.page.title
        let bookmarkTitle = recentTexts.first(where: { $0.id == page.bookmarkID })?.title
        var recent = RecentWebpage(url: page.url, title: RecentWebpage.normalizedTitle(title) ?? savedTitle ?? bookmarkTitle, bookmarkID: page.bookmarkID)
        let artwork = recentWebpages.first(where: { $0.url == page.url }) ?? webVisits.first(where: { $0.page.url == page.url })?.page
        recent.faviconURL = artwork?.faviconURL
        recent.previewImageURL = artwork?.previewImageURL
        recordWebVisit(recent)
        if !browser.loading { refreshRecentWebpageArtwork() }
        let pages = [recent]
        guard pages != recentWebpages else { return }
        recentWebpages = pages
        persistRecentWebpages()
    }
    private func refreshRecentWebpageArtwork() {
        guard case .web(let page) = current.resource, browser.url == page.url else { return }
        let browser = browser
        let navigation = browser.navigationID
        Task { [weak self] in
            let value = try? await browser.web.callAsyncJavaScript("""
                const image = document.querySelector('meta[property="og:image"]')?.content
                    || document.querySelector('meta[name="twitter:image"]')?.content;
                const icon = document.querySelector('link[rel~="apple-touch-icon"]')
                    || document.querySelector('link[rel~="icon"]');
                function resolve(value) {
                    try { return value ? new URL(value, document.baseURI).href : null; }
                    catch { return null; }
                }
                return {image: resolve(image), icon: resolve(icon?.getAttribute('href'))};
                """, arguments: [:], in: nil, contentWorld: .defaultClient)
            guard let self, self.browser === browser, browser.navigationID == navigation,
                  browser.url == page.url, let metadata = value as? [String: Any],
                  let index = self.recentWebpages.firstIndex(where: { $0.url == page.url }) else { return }
            var updated = self.recentWebpages[index]
            updated.faviconURL = (metadata["icon"] as? String).flatMap(TextBrowserModel.address)
            updated.previewImageURL = (metadata["image"] as? String).flatMap(TextBrowserModel.address)
            guard updated != self.recentWebpages[index] else { return }
            self.recentWebpages[index] = updated
            self.persistRecentWebpages()
            if let visit = self.webVisits.firstIndex(where: { $0.page.url == page.url }) {
                self.webVisits[visit].page = updated
                self.persistWebVisits()
            }
        }
    }
    func cacheRecentImages(load: ((URL) async throws -> UIImage)? = nil) async {
        let urls = recentWebpages.flatMap { [$0.iconURL, $0.previewImageURL].compactMap { $0 } }
        recentImages = recentImages.filter { urls.contains($0.key) }
        for url in urls where recentImages[url] == nil {
            guard !Task.isCancelled else { return }
            do {
                let image: UIImage
                if let load { image = try await load(url) }
                else { image = try await ReaderImage.load(url, store: client.localStore) }
                guard !Task.isCancelled,
                      recentWebpages.contains(where: { $0.iconURL == url || $0.previewImageURL == url }) else { continue }
                recentImages[url] = image
            } catch { }
        }
    }
    func recordWebVisit(_ page: RecentWebpage, at date: Date = Date()) {
        guard TextBrowserModel.address(page.url.absoluteString) != nil else { return }
        webVisits.removeAll { $0.page.url == page.url || !$0.isRecent(at: date) }
        webVisits.insert(BrowserWebVisit(page: page, visitedAt: date), at: 0)
        persistWebVisits()
    }
    private func persistWebVisits() {
        if let data = try? JSONEncoder().encode(webVisits) {
            UserDefaults.standard.set(data, forKey: "browser.web-history." + namespace)
        }
    }
    func refreshRecentWebpageTitle() {
        guard let url = browser.url, let title = RecentWebpage.normalizedTitle(browser.title) else { return }
        if let index = recentWebpages.firstIndex(where: { $0.url == url }), recentWebpages[index].title != title {
            recentWebpages[index].title = title
            persistRecentWebpages()
        }
        if let index = webVisits.firstIndex(where: { $0.page.url == url }), webVisits[index].page.title != title {
            webVisits[index].page.title = title
            persistWebVisits()
        }
    }
    private func persistRecentWebpages() {
        if let data = try? JSONEncoder().encode(recentWebpages) { UserDefaults.standard.set(data, forKey: "browser.recent-web." + namespace) }
    }
    private func rememberCurrentReading() {
        guard case .document(let details) = current.resource else { return }
        rememberReading(details.text)
    }
    func recentLibraryName(for text: CatalogText) -> String {
        libraries.first(where: { $0.id == text.libraryId })?.name
            ?? documents[text.id]?.library.name
            ?? recentReading.libraryNames?[text.libraryId] ?? ""
    }
    private func rememberReading(_ text: CatalogText) {
        restoreHomeRecent(textID: text.id, webpageURL: text.bookmarkURL.flatMap(TextBrowserModel.address))
        let name = recentLibraryName(for: text)
        if !name.isEmpty {
            var names = recentReading.libraryNames ?? [:]
            names[text.libraryId] = name
            recentReading.libraryNames = names
        }
        recentReading.ids = Array(([text.id] + recentReading.ids.filter { $0 != text.id }).prefix(5))
        recentReading.texts.removeAll { $0.id == text.id }
        recentReading.texts.insert(text, at: 0)
        persistRecentReading()
    }
    private func persistRecentReading() {
        recentReading.texts = Array(recentTexts.prefix(5))
        let libraries = Set(recentReading.texts.map(\.libraryId))
        recentReading.libraryNames = recentReading.libraryNames?.filter { libraries.contains($0.key) }
        if let data = try? JSONEncoder().encode(recentReading) {
            UserDefaults.standard.set(data, forKey: "browser.recent." + namespace)
        }
    }
    func canSwipe(_ distance: Int) -> Bool {
        let index = history.index + distance
        return current.isWeb && history.entries.indices.contains(index) && history.entries[index].isWeb
    }
    private func handleWebGesture(_ url: URL) -> Bool {
        guard !restoringWeb else { return false }
        let target = history.entries.firstIndex { entry in
            if case .web(let page) = entry.resource, let item = page.item {
                return item === browser.web.backForwardList.currentItem
            }
            return false
        }
        let distance: Int
        if let target, target != history.index { distance = target - history.index }
        else { distance = browser.web.backForwardList.backItem?.url == url ? -1 : 1 }
        guard abs(distance) == 1, canSwipe(distance) else { return true }
        let index = history.index + distance
        guard history.entries.indices.contains(index) else { return true }
        if case .web(let page) = history.entries[index].resource, page.url == url { return false }
        go(distance)
        return true
    }
    func rememberWebPosition() {
        guard !restoringWeb, case .web(var page) = current.resource else { return }
        page.offset = browser.scrollPosition
        var entry = current; entry.resource = .web(page); history.replaceCurrent(entry)
    }
    func recordDocument(_ incoming: RemoteDocument) {
        let previous = documents[incoming.text.id]
        let details = incoming.preservingArticleAudio(from: previous)
        guard details != previous else { return }
        documents[details.text.id] = details
        let text = details.text
        if texts[text.libraryId]?.first(where: { $0.id == text.id }) != text {
            catalogMutation += 1
            folderRequests[text.libraryId] = UUID()
            if let index = texts[text.libraryId]?.firstIndex(where: { $0.id == text.id }) {
                texts[text.libraryId]?[index] = text
            } else { texts[text.libraryId, default: []].insert(text, at: 0) }
        }
        if let index = activities.firstIndex(where: { $0.id == text.id }) {
            activities[index].text = text
            persistActivities()
        }
        persistRecentReading()
        if recentlyOpened[text.libraryId]?.id.rawValue == text.id {
            recentlyOpened[text.libraryId] = text.preview
            persistRecentlyOpened()
        }
        history.transform { entry in
            guard entry.textID == text.id else { return entry }
            var entry = entry; entry.resource = .document(details)
            return entry
        }
        if let index = tabs.firstIndex(where: { $0.id == "text/" + text.id }) { tabs[index].resource = .document(details) }
        let changedPins = homePins.compactMap { pin -> BrowserHomePin? in
            guard case .document(let previous) = pin.destination,
                  previous.id == text.id, previous != text else { return nil }
            var pin = pin; pin.destination = .document(text)
            if pin.title == previous.title { pin.title = text.title }
            return pin
        }
        for pin in changedPins { savePin(pin) }
    }
    func recordArticleAudio(textID: String, original: ReadingDocument, audioID: String) {
        guard var details = documents[textID], details.document?.hasSameArticleText(as: original) == true else { return }
        details.fullArticleAudioId = audioID
        documents[textID] = details
    }
    func refreshArticle(_ id: String) async throws {
        let previous = documents[id]?.document
        let details = try await client.documentDetails(textID: id)
        try Task.checkCancellation()
        guard documents[id]?.document == previous else { return }
        guard details.document != nil else { throw URLError(.cannotParseResponse) }
        recordDocument(details)
        track(details)
    }
    func open(_ text: CatalogText) async { await open(text, restoring: nil) }
    private func open(_ text: CatalogText, restoring tabID: String?) async {
        if localOnly {
            if let document = documents[text.id] { visit(.document(document)) }
            return
        }
        let request = UUID(); openRequest = request; opening = true; error = nil
        restoringTabID = tabID
        defer { if openRequest == request { opening = false; restoringTabID = nil } }
        do {
            let details: RemoteDocument
            if let current = documents[text.id] { details = current }
            else if let cached = await client.cachedDocument(textID: text.id) { details = cached }
            else { details = try await client.documentDetails(textID: text.id) }
            guard openRequest == request, !Task.isCancelled else { return }
            recordDocument(details)
            if details.text.format == "bookmark", let url = details.text.bookmarkURL.flatMap(TextBrowserModel.address) {
                openURL(url, bookmarkID: text.id)
            } else { visit(.document(details)) }
            if details.text.format == "bookmark" { rememberReading(details.text) }
            recentlyOpened[details.library.id] = details.text.preview
            if let data = try? JSONEncoder().encode(recentlyOpened) { UserDefaults.standard.set(data, forKey: "recent-access." + namespace) }
            track(details)
            acknowledge(text.id)
        } catch {
            guard openRequest == request, !Task.isCancelled else { return }
            self.error = .openText(text)
        }
    }
    func imported(_ text: CatalogText, annotating: Bool) async {
        folderRequests[text.libraryId] = UUID()
        texts[text.libraryId, default: []].removeAll { $0.id == text.id }
        texts[text.libraryId, default: []].insert(text, at: 0)
        if annotating {
            activities.removeAll { $0.id == text.id }
            activities.insert(AnnotationActivity(text: text, state: .pending), at: 0)
            persistActivities()
        }
        await open(text)
    }
    func contentChanged(_ text: CatalogText, reloadReader: Bool = true) async {
        catalogMutation += 1
        folderRequests[text.libraryId] = UUID()
        openRequest = UUID()
        texts[text.libraryId, default: []].removeAll { $0.id == text.id }
        texts[text.libraryId, default: []].insert(text, at: 0)
        documents[text.id] = nil
        if reloadReader { ebookReader = nil; ebookTextID = nil }
        homePins = homePins.map { pin in
            guard case .document(let previous) = pin.destination, previous.id == text.id else { return pin }
            var pin = pin; pin.destination = .document(text)
            if pin.title == previous.title { pin.title = text.title }
            return pin
        }
        for pin in homePins {
            if case .document(let saved) = pin.destination, saved.id == text.id { stagePin(pin) }
        }
        persistPins(); rememberReading(text)
        recentlyOpened[text.libraryId] = text.preview
        persistRecentlyOpened()
        // Replace all retained copies so Back and Forward cannot resurrect a stale reader.
        do {
            let details = try await client.documentDetails(textID: text.id)
            documents[text.id] = details
            if reloadReader { readerGenerations[text.id, default: 0] += 1 }
            history.transform { entry in
                guard entry.textID == text.id else { return entry }
                if reloadReader { return BrowserEntry(resource: .document(details)) }
                var entry = entry; entry.resource = .document(details)
                return entry
            }
            if let index = tabs.firstIndex(where: { $0.id == "text/" + text.id }) { tabs[index].resource = .document(details) }
        } catch {
            closeTab("text/" + text.id)
        }
    }
    func contentRemoved(_ text: CatalogText) {
        catalogMutation += 1; openRequest = UUID(); opening = false
        folderRequests[text.libraryId] = UUID()
        texts[text.libraryId]?.removeAll { $0.id == text.id }
        documents[text.id] = nil
        activities.removeAll { $0.id == text.id }; persistActivities()
        pollSchedule[text.id] = nil
        recentReading.ids.removeAll { $0 == text.id }
        recentReading.texts.removeAll { $0.id == text.id }; persistRecentReading()
        if recentlyOpened[text.libraryId]?.id.rawValue == text.id { recentlyOpened[text.libraryId] = nil }
        persistRecentlyOpened()
        for pin in homePins {
            if case .document(let saved) = pin.destination, saved.id == text.id { deletePin(pin) }
        }
        closeTab("text/" + text.id)
        if ebookTextID == text.id { ebookReader = nil; ebookTextID = nil }
    }
    private func persistRecentlyOpened() {
        if let data = try? JSONEncoder().encode(recentlyOpened) { UserDefaults.standard.set(data, forKey: "recent-access." + namespace) }
    }
    func refresh(online: Bool) async {
        guard !localOnly else { loading = false; return }
        let request = UUID(); catalogRequest = request
        let mutation = catalogMutation
        if let cached = await client.localStore?.value([CatalogLibrary].self, for: "libraries"), catalogRequest == request, catalogMutation == mutation, !Task.isCancelled { libraries = cached; loading = false }
        guard catalogRequest == request, catalogMutation == mutation, !Task.isCancelled else { return }
        for library in libraries {
            let cached = await client.localStore?.value([CatalogText].self, for: "texts/\(library.id)")
            guard catalogRequest == request, catalogMutation == mutation, !Task.isCancelled else { return }
            if let cached { texts[library.id] = cached }
        }
        persistRecentReading()
        loading = false
        if online {
            do {
                let result = try await client.allLibraries()
                guard catalogRequest == request, catalogMutation == mutation, !Task.isCancelled else { return }
                libraries = result
                let accessible = Set(result.map(\.id))
                texts = texts.filter { accessible.contains($0.key) }
                recentReading.texts.removeAll { !accessible.contains($0.libraryId) }
                persistRecentReading()
            }
            catch { }
        }
    }
    func loadFolder(_ library: CatalogLibrary, online: Bool, reportsFailure: Bool = true, refresh: Bool = false) async {
        let request = UUID(); folderRequests[library.id] = request
        folderFailures.remove(library.id)
        let mutation = catalogMutation
        if let cached = await client.localStore?.value([CatalogText].self, for: "texts/\(library.id)"), folderRequests[library.id] == request, catalogMutation == mutation, !Task.isCancelled { texts[library.id] = cached }
        if !refresh, await client.cachedTexts(libraryID: library.id) != nil { return }
        guard online, folderRequests[library.id] == request, catalogMutation == mutation, !Task.isCancelled else { return }
        do {
            let result = try await client.allTexts(libraryID: library.id)
            guard folderRequests[library.id] == request, catalogMutation == mutation, !Task.isCancelled else { return }
            texts[library.id] = result
            folderFailures.remove(library.id)
            let available = Set(result.map(\.id))
            recentReading.texts.removeAll { $0.libraryId == library.id && !available.contains($0.id) }
            persistRecentReading()
        }
        catch {
            guard folderRequests[library.id] == request, catalogMutation == mutation, !Task.isCancelled else { return }
            if MobileClient.isAccessFailure(error) {
                texts[library.id] = []
                recentReading.texts.removeAll { $0.libraryId == library.id }
                persistRecentReading()
            }
            if reportsFailure { folderFailures.insert(library.id) }
        }
    }
    func setArchived(_ library: CatalogLibrary) async {
        guard archivingLibraries.insert(library.id).inserted else { return }
        defer { archivingLibraries.remove(library.id) }
        let archived = !library.archived
        do {
            try await client.setLibraryArchived(libraryID: library.id, archived: archived)
            catalogMutation += 1
            if let index = libraries.firstIndex(where: { $0.id == library.id }) { libraries[index].archived = archived }
        } catch {
            let cause = MobileClient.cause(of: error)
            guard !Task.isCancelled, !(cause is CancellationError), (cause as? URLError)?.code != .cancelled else { return }
            self.error = .archiveFolder(library)
        }
    }
    func upsertFolder(_ library: CatalogLibrary) {
        catalogMutation += 1
        if let index = libraries.firstIndex(where: { $0.id == library.id }) { libraries[index] = library }
        else { libraries.append(library) }
    }
    /// Checks pending articles that are due. An article on screen is checked every few seconds so its
    /// highlights appear promptly; others back off to once a minute. Nothing runs when nothing is pending.
    func poll(now: Date = Date()) async {
        guard !localOnly else { return }
        for activity in activities where activity.state == .pending {
            guard !Task.isCancelled else { return }
            guard pollDelay(for: activity.id, now: now) == 0 else { continue }
            do {
                let mutation = catalogMutation
                let previous = documents[activity.id]?.document
                let details = try await client.documentDetails(textID: activity.id)
                guard !Task.isCancelled else { return }
                guard activities.contains(where: { $0.id == activity.id && $0.state == .pending }) else { continue }
                var schedule = pollSchedule[activity.id] ?? AnnotationPoll(started: now)
                schedule.checked = now; schedule.attempts += 1
                pollSchedule[activity.id] = schedule
                guard catalogMutation == mutation, documents[activity.id]?.document == previous else { continue }
                recordDocument(details)
                track(details)
                if now.timeIntervalSince(schedule.started) >= AnnotationPoll.giveUpAfter,
                   let index = activities.firstIndex(where: { $0.id == activity.id && $0.state == .pending }) {
                    activities[index].state = .failed
                }
            } catch {
                guard !Task.isCancelled else { return }
                if MutationRetry.isRetryable(error) {
                    pollSchedule[activity.id, default: AnnotationPoll(started: now)].checked = now
                    pollSchedule[activity.id]?.attempts += 1
                    continue
                }
                if let index = activities.firstIndex(where: { $0.id == activity.id }) { activities[index].state = .failed }
            }
        }
        persistActivities()
    }
    /// The wait before the next due check, or nil when no article is pending.
    func nextPollDelay(now: Date = Date()) -> Duration? {
        activities.filter { $0.state == .pending }.map { pollDelay(for: $0.id, now: now) }.min().map { .seconds($0) }
    }
    var pendingActivityIDs: [String] { activities.filter { $0.state == .pending }.map(\.id) }
    private func pollDelay(for id: String, now: Date) -> TimeInterval {
        guard let schedule = pollSchedule[id], let checked = schedule.checked else { return 0 }
        let interval = AnnotationPoll.interval(after: schedule.attempts, visible: current.textID == id)
        return max(0, checked.addingTimeInterval(interval).timeIntervalSince(now))
    }
    private func track(_ details: RemoteDocument) {
        let pending = ["annotating", "saving"].contains(details.annotationProgress ?? "")
        if let index = activities.firstIndex(where: { $0.id == details.text.id }) {
            if pending { activities[index].state = .pending }
            else if details.annotationProgress == "completed" || details.document.map({ ReaderLayout(document: $0).annotations(textID: TextID(rawValue: details.text.id), revision: $0.revision).isEmpty == false }) == true {
                if activities[index].state != .ready {
                    activities[index].state = .ready
                    if current.textID == details.text.id { completionID = details.text.id; activities[index].seen = true }
                }
            }
        } else if pending { activities.insert(AnnotationActivity(text: details.text, state: .pending), at: 0) }
        persistActivities()
    }
    func retry(_ id: String) {
        if let index = activities.firstIndex(where: { $0.id == id }) { activities[index].state = .pending; pollSchedule[id] = nil; persistActivities() }
    }
    private func acknowledgeCurrent() { if let id = current.textID { acknowledge(id) } }
    private func acknowledge(_ id: String) {
        if let index = activities.firstIndex(where: { $0.id == id && $0.state == .ready }) { activities[index].seen = true; persistActivities() }
    }
    private func persistActivities() {
        if let data = try? JSONEncoder().encode(activities) { UserDefaults.standard.set(data, forKey: "browser.annotations." + namespace) }
    }
    func clearHistory() {
        openRequest = UUID(); opening = false
        browser.web.stopLoading()
        browser.web.lookup = nil
        browser = TextBrowserModel()
        connectBrowser()
        history.reset(to: BrowserEntry(resource: .home))
        discardSnapshots(tabs)
        tabs = []
        recentWebpages = []
        webVisits = []
        recentImages = [:]
        UserDefaults.standard.removeObject(forKey: "browser.web-history." + namespace)
        UserDefaults.standard.removeObject(forKey: "browser.recent-web." + namespace)
        restoringWeb = false
    }
}

extension EnvironmentValues {
    @Entry var browserWorkspace: BrowserWorkspaceModel? = nil
    @Entry var browserChromeHeight: CGFloat = 0
    @Entry var browserResourceActive = true
}
