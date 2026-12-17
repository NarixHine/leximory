import SwiftUI
import LeximoryCore

struct RemoteTextGallery: View {
    @Environment(\.nativeSync) private var sync
    @Environment(\.horizontalSizeClass) private var sizeClass
    let library: FixtureLibrary
    let client: MobileClient
    let open: (FixtureArticle) -> Void
    @State private var texts: [CatalogText] = []
    @State private var loading = true
    @State private var error: String?
    @State private var requestID = UUID()
    var body: some View {
        ZStack {
            if loading { ReadingLoadingIndicator(String(localized: "正在加载文章")) }
            else if let error {
                LeximoryUnavailableView(String(localized: "暂时无法加载文章"), systemImage: "wifi.exclamationmark", message: error) { Button(String(localized: "重试")) { Task { await load() } } }
            } else if texts.isEmpty {
                LeximoryUnavailableView(String(localized: "还没有文章"), systemImage: "doc.text")
            } else {
                TextGallery(library: FixtureLibrary(id: library.id, name: library.name, language: library.language,
                    articles: texts.map(\.preview), isRemote: true), showsNavigationBar: sizeClass != .regular) { article in
                    open(article)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline).toolbar(sizeClass == .regular ? .hidden : .visible, for: .navigationBar)
        .background(LeximoryPalette.paper)
        .task(id: library.id) { await load() }
        .task(id: sync?.revision) { await hydrate() }
        .onDisappear { requestID = UUID() }
        .refreshable { await load() }
    }
    private func hydrate() async {
        let request = requestID
        if let cached = await client.localStore?.value([CatalogText].self, for: "texts/\(library.id.rawValue)"),
           !Task.isCancelled, requestID == request {
            texts = cached; loading = false; error = nil
        }
    }
    private func load() async {
        let request = UUID()
        requestID = request
        await hydrate()
        guard !Task.isCancelled, requestID == request else { return }
        guard sync?.online != false else {
            loading = false
            if texts.isEmpty { error = String(localized: "暂时无法打开文章，请联网后重试。") }
            return
        }
        loading = texts.isEmpty; error = nil
        defer { if requestID == request, !Task.isCancelled { loading = false } }
        do {
            let result = try await client.allTexts(libraryID: library.id.rawValue)
            guard !Task.isCancelled, requestID == request else { return }
            texts = result
        } catch {
            guard !Task.isCancelled, requestID == request else { return }
            if MobileClient.isAccessFailure(error) { texts = []; self.error = String(localized: "暂时无法访问这个文库。") }
            else if texts.isEmpty { self.error = String(localized: "暂时无法打开文章，请联网后重试。") }
        }
    }
}
