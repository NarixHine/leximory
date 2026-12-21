import SwiftUI

struct PDFOutlineControls: View {
    let model: PDFOutlineModel?
    let readOnly: Bool
    @State private var confirmReplacement = false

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
                if model.busy {
                    Text("可以关闭目录继续阅读。").foregroundStyle(.secondary)
                } else if let error = model.error {
                    Text(error).foregroundStyle(.secondary)
                } else if let reason = model.unavailableReason {
                    Text(reason).foregroundStyle(.secondary)
                } else if model.exhausted {
                    AllowanceExhaustedNotice(kind: .definitions, role: .subheadline) {
                        Task { await model.refreshAllowance() }
                    }
                } else if model.allowanceFailed {
                    Button("重试加载额度") { Task { await model.refreshAllowance() } }
                } else if model.allowance == nil {
                    ProgressView().controlSize(.small)
                }
                if model.canGenerate && !model.hasPendingSave {
                    Text("每次生成消耗 1 额度。生成时可关闭目录继续阅读。").foregroundStyle(.secondary)
                }
            } else {
                Text("暂时无法生成目录。").foregroundStyle(.secondary)
            }
        }
        .interfaceFont(.subheadline)
        .buttonStyle(.borderless)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .tint(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .task { await model?.refreshAllowance() }
    }

    private var generationButton: some View {
        Button {
            if model?.hasOutline == true && model?.hasPendingSave != true { confirmReplacement = true }
            else { model?.start() }
        } label: {
            HStack(spacing: 8) {
                if model?.busy == true { ProgressView().controlSize(.small).accessibilityHidden(true) }
                if model?.busy == true {
                    Text(model?.generating == true ? String(localized: "正在生成目录") : String(localized: "正在保存目录"))
                } else if model?.hasPendingSave == true {
                    Text("重试保存")
                } else {
                    Label("AI 生成目录", systemImage: "sparkles")
                }
            }
            .frame(minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44).contentShape(Rectangle())
        .disabled(readOnly || model?.canGenerate != true)
        .accessibilityIdentifier("pdf-outline-generate")
        .confirmationDialog("替换当前目录？", isPresented: $confirmReplacement, titleVisibility: .visible) {
            Button("生成并替换") { model?.start() }
        } message: {
            Text("生成将消耗 1 额度。关闭这份 PDF 前可以撤销替换。")
        }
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
