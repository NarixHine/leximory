import PDFKit
import SwiftUI

struct PDFContentsTray: View {
    let reader: EbookReaderState
    let data: Data?
    let navigate: (String) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var openings = PDFPageOpenings()
    @State private var confirmReplacement = false

    private var model: PDFOutlineModel? { reader.pdfOutline }
    private var showsPages: Bool {
        if model?.hasOutline == false { return true }
        return reader.chapters.allSatisfy { $0.title == $0.location }
    }

    private var fittedHeight: CGFloat {
        let feedback = model?.busy == true || model?.error != nil || model?.unavailableReason != nil
        let header: CGFloat = model?.showsExhaustedNotice == true ? 240 : (feedback ? 192 : 148)
        return min(540, CGFloat(reader.chapters.count) * (showsPages ? 68 : 52) + header)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        generationHeader
                        entries
                    }
                }
                .onAppear {
                    if let currentID, currentID != reader.chapters.first?.id { proxy.scrollTo(currentID, anchor: .center) }
                }
            }
            .background(LeximoryPalette.paper)
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(LeximoryPalette.ink)
        .frame(idealHeight: fittedHeight)
        .presentationCompactAdaptation(.sheet)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationBackground(LeximoryPalette.paper)
        .sensoryFeedback(.success, trigger: model?.revision) { _, revision in
            revision != nil && scenePhase == .active
        }
        .task {
            if model?.allowance != nil || model?.allowanceFailed == true {
                await model?.refreshAllowance()
            }
        }
    }

    private var detents: Set<PresentationDetent> {
        if typeSize.isAccessibilitySize || verticalSizeClass == .compact { return [.large] }
        return fittedHeight < 360 ? [.height(fittedHeight), .large] : [.medium, .large]
    }

    private var generationHeader: some View {
        VStack(spacing: 0) {
            if let model, model.showsExhaustedNotice {
                VStack(spacing: 6) {
                    Text("用 AI 生成目录")
                        .interfaceFont(.body, semibold: true)
                    Text(AIAllowanceKind.definitions.exhaustedMessage(model.allowance))
                        .interfaceFont(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280)
                .padding(.vertical, 12)
            }
            controls
            if model?.busy == true {
                LeximoryLoadingLabel(
                    title: model?.generating == true ? String(localized: "正在生成目录") : String(localized: "正在保存目录"),
                    tint: LeximoryPalette.muted, typography: .inline
                )
                .frame(minHeight: 44)
            } else if let message = model?.error ?? model?.unavailableReason {
                Text(message)
                    .interfaceFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { actions }.fixedSize(horizontal: true, vertical: false)
            VStack(spacing: 4) { actions }
        }
        .controlSize(.regular)
    }

    @ViewBuilder private var actions: some View {
        if let model, model.showsExhaustedNotice {
            UpgradeButton(prominent: true) {
                Task { await model.refreshAllowance() }
            }
        } else {
            generateButton
        }
        if let model, let action = model.restoreAction {
            Button { model.start(action) } label: {
                Label(action == .undo ? String(localized: "撤销") : String(localized: "重做"),
                      systemImage: action == .undo ? "arrow.uturn.backward" : "arrow.uturn.forward")
                    .interfaceFont(.body)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(reader.readOnly || !model.canRestore)
        }
    }

    private var generateButton: some View {
        Button {
            if model?.hasPendingGeneration == true { model?.start() }
            else if model?.allowanceFailed == true { Task { await model?.refreshAllowance() } }
            else if model?.hasOutline == true { confirmReplacement = true }
            else { model?.start() }
        } label: {
            Group {
                if model?.hasPendingGeneration == true {
                    Label("重试保存", systemImage: "arrow.clockwise")
                } else if model?.allowanceFailed == true {
                    Label("重试", systemImage: "arrow.clockwise")
                } else {
                    Label("生成目录", systemImage: "sparkles")
                }
            }
            .interfaceFont(.body, semibold: true)
            .frame(minHeight: 20)
        }
        .buttonStyle(.leximoryProminentText)
        .disabled(reader.readOnly || (model?.canGenerate != true && model?.allowanceFailed != true))
        .accessibilityIdentifier("pdf-outline-generate")
        .confirmationDialog("替换当前目录？", isPresented: $confirmReplacement, titleVisibility: .visible) {
            Button("生成并替换") { model?.start() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("关闭这份 PDF 前可以撤销替换。")
        }
    }

    private var currentID: UUID? {
        let page = Int(reader.location ?? "1") ?? 1
        return reader.chapters.last { (Int($0.location) ?? .max) <= page }?.id
    }

    private var entries: some View {
        let selected = currentID
        let pages = showsPages
        return LazyVStack(spacing: 0) {
            ForEach(reader.chapters) { chapter in
                if chapter.id != reader.chapters.first?.id { Divider() }
                Button { navigate(chapter.location) } label: {
                    PDFContentsRow(chapter: chapter, current: chapter.id == selected,
                                   openings: openings, data: pages ? data : nil)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(pages ? chapter.location : chapter.title)
                .accessibilityAddTraits(chapter.id == selected ? .isSelected : [])
                .id(chapter.id)
            }
        }
        .padding(.horizontal, 20)
    }
}

private struct PDFContentsRow: View {
    let chapter: EbookChapter
    let current: Bool
    let openings: PDFPageOpenings
    let data: Data?
    @State private var opening: String?

    var body: some View {
        let page = Int(chapter.location) ?? 1
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                if let opening {
                    Text(opening).lineLimit(2)
                } else if data != nil {
                    Text("第\(page)页")
                } else {
                    Text(chapter.title).padding(.leading, CGFloat(min(chapter.depth, 5)) * 14)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if current {
                Image(systemName: "checkmark").accessibilityHidden(true)
            }
            if opening != nil || data == nil {
                Text(chapter.location).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityLabel("第\(page)页")
            }
        }
        .interfaceFont(.body)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .task(id: chapter.id) {
            guard let data else { return }
            opening = await openings.opening(page: page, data: data)
        }
    }
}

/// Read only visible pages and their neighbors, away from the reader's live PDFKit document.
actor PDFPageOpenings {
    private var document: PDFDocument?
    private var lines: [Int: [String]] = [:]

    func opening(page: Int, data: Data) -> String? {
        guard !Task.isCancelled else { return nil }
        if document == nil { document = PDFDocument(data: data) }
        guard let document, page > 0, page <= document.pageCount else { return nil }
        func firstLines(_ number: Int) -> [String] {
            guard number > 0, number <= document.pageCount else { return [] }
            if let cached = lines[number] { return cached }
            let text = document.page(at: number - 1)?.string ?? ""
            let result = text.prefix(1024).split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.contains(where: \.isLetter) }
            lines[number] = Array(result.prefix(3))
            return lines[number] ?? []
        }
        let candidates = firstLines(page)
        guard let first = candidates.first else { return nil }
        guard candidates.count > 1 else { return first }
        let neighbors = [page - 1, page + 1, page - 2, page + 2]
        for number in neighbors where firstLines(number).first == first {
            return candidates[1]
        }
        return first
    }
}
