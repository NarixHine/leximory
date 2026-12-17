import SwiftUI
import LeximoryCore

struct FolderEditorRequest: Identifiable {
    let id = UUID()
    var library: CatalogLibrary?
}

struct BrowserFoldersView: View {
    @Bindable var workspace: BrowserWorkspaceModel
    let editText: (CatalogText) -> Void
    @Environment(\.nativeSync) private var sync
    @Environment(\.browserChromeHeight) private var chromeHeight
    @State private var archiveExpanded = false
    @State private var editor: FolderEditorRequest?
    @State private var refreshFailed = false
    private var folders: [CatalogLibrary] { workspace.libraries.filter { !$0.shadow } }
    @Namespace private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var selected: CatalogLibrary? {
        folders.first { $0.id == workspace.openFolderID }
    }

    var body: some View {
        GeometryReader { proxy in
            let spacious = proxy.size.width >= 700 && proxy.size.height >= 480
            shelfView(spacious: spacious, width: proxy.size.width)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private func shelfView(spacious: Bool, width: CGFloat) -> some View {
        let content = min(width, spacious ? 960 : LeximoryLayout.libraryMeasure) - (spacious ? 80 : 40)
        return ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: spacious ? 44 : 30) {
                    HStack {
                        Text("我的书签").displayFont(.largeTitle).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { editor = FolderEditorRequest() } label: {
                            Label("新建文件夹", systemImage: "plus")
                                .labelStyle(.iconOnly).font(.body.weight(.semibold))
                                .frame(width: 44, height: 44).contentShape(.circle)
                                .glassEffect(.regular.interactive(), in: .circle)
                        }
                        .buttonStyle(.plain).disabled(sync?.online == false)
                    }
                    recentSection(spacious: spacious)
                    let active = folders.filter { !$0.archived }
                    if !active.isEmpty {
                        section {
                            ShelfHeading(String(localized: "书签文件夹"))
                        } content: {
                            grid(active, tier: .active(spacious: spacious), width: content)
                        }
                    }
                    let archived = folders.filter(\.archived)
                    if !archived.isEmpty {
                        section {
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { archiveExpanded.toggle() }
                            } label: {
                                ShelfHeading(String(localized: "已归档"), muted: true) {
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                        .rotationEffect(.degrees(archiveExpanded ? 90 : 0))
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("已归档")
                            .accessibilityValue(archiveExpanded ? String(localized: "已展开") : String(localized: "已收起"))
                        } content: {
                            if archiveExpanded {
                                grid(archived, tier: .archive(spacious: spacious), width: content)
                                    .transition(.opacity)
                            }
                        }
                    }
                    if folders.isEmpty && !workspace.loading {
                        if sync?.catalogFailed == true {
                            LeximoryUnavailableView(String(localized: "暂时无法加载书签"), systemImage: "wifi.exclamationmark", message: String(localized: "请检查网络后重试。")) {
                                Button("重试") { Task { await refreshBookmarks() } }
                            }
                        } else { LeximoryUnavailableView(String(localized: "还没有书签"), systemImage: "bookmark", message: String(localized: "保存网页，或打开一本电子书。")) }
                    }
                    refreshNotice.frame(maxWidth: .infinity)
                }
                .padding(spacious ? 40 : 20)
                .frame(maxWidth: spacious ? 960 : LeximoryLayout.libraryMeasure)
                .frame(maxWidth: .infinity)
            }
            // The shelf scrolls under the bar to the screen's edge, and its last row can rise clear of it.
            .safeAreaPadding(.bottom, chromeHeight)
            .accessibilityIdentifier("browser-bookmark-shelf")
            .opacity(selected == nil ? 1 : 0)
            .allowsHitTesting(selected == nil)
            .accessibilityHidden(selected != nil)

            if let selected {
                BookmarkDesk(workspace: workspace, library: selected, motion: motion, editText: editText,
                             close: { select(nil) }, refreshNotice: refreshNotice)
                    // The desk lays its dock out above the bar.
                    .padding(.bottom, chromeHeight)
                    .id(selected.id)
                    .transition(.opacity)
            }
        }
        .interfaceFont(.body)
        .overlay { if workspace.loading && folders.isEmpty { ReadingLoadingIndicator(String(localized: "正在加载书签")).padding(.bottom, chromeHeight) } }
        .refreshable { await refreshBookmarks() }
        .sheet(item: $editor) { request in
            FolderEditorSheet(client: workspace.client, library: request.library) { workspace.upsertFolder($0) }
        }
        .tint(.primary)
    }

    @ViewBuilder private var refreshNotice: some View {
        if refreshFailed {
            VStack(spacing: 8) {
                Text("部分内容未能更新，请重试。").foregroundStyle(.secondary)
                Button("重试") { Task { await refreshBookmarks() } }
            }
        }
    }

