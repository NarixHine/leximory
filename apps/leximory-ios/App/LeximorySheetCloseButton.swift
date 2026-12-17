import SwiftUI

struct LeximorySheetCloseButton: View {
    private let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey = "关闭", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
            .keyboardShortcut(.cancelAction)
    }
}

/// The trailing confirm action of a sheet: a solid checkmark circle with a glass finish.
/// Place it in a `ToolbarItem` with `.sharedBackgroundVisibility(.hidden)` so the toolbar
/// does not wrap it in a second, clear glass capsule.
struct LeximorySheetConfirmButton: View {
    private let title: String
    private let busy: Bool
    private let busyLabel: String
    let action: () -> Void

    init(_ title: String, busy: Bool = false, busyLabel: String = String(localized: "正在保存"), action: @escaping () -> Void) {
        self.title = title
        self.busy = busy
        self.busyLabel = busyLabel
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if busy { ProgressView().tint(LeximoryPalette.paper) }
                else { Image(systemName: "checkmark").font(.system(size: 17, weight: .semibold)) }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.leximoryProminentCircle)
        .accessibilityLabel(busy ? busyLabel : title)
    }
}
