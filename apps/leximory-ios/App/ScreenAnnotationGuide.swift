#if !targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

struct ScreenAnnotationGuide: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ScreenAnnotationIntent.permissionKey) private var allowsSharingScreenshot = false
    @State private var openFailed = false

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private var installURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "LeximoryScreenAnnotationShortcutURL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host == "www.icloud.com",
              url.pathComponents.count == 3, url.pathComponents[1] == "shortcuts" else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    introduction
                }

                Section {
                    if let installURL {
                        installButton("添加快捷指令", destination: installURL)
                    } else {
                        installButton("打开快捷指令", destination: URL(string: "shortcuts://create-shortcut")!)
                    }
                    DisclosureGroup("使用方法") { instructions }
                } footer: {
                    if openFailed {
                        Text("打不开快捷指令，请稍后再试。")
                            .interfaceFont(13, style: .footnote)
                    }
                }

                if allowsSharingScreenshot {
                    Section {
                        Button("撤回截图发送许可", role: .destructive) {
                            allowsSharingScreenshot = false
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 8, for: .scrollContent)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { LeximorySheetCloseButton { dismiss() } }
            }
        }
        .leximorySheetStyle()
    }

    private func installButton(_ title: LocalizedStringKey, destination: URL) -> some View {
        Button {
            // The browser workspace routes SwiftUI's openURL into its own browser.
            UIApplication.shared.open(destination) { accepted in openFailed = !accepted }
        } label: {
            Text(title).foregroundStyle(Color.blue)
        }
        .accessibilityIdentifier("screen-annotation-install")
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "pawprint.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(LeximoryPalette.paper)
                .frame(width: 48, height: 48)
                .background(LeximoryPalette.ink, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("随时随地猫忆查")
                    .interfaceFont(24, semibold: true, style: .title2)
                    .accessibilityAddTraits(.isHeader)
                Text("把 Leximory 的智能语境化注释功能带到 iOS 的每个 app 里。选中一个语块，通过点击快捷方式一键查询并保存。")
                    .interfaceFont(15, style: .subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if installURL == nil {
                Text("新建快捷指令，依次添加「截屏」和 Leximory 的「猫忆查」。")
            }

            if installURL != nil {
                illustration("ScreenAnnotationGetShortcut", "在「快捷指令」中确认添加。")
            }
            if isPad {
                illustration("ScreenAnnotationAddToHome", "长按快捷指令，选「共享」，再选「添加到主屏幕」。")
                illustration("ScreenAnnotationConfirmHome", "自定义外观后点右上角的勾。")
                illustration("ScreenAnnotationDock", "把图标拖进程序坞。")
                Text("在任意 app 里选中词语后点击图标即可猫忆查。")
            } else {
                illustration("ScreenAnnotationBackTapSearch", "在「设置」中搜索「轻点背面」。")
                illustration("ScreenAnnotationBackTapShortcut", "为「轻点两下」或「轻点三下」选择刚添加的快捷指令。")
            }
        }
        .interfaceFont(15, style: .subheadline)
        .padding(.vertical, 6)
    }

    private func illustration(_ image: String, _ instruction: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(instruction)
            Image(decorative: image)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 10))
                .frame(maxWidth: 240)
        }
    }
}
#endif