    private func select(_ id: String?) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.08)) {
            workspace.openFolderID = id
        }
    }

    private func section<Heading: View, Content: View>(@ViewBuilder heading: () -> Heading,
                                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading()
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What was opened most recently, across every folder.
    private var recentItems: [CatalogText] {
        let visible = Set(folders.map(\.id))
        return Array(workspace.recentTexts.filter { visible.contains($0.libraryId) }.prefix(8))
    }

    @ViewBuilder private func recentSection(spacious: Bool) -> some View {
        let items = recentItems
        if !items.isEmpty {
            let width: CGFloat = typeSize.isAccessibilitySize ? 240 : (spacious ? 176 : 148)
            section {
                ShelfHeading(String(localized: "最近访问"))
            } content: {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: spacious ? 22 : 16) {
                        ForEach(items) { text in
                            let folder = folders.first { $0.id == text.libraryId }
                            Button { Task { await workspace.open(text) } } label: {
                                RecentBookmarkCard(text: text, folder: folder, width: width).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(text.title)
                            .accessibilityValue(folder?.name ?? "")
                            .accessibilityIdentifier("browser-recent-bookmark-\(text.id)")
                            .contextMenu {
                                if let folder {
                                    Button("打开所在文件夹", systemImage: "folder") { select(folder.id) }
                                }
                            }
                        }
                    }
                    // Papers in the row share the tallest one's height.
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }

    private enum ShelfTier {
        case active(spacious: Bool), archive(spacious: Bool)
    }

    /// Folder sizes follow the available width only, so a short row never grows to fill it.
    /// Archived folders file away smaller and denser than the active shelf.
    private func grid(_ libraries: [CatalogLibrary], tier: ShelfTier, width: CGFloat) -> some View {
        let accessible = typeSize.isAccessibilitySize
        let (minimum, maximum, gap, rows, title): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = switch tier {
        case .active(let spacious): spacious ? (140, 200, 32, 36, 19) : (128, 182, 20, 26, 17)
        case .archive(let spacious): spacious ? (92, 120, 20, 26, 15) : (76, 112, 14, 20, 14)
        }
        let floor = accessible ? max(minimum, 180) : minimum
        let count = max(1, Int((width + gap) / (floor + gap)))
        let item = min(maximum, max(0, (width - gap * CGFloat(count - 1)) / CGFloat(count)))
        let columns = Array(repeating: GridItem(.fixed(item), spacing: gap, alignment: .top), count: count)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: rows) {
            ForEach(libraries) { library in
                folder(library, width: item, title: title)
            }
        }
    }

    private func folder(_ library: CatalogLibrary, width: CGFloat, title: CGFloat) -> some View {
        Button { select(library.id) } label: {
            VStack(spacing: width < 130 ? 6 : 9) {
                Color.clear.aspectRatio(1.32, contentMode: .fit)
                    .overlay {
                        if selected?.id != library.id {
                            FolderArtwork(library: library, count: workspace.texts[library.id]?.count, open: false)
                                .matchedGeometryEffect(id: library.id, in: motion, properties: reduceMotion ? [] : .frame)
                        }
                    }
                BookmarkFolderTitle(name: library.name, size: title)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(library.name)，\(library.preview.localizedLanguage)")
        .accessibilityIdentifier("browser-folder-toggle-\(library.id)")
        .contextMenu {
            if library.owned {
                Button("重新命名", systemImage: "pencil") { editor = FolderEditorRequest(library: library) }.disabled(sync?.online == false)
            }
            Button(library.archived ? String(localized: "取消归档") : String(localized: "归档"), systemImage: library.archived ? "tray.and.arrow.up" : "archivebox") {
                Task { await workspace.setArchived(library) }
            }.disabled(sync?.online == false || workspace.archivingLibraries.contains(library.id))
        }
    }

    private func refreshBookmarks() async {
        refreshFailed = false
        workspace.folderFailures.removeAll()
        if let sync {
            let complete = await sync.refreshBookmarks(prioritizing: selected.map { [$0.id] } ?? [])
            guard !Task.isCancelled else { return }
            await workspace.refresh(online: false)
            refreshFailed = !complete
        } else {
            await workspace.refresh(online: true)
            for folder in folders where !folder.archived { await workspace.loadFolder(folder, online: true, refresh: true) }
        }
    }
}

struct BrowserFolderLabel: View {
    let library: CatalogLibrary
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(library.name).interfaceFont(.body).foregroundStyle(.primary)
                Text(library.preview.localizedLanguage).interfaceFont(.footnote).foregroundStyle(.secondary)
            }
        } icon: { BrowserFolderIcon(symbol: "folder") }
        .padding(.vertical, 4)
    }
}

private struct BrowserFolderIcon: View {
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 24

    var body: some View {
        Image(systemName: symbol).font(.body).frame(width: width)
            .foregroundStyle(.primary).accessibilityHidden(true)
    }
}

struct BrowserResourceRow: View {
    let text: CatalogText
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text.title).interfaceFont(.body).foregroundStyle(.primary).lineLimit(2)
                    if !text.topics.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(Array(text.topics.prefix(2)), id: \.self) { topic in Text(topic) }
                        }.interfaceFont(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } icon: {
                BrowserTextIcon(text: text).font(.body).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.vertical, 4).accessibilityIdentifier("browser-resource-\(text.id)")
    }
}

