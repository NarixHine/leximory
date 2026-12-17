import SwiftUI

struct PDFOutlineControls: View {
    let model: PDFOutlineModel?
    let readOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    generationButton.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    historyButtons.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 6) {
                    generationButton
                    historyButtons
                }
            }
            if let model {
                if let error = model.error {
                    Text(error).foregroundStyle(.secondary)
                } else if !model.busy, let reason = model.unavailableReason {
                    Text(reason).foregroundStyle(.secondary)
                } else if !model.busy, model.exhausted {
                    AllowanceExhaustedNotice(kind: .definitions, role: .subheadline) {
                        Task { await model.refreshAllowance() }
                    }
                }
            } else {
                Text("暂时无法生成目录。").foregroundStyle(.secondary)
            }
        }
        .interfaceFont(.subheadline)
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .tint(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .task { await model?.refreshAllowance() }
    }

    private var generationButton: some View {
        Button {
            model?.start()
        } label: {
            HStack(spacing: 8) {
                if model?.busy == true { ProgressView().controlSize(.small).accessibilityHidden(true) }
                Text(model?.busy == true ? (model?.generating == true ? String(localized: "正在生成目录") : String(localized: "正在保存目录")) : String(localized: "AI 生成目录"))
            }
            .frame(minHeight: 28)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        .disabled(readOnly || model?.canGenerate != true)
        .accessibilityIdentifier("pdf-outline-generate")
        .accessibilityHint("每次生成消耗 1 额度。生成时可关闭目录继续阅读。")
    }

    @ViewBuilder private var historyButtons: some View {
        if let model, model.canUndo || model.canRedo {
            HStack(spacing: 8) {
                Button("撤销") { model.start(.undo) }
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    .disabled(readOnly || !model.canRestore || !model.canUndo)
                    .accessibilityHint("恢复上一次目录，不消耗额度")
                Button("重做") { model.start(.redo) }
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    .disabled(readOnly || !model.canRestore || !model.canRedo)
                    .accessibilityHint("重新应用生成的目录，不消耗额度")
            }
        }
    }
}
