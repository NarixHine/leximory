import SwiftUI
import UIKit
import LeximoryCore

struct VocabularyEditor: View {
    @Environment(\.nativeSync) private var sync
    @Bindable var model: VocabularyEditModel
    let language: String
    var failure: String? = nil
    let submit: () -> Void
    let cancel: () -> Void
    @FocusState private var focusedField: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Group {
                let fields = model.draft
                field(String(localized: "词条"), id: "lemma", value: binding(\.lemma), lines: 1...3)
                field(String(localized: "释义"), id: "definition", value: binding(\.definition), lines: 3...12)
                if fields.etymology != nil { field(String(localized: "语源"), id: "etymology", value: optionalBinding(\.etymology), lines: 2...8) }
                if fields.cognates != nil { field(String(localized: "同源词"), id: "cognates", value: optionalBinding(\.cognates), lines: 2...8) }
                HStack(spacing: 12) {
                    Button {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        focusedField = nil
                        submit()
                    } label: {
                        Image(systemName: "checkmark.circle").font(.system(size: 22))
                            .frame(width: 48, height: 48)
                    }.buttonStyle(.leximoryProminentCircle).disabled(!fields.isValid || sync?.online == false).accessibilityLabel("保存修改")
                    Button("取消", systemImage: "xmark.circle", action: cancel)
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
            }
            if let error = failure ?? model.error { Text(error).interfaceFont(.footnote).foregroundStyle(LeximoryPalette.muted) }
        }
    }

    private func binding(_ key: WritableKeyPath<VocabularyFields, String>) -> Binding<String> {
        Binding(get: { model.draft[keyPath: key] }, set: { model.draft[keyPath: key] = $0 })
    }
    private func optionalBinding(_ key: WritableKeyPath<VocabularyFields, String?>) -> Binding<String> {
        Binding(get: { model.draft[keyPath: key] ?? "" }, set: { model.draft[keyPath: key] = $0 })
    }
    private func field(_ label: String, id: String, value: Binding<String>, lines: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).interfaceFont(.subheadline).foregroundStyle(.secondary)
            Group {
                if id == "lemma" { TextField(label, text: value) }
                else { TextField(label, text: value, axis: .vertical).lineLimit(lines) }
            }
                .tint(.blue).focused($focusedField, equals: id)
                .submitLabel(id == "lemma" ? .done : .return)
                .onSubmit { if id == "lemma" { focusedField = nil } }
                .font(LeximoryTypography.annotation(18, language: language)).lineSpacing(4)
                .padding(12).background(LeximoryPalette.paper, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityIdentifier("edit-\(id)")
        }
    }
}
