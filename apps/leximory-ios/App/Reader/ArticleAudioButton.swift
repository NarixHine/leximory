import SwiftUI
import LeximoryCore

@MainActor @Observable final class ArticleAudioModel {
    struct Request {
        let id = UUID()
        let document: ReadingDocument
        let awaitsAnnotations: Bool
    }
    enum State {
        case idle
        case generating(Request)
        case ready(String)
        case failed(String)
        case quotaExhausted
    }

    private(set) var state: State = .idle
    private(set) var canGenerate = false
    @ObservationIgnored private var document: ReadingDocument?
    @ObservationIgnored private var confirmedAudioID: String?
    @ObservationIgnored private var awaitsAnnotations = false

    var request: Request? {
        if case .generating(let request) = state { return request }
        return nil
    }
    var audioID: String? {
        if case .ready(let id) = state { return id }
        return nil
    }
    var failure: String? {
        if case .failed(let message) = state { return message }
        return nil
    }
    var quotaExhausted: Bool { if case .quotaExhausted = state { true } else { false } }

    func update(document: ReadingDocument?, audioID: String?, canGenerate: Bool,
                awaitsAnnotations: Bool = false, annotationRefresh: Bool = false) {
        let sameText = self.document.map { document?.hasSameArticleText(as: $0) == true } ?? false
        self.document = document
        self.awaitsAnnotations = awaitsAnnotations
        self.canGenerate = canGenerate
        confirmedAudioID = audioID ?? (sameText ? confirmedAudioID : nil)
        if canGenerate, let request, sameText || (annotationRefresh && request.awaitsAnnotations) { return }
        if let confirmedAudioID { state = .ready(confirmedAudioID) }
        else if !sameText || !canGenerate { state = .idle }
    }

    func start() {
        guard canGenerate, audioID == nil, request == nil, let document else { return }
        state = .generating(Request(document: document, awaitsAnnotations: awaitsAnnotations))
    }

    @discardableResult
    func finish(_ request: Request, with result: Result<String, Error>) -> Bool {
        guard self.request?.id == request.id else { return false }
        switch result {
        case .success(let id):
            confirmedAudioID = id
            state = .ready(id)
        case .failure(let error):
            if let confirmedAudioID { state = .ready(confirmedAudioID) }
            else if let failure = MobileClient.cause(of: error) as? MobileFailure {
                state = failure.error.code == "quota_exceeded" ? .quotaExhausted : .failed(failure.error.message)
            } else {
                state = .failed(String(localized: "全文录音暂未生成，请重试。"))
            }
        }
        return true
    }
}

struct ArticleAudioButton: View {
    let textID: TextID
    let title: String
    let online: Bool
    let model: ArticleAudioModel
    let playback: PlaybackController

    var body: some View {
        let active = playback.source.flatMap { $0.textID == textID ? $0.audioID : nil }
        let audioID = active ?? model.audioID
        let generating = model.request != nil
        if audioID != nil || model.canGenerate {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    if let audioID {
                        playback.play(textID: textID, audioID: audioID, title: title)
                    } else {
                        model.start()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if generating {
                            ProgressView().controlSize(.small).accessibilityHidden(true)
                        } else {
                            Image(systemName: audioID == nil ? "waveform.badge.plus" : "play.fill")
                                .foregroundStyle(online ? LeximoryPalette.sage : Color.secondary)
                                .accessibilityHidden(true)
                        }
                        Text(generating ? String(localized: "正在准备朗读") : String(localized: "朗读全文"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .interfaceFont(.subheadline)
                }
                .buttonStyle(ArticleAudioActionStyle())
                .disabled(generating || !online)
                .accessibilityIdentifier(audioID == nil ? "generate-article-audio" : "play-article-audio")
                if model.quotaExhausted {
                    AllowanceExhaustedNotice(kind: .audio) { model.start() }
                } else if let failure = model.failure {
                    Text(failure).interfaceFont(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ArticleAudioActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(LeximoryPalette.cover, in: .capsule)
            .overlay {
                Capsule().strokeBorder(isEnabled ? LeximoryPalette.sage : LeximoryPalette.secondaryBorder, lineWidth: 1)
            }
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
