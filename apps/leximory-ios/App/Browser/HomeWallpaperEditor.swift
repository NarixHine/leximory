import SwiftUI
import PhotosUI

/// 主页壁纸, a page of 设定. A new photo or reset applies at once, as in Settings.
struct HomeWallpaperEditor: View {
    let store: HomeWallpaperStore
    @State private var appearance: HomeWallpaperAppearance
    @State private var selection: PhotosPickerItem?
    @State private var importing = false
    @State private var error: String?

    init(store: HomeWallpaperStore, appearance: HomeWallpaperAppearance) {
        self.store = store
        _appearance = State(initialValue: appearance)
    }

    var body: some View {
        // A grouped form like every other page of 设定: the appearance, its preview, then the actions.
        Form {
            Section {
                Picker("外观", selection: $appearance) {
                    ForEach(HomeWallpaperAppearance.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).disabled(importing)
                    .labelsHidden()
                    .accessibilityIdentifier("wallpaper-appearance")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                preview
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            // The preview's one action leads; 恢复默认 stays quiet beneath it.
            Section {
                VStack(spacing: 4) {
                    photoPicker
                    Button("恢复默认") {
                        do { try store.restoreDefault(appearance); error = nil }
                        catch { self.error = String(localized: "暂时无法恢复默认，请重试。") }
                    }.disabled(store.choice(for: appearance) == .bundled || importing || !store.loaded)
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("wallpaper-reset")
                    if let error {
                        Text(error).interfaceFont(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("wallpaper-error")
                    }
                }
                .frame(maxWidth: 360).frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .interfaceFont(.body)
        .navigationTitle("主页壁纸").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(importing)
        .task { await store.load() }
        .task(id: selection) {
            guard let selection else { return }
            let target = appearance
            importing = true; error = nil
            defer { importing = false }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try await store.set(data, for: target)
            } catch is CancellationError {
            } catch {
                self.error = String(localized: "这张照片暂时无法使用，请重试或选择其他照片。")
            }
            self.selection = nil
        }
        .onChange(of: appearance) { error = nil }
    }

    private var photoPicker: some View {
        let title = store.choice(for: appearance) == .photo ? String(localized: "更换照片") : String(localized: "选择照片")
        let busy = importing
        return PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.small).tint(.white) }
                else { Image(systemName: "photo") }
                Text(title)
            }
            .padding(.horizontal, 12)
        }
        // Sized to its label, like the add button on the Settings wallpaper page.
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .tint(LeximoryPalette.sage)
            .disabled(importing || !store.loaded)
            .accessibilityIdentifier("wallpaper-choose-photo")
    }

    private var preview: some View {
        HomeWallpaperSurface(wallpaper: store[appearance], usesSystemBackground: store.choice(for: appearance) == .solid) {
            BrowserHomeView(compact: false, recent: [], browse: {}, paste: {}, recentWebpages: [],
                openWebpage: { _ in }, bookmarks: {}, ebook: {}, resume: { _ in })
                .frame(width: 360, height: 560)
        }
        .environment(\.colorScheme, appearance.colorScheme)
        .environment(\.browserChromeHeight, 0)
        .clipShape(RoundedRectangle(cornerRadius: 32))
        .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(.primary.opacity(0.1), lineWidth: 1) }
        .scaleEffect(0.6)
        .frame(width: 216, height: 336)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(appearance.title)模式主页预览")
        .accessibilityValue(store.choice(for: appearance).title)
        .accessibilityIdentifier("wallpaper-preview")
    }
}
