#if !targetEnvironment(macCatalyst)
import AppIntents
import ImageIO
import LeximoryCore
import SwiftUI
import UniformTypeIdentifiers

struct ScreenAnnotationIntent: AppIntent, ProgressReportingIntent {
    static let title: LocalizedStringResource = "注释屏幕选区"
    static let description = IntentDescription("根据截图中的选区和上下文解释词句。", resultValueName: "语境注释（Markdown）")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let permissionKey = "screenAnnotation.allowsSharingScreenshot"

    @Parameter(
        title: "截图",
        supportedTypeIdentifiers: ["public.image"],
        requestValueDialog: "请传入截取屏幕操作的截图。",
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("注释 \(\.$screenshot) 中选中的文字")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ShowsSnippetView {
        guard UserDefaults.standard.bool(forKey: Self.permissionKey) else { throw Failure.permission }
        guard let configuration = AppConfiguration.bundled, let tokens = AccountTokens.bundled else {
            throw Failure.unavailable
        }

        progress.totalUnitCount = -1
        progress.localizedDescription = "正在理解选中文字"
        defer {
            progress.totalUnitCount = 1
            progress.completedUnitCount = 1
        }

        let jpeg = try Self.prepareScreenshot(screenshot)
        let client = MobileClient(baseURL: configuration.apiURL, token: { rejected in
            try await tokens.token(rejected: rejected)
        })
        let annotation: ShortcutSelectionAnnotation?
        do {
            annotation = try await client.annotateShortcutSelection(jpeg: jpeg)
        } catch {
            let cause = MobileClient.cause(of: error)
            if cause is CancellationError { throw cause }
            let service = cause as? MobileFailure
            if AccountSession.requiresSignIn(cause) || service?.error.code == "unauthenticated" {
                throw Failure.signIn
            }
            if service?.error.code == "quota_exceeded" { throw Failure.quota }
            throw Failure.unavailable
        }
        guard let annotation else { throw Failure.noSelection }
        return .result(
            value: annotation.selection + "\n\n" + annotation.explanation,
            view: ScreenAnnotationSnippet(selection: annotation.selection, explanation: annotation.explanation)
        )
    }

    private static func prepareScreenshot(_ file: IntentFile) throws -> Data {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let source = if let url = file.fileURL {
            CGImageSourceCreateWithURL(url as CFURL, options)
        } else {
            CGImageSourceCreateWithData(file.data as CFData, options)
        }
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2300,
        ] as CFDictionary) else { throw Failure.invalidScreenshot }

        for quality in [0.86, 0.65] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw Failure.invalidScreenshot }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), data.length <= 2_000_000 { return data as Data }
        }
        throw Failure.invalidScreenshot
    }

    private enum Failure: LocalizedError {
        case permission, signIn, invalidScreenshot, noSelection, quota, unavailable

        var errorDescription: String? {
            switch self {
            case .permission: "请在 Leximory 的「账号 → 语境注释」中允许发送截图。"
            case .signIn: "请先登录 Leximory。"
            case .invalidScreenshot: "无法读取截图，请重新运行快捷指令。"
            case .noSelection: "截图里没有清晰的选区。请保持文字选中，再运行一次。"
            case .quota: "本月 AI 注解额度已用完。"
            case .unavailable: "暂时无法生成语境注释，请稍后再试。"
            }
        }
    }
}

private struct ScreenAnnotationSnippet: View {
    let selection: String
    let explanation: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(selection)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ShortcutMarkdownText(content: explanation)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
