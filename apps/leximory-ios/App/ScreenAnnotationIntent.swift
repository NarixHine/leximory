#if !targetEnvironment(macCatalyst)
import AppIntents
import ImageIO
import LeximoryCore
import SwiftUI
import UniformTypeIdentifiers

struct ScreenAnnotationIntent: AppIntent, ProgressReportingIntent {
    static let title: LocalizedStringResource = "猫忆查"
    static let description = IntentDescription("查询屏幕上选中的词句，并保存到词汇仓库。", resultValueName: "释义")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let permissionKey = "screenAnnotation.allowsSharingScreenshot"

    @Parameter(
        title: "截图",
        supportedTypeIdentifiers: ["public.image"],
        requestValueDialog: "请提供要查询的屏幕截图。",
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("用猫忆查查询 \(\.$screenshot) 中选中的文字")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ShowsSnippetView {
        guard let configuration = AppConfiguration.bundled, let tokens = AccountTokens.bundled else {
            throw Failure.unavailable
        }

        if !UserDefaults.standard.bool(forKey: Self.permissionKey) {
            try await requestConfirmation(
                actionName: .send,
                dialog: "允许随时随地猫忆查在运行时将整张截图发送给第三方 AI 服务来查词吗？你可以在 Leximory 的「随时随地猫忆查」中撤回许可。"
            )
            try Task.checkCancellation()
            UserDefaults.standard.set(true, forKey: Self.permissionKey)
        }

        progress.totalUnitCount = -1
        progress.localizedDescription = String(localized: "正在查词")
        defer {
            progress.totalUnitCount = 1
            progress.completedUnitCount = 1
        }

        let jpeg = try await Self.prepareScreenshot(screenshot)
        let client = MobileClient(baseURL: configuration.apiURL, token: { rejected in
            try await tokens.token(rejected: rejected)
        })
        let result: ShortcutWordResult?
        do {
            result = try await client.annotateShortcutSelection(jpeg: jpeg)
        } catch {
            let cause = MobileClient.cause(of: error)
            if cause is CancellationError { throw cause }
            let service = cause as? MobileFailure
            if AccountSession.requiresSignIn(cause) || service?.error.code == "unauthenticated" {
                throw Failure.signIn
            }
            if service?.error.code == "quota_exceeded" { throw Failure.quota(try? await client.account()) }
            if service?.error.code == "language_unresolved" { throw Failure.language }
            if let connection = cause as? URLError,
               [.notConnectedToInternet, .networkConnectionLost].contains(connection.code) {
                throw Failure.connection
            }
            throw Failure.unavailable
        }
        guard let result else { throw Failure.noSelection }
        return .result(value: result.markdown, view: ScreenAnnotationSnippet(result: result))
    }

    private static func prepareScreenshot(_ file: IntentFile) async throws -> Data {
        let type = file.availableContentTypes.first { $0.conforms(to: .image) } ?? file.type ?? .image
        let screenshot: Data
        do {
            screenshot = try await file.data(contentType: type)
        } catch {
            try Task.checkCancellation()
            throw Failure.invalidScreenshot
        }
        guard let source = CGImageSourceCreateWithData(
            screenshot as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { throw Failure.invalidScreenshot }

        for (size, quality) in [(2300, 0.86), (2300, 0.65), (1600, 0.65)] {
            try Task.checkCancellation()
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ] as CFDictionary) else { throw Failure.invalidScreenshot }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw Failure.invalidScreenshot }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), data.length <= 2_000_000 { return data as Data }
        }
        throw Failure.invalidScreenshot
    }

    private enum Failure: LocalizedError {
        case signIn, invalidScreenshot, noSelection, language, quota(Account?), connection, unavailable

        var errorDescription: String? {
            switch self {
            case .signIn: String(localized: "请登录 Leximory 后重试。")
            case .invalidScreenshot: String(localized: "未能获取截图。请回到要查询的页面，再运行一次。")
            case .noSelection: String(localized: "请选中要查询的词句，再运行一次。")
            case .language: String(localized: "未能识别所选文字的语言。")
            case .quota(let account):
                account?.plan == "beginner"
                    ? String(localized: "\(AIAllowanceKind.definitions.exhaustedMessage(account?.definitions))你可以在 Leximory 的「设定」中升级。")
                    : AIAllowanceKind.definitions.exhaustedMessage(account?.definitions)
            case .connection: String(localized: "连接中断，请检查网络后再试。")
            case .unavailable: String(localized: "猫忆查暂时无法使用，请稍后再试。")
            }
        }
    }
}

private struct ScreenAnnotationSnippet: View {
    let result: ShortcutWordResult
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .title3) private var titleScale: CGFloat = 1

    private var language: String { learningLanguageName(result.language) }

    var body: some View {
        let titleSize = (sizeClass == .regular ? 22.0 : 20.0) * titleScale
        VStack(alignment: .leading, spacing: 12) {
            Text(ArticleMarkdownDocument.shortcutText(result.annotation.lemma, size: titleSize, language: language,
                                                      inline: .stronglyEmphasized))
                .typesettingLanguage(Locale.Language(identifier: result.language), isEnabled: result.language != "nl")
                .font(LeximoryTypography.annotation(titleSize, language: language, bold: true))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            section(String(localized: "释义"), content: result.annotation.definition)
            if let etymology = result.annotation.etymology, !etymology.isEmpty { section(String(localized: "语源"), content: etymology) }
            if let cognates = result.annotation.cognates, !cognates.isEmpty { section(String(localized: "同源词"), content: cognates) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        // Use the hierarchical style, not a Color, so Shortcuts can re-resolve it on appearance changes.
        .foregroundStyle(.primary)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func section(_ title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            // Shortcuts may drop UIKit cascades, so the interface label names its Hei face directly.
            Text(title).font(.custom("LeximoryHei-Regular", size: 14, relativeTo: .subheadline)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ShortcutMarkdownText(content: content, language: language, baseSize: sizeClass == .regular ? 17 : 16)
        }
    }
}
#endif
