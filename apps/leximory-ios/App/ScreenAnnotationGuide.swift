#if !targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

struct ScreenAnnotationGuide: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ScreenAnnotationIntent.permissionKey) private var allowsSharingScreenshot = false
    @State private var detent: PresentationDetent = .medium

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
                    Button(installURL == nil ? "新建快捷指令" : "获取快捷指令") {
                        UIApplication.shared.open(installURL ?? URL(string: "shortcuts://create-shortcut")!)
                    }
                    .tint(.blue)
                    .accessibilityIdentifier("screen-annotation-install")
                    Toggle("允许发送截图", isOn: $allowsSharingScreenshot)
                } footer: {
                    Text("查询时会将整张截图发给 AI，用于生成释义。")
                        .interfaceFont(13, style: .footnote)
                }

                Section {
                    Text(isPad
                         ? "将快捷指令添加到程序坞。选中文字后，从底部轻轻上滑，再轻点快捷指令。"
                         : "在设置中将快捷指令设为轻点背面或操作按钮。选中文字后运行快捷指令。")
                    .interfaceFont(15, style: .subheadline)
                    NavigationLink("查看图解") {
                        ScreenAnnotationIllustrations(showsInstall: installURL != nil, showsPhoneSetup: !isPad)
                            .onAppear { detent = .large }
                    }
                } header: {
                    LeximorySectionHeader("使用方法")
                }
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 16, for: .scrollContent)
            .navigationTitle(ReadingSelectionMenu.lookupTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { LeximorySheetCloseButton { dismiss() } }
            }
        }
        .leximorySheetStyle()
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
        .presentationDetents([.medium, .large], selection: $detent)
    }
}

private struct ScreenAnnotationIllustrations: View {
    let showsInstall: Bool
    let showsPhoneSetup: Bool

    var body: some View {
        List {
            if showsInstall {
                Section {
                    illustration("ScreenAnnotationGetShortcut", instruction: "按提示添加快捷指令。")
                } header: {
                    LeximorySectionHeader("安装")
                }
            }
            if showsPhoneSetup {
                Section {
                    Text("前往「设置 → 辅助功能 → 触控 → 轻点背面」，选择刚添加的快捷指令。也可在支持的机型上用操作按钮运行。")
                } header: {
                    LeximorySectionHeader("iPhone")
                }
            }
            Section {
                illustration("ScreenAnnotationAddToHome", instruction: "打开快捷指令的分享菜单，轻点「添加到主屏幕」。")
                illustration("ScreenAnnotationConfirmHome", instruction: "轻点右上角的勾。")
                illustration("ScreenAnnotationDock", instruction: "把主屏幕上的图标拖到程序坞。")
            } header: {
                LeximorySectionHeader("iPad 程序坞")
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle("使用图解")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func illustration(_ image: String, instruction: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(instruction)
            Image(decorative: image)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 10))
        }
        .frame(maxWidth: 360, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}
#endif
