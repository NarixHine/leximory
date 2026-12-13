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
            shelfView(spacious: spacious)
        }
        .padding(.bottom, chromeHeight)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private func shelfView(spacious: Bool) -> some View {
        ZStack {
            ScrollView {
                VStack(spacing: spacious ? 50 : 26) {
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
                    shelf(folders.filter { !$0.archived }, spacious: spacious)
                    if folders.contains(where: \.archived) {
                        DisclosureGroup(isExpanded: $archiveExpanded) {
                            shelf(folders.filter(\.archived), spacious: spacious).padding(.top, 16)
                        } label: {
                            Label("已归档", systemImage: "archivebox").frame(minHeight: 44)
                        }
                        .padding(.horizontal, 8)
                    }
                    if folders.isEmpty && !workspace.loading {
                        if sync?.catalogFailed == true {
                            LeximoryUnavailableView("暂时无法加载书签", systemImage: "wifi.exclamationmark", message: "请检查网络后重试。") {
                                Button("重试") { Task { await refreshBookmarks() } }
                            }
                        } else { LeximoryUnavailableView("还没有书签", systemImage: "bookmark", message: "保存网页，或打开一本电子书。") }
                    }
                    refreshNotice
                }
                .padding(spacious ? 40 : 20)
                .frame(maxWidth: spacious ? 960 : LeximoryLayout.libraryMeasure)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("browser-bookmark-shelf")
            .opacity(selected == nil ? 1 : 0)
            .allowsHitTesting(selected == nil)
            .accessibilityHidden(selected != nil)

            if let selected {
                BookmarkDesk(workspace: workspace, library: selected, motion: motion, editText: editText,
                             close: { select(nil) }, refreshNotice: refreshNotice)
                    .id(selected.id)
                    .transition(.opacity)
            }
        }
        .interfaceFont(.body)
        .overlay { if workspace.loading && folders.isEmpty { ReadingLoadingIndicator("正在加载书签") } }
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

    private func shelf(_ libraries: [CatalogLibrary], spacious: Bool) -> some View {
        let gap: CGFloat = spacious ? 48 : 22
        let minimum: CGFloat = typeSize.isAccessibilitySize ? 240 : (spacious ? 184 : 128)
        let columns = [GridItem(.adaptive(minimum: minimum), spacing: gap, alignment: .top)]
        return LazyVGrid(columns: columns, spacing: spacious ? 48 : 30) {
            ForEach(libraries) { library in
                Button { select(library.id) } label: {
                    VStack(spacing: 10) {
                        Color.clear.aspectRatio(1.32, contentMode: .fit)
                            .overlay {
                                if selected?.id != library.id {
                                    FolderArtwork(library: library, count: workspace.texts[library.id]?.count, open: false)
                                        .matchedGeometryEffect(id: library.id, in: motion, properties: reduceMotion ? [] : .frame)
                                }
                            }
                            .frame(maxWidth: spacious ? 240 : 182)
                        BookmarkFolderTitle(name: library.name, role: .title3)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.center)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(library.name)，\(library.preview.localizedLanguage)")
                .accessibilityIdentifier("browser-folder-toggle-\(library.id)")
                .contextMenu {
                    if library.owned {
                        Button("重新命名", systemImage: "pencil") { editor = FolderEditorRequest(library: library) }.disabled(sync?.online == false)
                    }
                    Button(library.archived ? "取消归档" : "归档", systemImage: library.archived ? "tray.and.arrow.up" : "archivebox") {
                        Task { await workspace.setArchived(library) }
                    }.disabled(sync?.online == false || workspace.archivingLibraries.contains(library.id))
                }
            }
        }
        .frame(maxWidth: CGFloat(libraries.count) * ((spacious ? 240 : 182) + gap) - (libraries.isEmpty ? 0 : gap))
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
                .accessibilityValue(selection == library.id ? "已选择" : "未选择")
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
                .accessibilityLabel("\(expanded.contains(library.id) ? "收起" : "展开")\(library.name)的内容")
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
            .navigationTitle(library == nil ? "新建文件夹" : "重新命名").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    LeximorySheetCloseButton("取消") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetConfirmButton(library == nil ? "创建" : "保存", busy: busy) { Task { await save() } }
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
        } catch { self.error = "文件夹未能保存，请重试。" }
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
