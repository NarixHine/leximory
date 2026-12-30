import SwiftUI
import PDFKit
import LeximoryCore

/// Offers to repair a PDF whose text does not match its pages, and runs the
/// repair for the reading session. The check runs once per file version on this
/// device and only reads a few pages.
@MainActor @Observable final class PDFTextRepairModel {
    enum Phase: Equatable {
        case idle
        case reading(completed: Int, total: Int)
        case saving
    }

    let textID: String
    let writable: Bool
    var online = true
    var presented = false
    /// Whether this book's text needs repair. Stays true while a repair runs.
    private(set) var needed = false
    private(set) var phase: Phase = .idle
    private(set) var failure: String?

    /// The file as it stands, including an outline saved during this session.
    @ObservationIgnored private let source: () -> Data?
    @ObservationIgnored private let version: String
    @ObservationIgnored private let language: String
    /// Uploads the repaired file and returns the new file version.
    @ObservationIgnored private let replace: (Data) async throws -> String?
    @ObservationIgnored private var analysis: (source: Data, result: PDFTextRepair.Analysis)?
    @ObservationIgnored private var assessment: Task<Void, Never>?
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var work: Task<PDFTextRepair.Analysis?, any Error>?

    init(textID: String, version: String, language: String, writable: Bool,
         source: @escaping () -> Data?, replace: @escaping (Data) async throws -> String?) {
        self.textID = textID; self.version = version; self.source = source
        self.language = language; self.writable = writable; self.replace = replace
        needed = writable && Self.verdict(textID: textID, version: version) == true
    }

    var busy: Bool { phase != .idle }
    var canStart: Bool { writable && online && !busy }
    /// Share of the work done, for the button's ring.
    var fraction: Double? {
        switch phase {
        case .idle: nil
        case .reading(let completed, let total): total > 0 ? 0.92 * Double(completed) / Double(total) : 0
        case .saving: 0.96
        }
    }

    /// Reads a few pages around `page` to find out whether the repair is needed.
    func assess(around page: Int) {
        let known = Self.verdict(textID: textID, version: version)
        guard writable, assessment == nil, known != true, let data = source() else { return }
        assessment = Task { [language, textID, version] in
            let result = await Task.detached(priority: .utility) {
                // A file an earlier repair left with its structure in place still needs it
                // removed, whatever was recorded for it then.
                if (try? PDFIncrementalEditor.earlierRepairToFinish(data)) != nil { return true }
                guard known == nil else { return false }
                return await PDFTextRepair.needsRepair(data: data, language: language, around: page)
            }.value
            guard !Task.isCancelled else { return }
            if known == nil || result { Self.record(result, textID: textID, version: version) }
            if !busy { needed = result }
        }
    }

    func start() {
        guard canStart else { return }
        failure = nil
        phase = analysis != nil && analysis?.source == source() ? .saving : .reading(completed: 0, total: 0)
        run = Task { await perform() }
    }

    func cancel() {
        guard case .reading = phase else { return }
        work?.cancel(); run?.cancel()
        phase = .idle
    }

    func stop() {
        assessment?.cancel(); work?.cancel(); run?.cancel()
    }

    private func perform() async {
        do {
            // An outline saved meanwhile changes the file; read it again so the repair keeps it.
            while analysis == nil || analysis?.source != source() {
                guard let data = source() else { throw PDFTextRepair.Failure.unreadable }
                analysis = nil
                phase = .reading(completed: 0, total: 0)
                let progress: @Sendable (Int, Int) -> Void = { [weak self] completed, total in
                    Task { @MainActor in self?.report(completed, of: total) }
                }
                let reading = Task.detached(priority: .userInitiated) { [language] in
                    try await PDFTextRepair.analyze(data: data, language: language, progress: progress)
                }
                work = reading
                guard let found = try await reading.value else {
                    // Every page already matches; nothing to change.
                    Self.record(false, textID: textID, version: version)
                    needed = false; phase = .idle; presented = false
                    return
                }
                try Task.checkCancellation()
                analysis = (data, found)
            }
            guard let analysis = analysis?.result else { return }
            phase = .saving
            let newVersion: String?
            do {
                newVersion = try await replace(try await Self.output(analysis, limit: EbookFileLimit.subscriberBytes))
            } catch where Self.code(of: error) == "ebook_subscription_required" {
                // A free plan takes smaller files; redrawn pages can be compressed further.
                guard let smaller = try? await Self.output(analysis, limit: EbookFileLimit.standardBytes) else { throw error }
                newVersion = try await replace(smaller)
            }
            if let newVersion { Self.record(false, textID: textID, version: newVersion) }
            self.analysis = nil
            needed = false; phase = .idle; presented = false
        } catch {
            phase = .idle
            guard !(error is CancellationError) else { return }
            failure = Self.message(for: error)
        }
    }

