import SwiftUI
import LeximoryCore

@main
struct LeximoryApp: App {
    init() {
        AppConfiguration.unlockPreview()
        let preferences = UserDefaults.standard
        if !preferences.bool(forKey: "ebook.typography.compact.v1") {
            if preferences.object(forKey: "ebook.prose.size") == nil || preferences.double(forKey: "ebook.prose.size") == 22 {
                preferences.set(18, forKey: "ebook.prose.size")
            }
            if preferences.object(forKey: "ebook.prose.leading") == nil || preferences.double(forKey: "ebook.prose.leading") == 1.8 {
                preferences.set(1.6, forKey: "ebook.prose.leading")
            }
            preferences.set(true, forKey: "ebook.typography.compact.v1")
        }
        // Navigation titles are display copy; bar items, segments and tabs are interface.
        UINavigationBar.appearance().titleTextAttributes = [.font: LeximoryTypography.displayUI(.headline)]
        let largeTitle = LeximoryTypography.displayUI(.largeTitle)
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeTitle, .kern: LeximoryTypography.displayTracking(largeTitle.pointSize)]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: LeximoryTypography.interfaceUI(.body)], for: .normal)
        for state in [UIControl.State.normal, .selected] {
            UISegmentedControl.appearance().setTitleTextAttributes([.font: LeximoryTypography.interfaceUI(.subheadline)], for: state)
        }
        let tabAppearance = UITabBarAppearance()
        for (item, size) in [(tabAppearance.stackedLayoutAppearance, CGFloat(12)),
                             (tabAppearance.inlineLayoutAppearance, CGFloat(15)),
                             (tabAppearance.compactInlineLayoutAppearance, CGFloat(15))] {
            for state in [item.normal, item.selected] {
                state.titleTextAttributes = [.font: LeximoryTypography.interfaceUI(size)]
            }
        }
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    }
    @State private var playback = PlaybackController()
    var body: some Scene {
        WindowGroup {
            AppRootView(fixturePlayback: playback)
                .interfaceFont(.body)
                .preferredColorScheme(previewColorScheme)
        }
    }
    private var previewColorScheme: ColorScheme? {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--dark-appearance") ? .dark : nil
        #else
        nil
        #endif
    }
}


struct FixtureArticle: Codable, Hashable, Identifiable {
    let id: TextID
    let title: String
    let subtitle: String
    let resource: String
    var topics: [String] = ["语言", "阅读"]
    var cover: CoverMotif = .leaf
    var coverEmoji: String? = nil
    var format = "article"
    var bookmarkURL: String? = nil
    static let samples = [
        FixtureArticle(id: TextID(rawValue: "fixture-reader"), title: "The art of noticing", subtitle: "在不同语言间漫步", resource: "reader"),
        FixtureArticle(id: TextID(rawValue: "fixture-long"), title: "A longer walk", subtitle: "800 段长文示例", resource: "long-reader", topics: ["阅读", "长文"], cover: .orbit)
    ]
    func document() throws -> ReadingDocument {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
        let document = try JSONDecoder().decode(ReadingDocument.self, from: Data(contentsOf: url))
        try document.validate()
        return document
    }
}

enum CoverMotif: String, Codable, Hashable { case leaf, bubbles, orbit, waves }

struct FixtureLibrary: Hashable, Identifiable {
    let id: LibraryID
    let name: String
    let language: String
    let articles: [FixtureArticle]
    var isRemote = false
    var archived = false
    var shadow = false
    var owned = false

    var isCompact: Bool { archived || shadow }

    static let samples = [
        FixtureLibrary(id: LibraryID(rawValue: "fixture-field-notes"), name: "Field notes", language: "English", articles: [
            FixtureArticle.samples[0],
            FixtureArticle(id: TextID(rawValue: "fixture-forest"), title: "A quiet forest", subtitle: "听见林间的安静", resource: "forest", topics: ["自然", "观察"], cover: .bubbles),
            FixtureArticle.samples[1],
        ]),
        FixtureLibrary(id: LibraryID(rawValue: "fixture-japanese"), name: "ことばの庭", language: "Japanese", articles: [
            FixtureArticle(id: TextID(rawValue: "fixture-garden"), title: "ことばの庭", subtitle: "在词语的花园漫步", resource: "garden", topics: ["日本語", "日常"], cover: .waves),
        ]),
        FixtureLibrary(id: LibraryID(rawValue: "fixture-french"), name: "Carnet de voyage", language: "French", articles: [
            FixtureArticle(id: TextID(rawValue: "fixture-voyage"), title: "Le temps de regarder", subtitle: "慢下来，细细观察", resource: "voyage", topics: ["旅行", "语言"], cover: .orbit),
        ]),
        FixtureLibrary(id: LibraryID(rawValue: "fixture-chinese"), name: "字里行间", language: "Chinese", articles: [
            FixtureArticle(id: TextID(rawValue: "fixture-between"), title: "字里行间", subtitle: "字里行间的日常", resource: "between", topics: ["阅读", "生活"], cover: .bubbles),
        ]),
    ]
}

extension FixtureLibrary {
    var localizedLanguage: String {
        switch language {
        case "English": String(localized: "英文")
        case "Japanese": String(localized: "日文")
        case "French": String(localized: "法文")
        case "Chinese": String(localized: "文言文")
        default: language
        }
    }
}


extension CatalogLibrary {
    var preview: FixtureLibrary {
        let language = learningLanguageName(language)
        return FixtureLibrary(id: LibraryID(rawValue: id), name: name, language: language,
            articles: [], isRemote: true, archived: archived, shadow: shadow, owned: owned)
    }
}
extension CatalogText {
    var preview: FixtureArticle {
        let motifs: [CoverMotif] = [.leaf, .bubbles, .orbit, .waves]
        let seed = id.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
        return FixtureArticle(id: TextID(rawValue: id), title: title,
            subtitle: bookmarkURL.flatMap { URL(string: $0)?.host } ?? "", resource: "", topics: topics,
            cover: motifs[Int(seed.magnitude % 4)], coverEmoji: emoji ?? (format == "ebook" ? "📖" : format == "bookmark" ? "🌐" : nil), format: format, bookmarkURL: bookmarkURL)
    }
}

extension FixtureLibrary {
    static let layoutSamples = [FixtureLibrary(id: LibraryID(rawValue: "fixture-layout"), name: "Field notes", language: "English", articles: (0..<9).map { index in
        FixtureArticle(id: TextID(rawValue: "fixture-layout-\(index)"), title: "Field notes \(index + 1)", subtitle: "", resource: "reader", topics: ["阅读"], cover: .bubbles)
    })]
    static let ebookSamples = [FixtureLibrary(id: LibraryID(rawValue: "fixture-ebooks"), name: "Ebooks", language: "English", articles: [
        FixtureArticle(id: TextID(rawValue: "fixture-epub"), title: "Reading fixture", subtitle: "", resource: "reader-fixture.epub", topics: [], coverEmoji: "📖", format: "ebook"),
        FixtureArticle(id: TextID(rawValue: "fixture-pdf"), title: "PDF fixture", subtitle: "", resource: "reader-fixture.pdf", topics: [], coverEmoji: "📖", format: "ebook"),
    ]), FixtureLibrary(id: LibraryID(rawValue: "fixture-japanese-ebooks"), name: "雨の庭", language: "Japanese", articles: [
        FixtureArticle(id: TextID(rawValue: "fixture-japanese-epub"), title: "雨の庭", subtitle: "", resource: "japanese-fixture.epub", topics: [], coverEmoji: "📖", format: "ebook")
    ])]
}
