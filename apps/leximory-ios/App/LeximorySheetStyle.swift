import SwiftUI

extension View {
    func leximorySheetStyle() -> some View {
        interfaceFont(.body)
            .tint(.primary)
            .presentationDragIndicator(.visible)
    }
}