    private func report(_ completed: Int, of total: Int) {
        guard case .reading(let current, _) = phase, completed >= current else { return }
        phase = .reading(completed: completed, total: total)
    }

    private nonisolated static func output(_ analysis: PDFTextRepair.Analysis, limit: Int) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { try analysis.output(sizeLimit: limit) }.value
    }

    private static func code(of error: any Error) -> String? {
        (MobileClient.cause(of: error) as? MobileFailure)?.error.code
    }

    private static func message(for error: any Error) -> String {
        if let failure = error as? PDFTextRepair.Failure {
            return failure == .tooLarge ? String(localized: "识别后的文件过大，无法保存。") : String(localized: "这份 PDF 暂时无法识别。")
        }
        if let failure = MobileClient.cause(of: error) as? MobileFailure {
            switch failure.error.code {
            case "ebook_subscription_required": return failure.error.message
            case "inaccessible", "unauthenticated", "stale_revision": return String(localized: "这份 PDF 已更新或暂不可修改，请重新打开。")
            default: break
            }
        }
        return String(localized: "文字未能保存，请再试一次。")
    }

    // MARK: - Verdicts

    private static func key(textID: String, version: String) -> String { "pdfTextRepair.\(textID).\(version).v2" }

    static func verdict(textID: String, version: String) -> Bool? {
        UserDefaults.standard.object(forKey: key(textID: textID, version: version)) as? Bool
    }

    static func record(_ needed: Bool, textID: String, version: String) {
        UserDefaults.standard.set(needed, forKey: key(textID: textID, version: version))
    }
}

/// The repair's popover: what is wrong, the one action, and its progress.
struct PDFTextRepairPanel: View {
    let model: PDFTextRepairModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("重新识别文字").displayFont(.headline).accessibilityAddTraits(.isHeader)
            Text("此 PDF 的文字与其呈现有错位，可能影响选中词汇，可点击按钮自动修复。")
                .interfaceFont(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            switch model.phase {
            case .idle:
                Button { model.start() } label: {
                    Text(model.failure == nil ? String(localized: "重新识别") : String(localized: "重试"))
                        .interfaceFont(.body, semibold: true)
                        .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.leximoryProminentText)
                .disabled(!model.canStart)
                .accessibilityIdentifier("pdf-text-repair-start")
                Text(model.failure ?? (model.online ? String(localized: "识别时可以继续阅读，完成后自动更新。") : String(localized: "连接网络后可重新识别。")))
                    .interfaceFont(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pdf-text-repair-note")
            case .reading(let completed, let total):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: Double(completed), total: Double(max(total, 1))).tint(LeximoryPalette.sage)
                    HStack {
                        Text(total > 0 ? String(localized: "正在识别第 \(min(completed + 1, total)) 页，共 \(total) 页") : String(localized: "正在识别"))
                            .interfaceFont(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        Spacer(minLength: 8)
                        Button("停止") { model.cancel() }.interfaceFont(.footnote)
                            .frame(minHeight: 44).contentShape(.rect)
                            .accessibilityIdentifier("pdf-text-repair-cancel")
                    }
                }
                .accessibilityElement(children: .contain)
            case .saving:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text("正在保存").interfaceFont(.subheadline).foregroundStyle(.secondary)
                }.frame(minHeight: 44)
            }
        }
        .foregroundStyle(LeximoryPalette.ink)
        .padding(20)
        .frame(width: 320, alignment: .leading)
        .presentationCompactAdaptation(.popover)
    }
}

/// The reader tool: the Live Text symbol, ringed with progress while a repair runs.
struct PDFTextRepairIcon: View {
    let model: PDFTextRepairModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "text.viewfinder").font(.system(size: 17))
            .overlay {
                if let fraction = model.fraction {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(LeximoryPalette.sage, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 30, height: 30)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fraction)
                        .accessibilityHidden(true)
                }
            }
    }
}
