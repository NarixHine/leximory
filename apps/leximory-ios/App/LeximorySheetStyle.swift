import SwiftUI

extension View {
    func leximorySheetStyle() -> some View {
        interfaceFont(.body)
            .tint(.primary)
            .presentationDragIndicator(.visible)
    }
}

/// What a form sheet shows before its form can: the spinner while it loads, or the failure page,
/// over the same grouped background, so the sheet keeps one look as its content arrives.
struct LeximorySheetPlaceholder<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form {}
            .scrollDisabled(true)
            .overlay { content }
    }
}