struct BrowserFolderPicker: View {
    @Bindable var workspace: BrowserWorkspaceModel
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss
    @State private var editor: FolderEditorRequest?
    @State private var archived = false
    @State private var expanded: Set<String> = []
    @Environment(\.nativeSync) private var sync
    var body: some View {
        List {
            Section { ForEach(workspace.writableFolders.filter { !$0.archived }) { library in row(library) } }
            if workspace.writableFolders.contains(where: \.archived) {
                Section { DisclosureGroup("已归档", isExpanded: $archived) { ForEach(workspace.writableFolders.filter(\.archived)) { library in row(library) } } }
            }
            Section { Button("新建文件夹", systemImage: "plus") { editor = FolderEditorRequest() }.disabled(sync?.online == false) }
        }
        .interfaceFont(.body)
        .navigationTitle("选择文件夹").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { request in
            FolderEditorSheet(client: workspace.client, library: request.library) { library in
                workspace.upsertFolder(library); selection = library.id; dismiss()
            }
        }
        .tint(.primary)
    }
    private func row(_ library: CatalogLibrary) -> some View {
        Group {
            HStack(spacing: 8) {
                Button { selection = library.id; dismiss() } label: {
                    HStack {
                        BrowserFolderLabel(library: library)
                        Spacer(minLength: 8)
                        if selection == library.id { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.borderless).foregroundStyle(.primary)
                .accessibilityValue(selection == library.id ? String(localized: "已选择") : String(localized: "未选择"))
                .accessibilityAddTraits(selection == library.id ? .isSelected : [])
                .accessibilityIdentifier("browser-select-folder-\(library.id)")
                Button {
                    if expanded.contains(library.id) { expanded.remove(library.id) }
                    else { expanded.insert(library.id) }
                } label: {
                    Image(systemName: expanded.contains(library.id) ? "chevron.down" : "chevron.forward")
                        .font(.footnote.weight(.semibold)).imageScale(.small)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.borderless).foregroundStyle(.primary)
                .accessibilityLabel(expanded.contains(library.id) ? String(localized: "收起\(library.name)的内容") : String(localized: "展开\(library.name)的内容"))
                .accessibilityIdentifier("browser-expand-folder-\(library.id)")
            }
            .task(id: expanded.contains(library.id)) {
                if expanded.contains(library.id) { await workspace.loadFolder(library, online: sync?.online != false) }
            }
            if expanded.contains(library.id) {
                ForEach(workspace.texts[library.id] ?? []) { text in
                    Label { Text(text.title) } icon: { BrowserTextIcon(text: text) }
                        .interfaceFont(.subheadline).foregroundStyle(.secondary).padding(.leading, 16)
                }
            }
        }
    }
}

struct FolderEditorSheet: View {
    let client: MobileClient
    var library: CatalogLibrary?
    let saved: (CatalogLibrary) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var language = "en"
    @State private var busy = false
    @State private var error: String?
    @State private var requestID = UUID().uuidString
    @ScaledMetric(relativeTo: .body) private var compactHeight = 210.0
    var body: some View {
        NavigationStack {
            Form {
                TextField("名称", text: $name).tint(.blue)
                if library == nil {
                    Picker("语言", selection: $language) {
                        ForEach(LearningLanguageLabels.chineseNames, id: \.code) { code, label in Text(label).tag(code) }
                    }
                }
            }
            .navigationTitle(library == nil ? String(localized: "新建文件夹") : String(localized: "重新命名")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    LeximorySheetCloseButton("取消") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetConfirmButton(library == nil ? String(localized: "创建") : String(localized: "保存"), busy: busy) { Task { await save() } }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 128 || busy)
                }.sharedBackgroundVisibility(.hidden)
            }
            .onAppear { if let library { name = library.name; language = library.language } }
            .interactiveDismissDisabled(busy)
            .alert("未能保存文件夹", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("重试") { Task { await save() } }
                Button("取消", role: .cancel) { }
            } message: { Text(error ?? "") }
        }.leximorySheetStyle()
            .presentationDetents([.height(compactHeight + (library == nil ? 60 : 0)), .large])
    }
    private func save() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let result: CatalogLibrary
            if let library { result = try await client.renameFolder(libraryID: library.id, name: name) }
            else { result = try await client.createFolder(name: name, language: language, requestID: requestID) }
            saved(result); dismiss()
        } catch { self.error = String(localized: "文件夹未能保存，请重试。") }
    }
}

struct BrowserTextIcon: View {
    let text: CatalogText
    var body: some View {
        Group {
            if let emoji = text.emoji, !emoji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(emoji).font(.custom("LeximoryNotoEmoji", size: 22, relativeTo: .body))
            } else {
                Image(systemName: text.format == "ebook" ? "book.closed" : text.format == "bookmark" ? "globe" : "doc.text")
            }
        }.frame(width: 26).accessibilityHidden(true)
    }
}
