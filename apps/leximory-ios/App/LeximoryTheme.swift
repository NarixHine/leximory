import SwiftUI

/// Decorative motion holds still in Low Power Mode or while the device runs hot.
/// Motion that tells the reader something, such as a loading scene, keeps running.
@MainActor @Observable final class AmbientMotion {
    static let shared = AmbientMotion()
    private(set) var conserving = AmbientMotion.current
    private init() {
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.conserving = AmbientMotion.current }
            }
        }
    }
    private static var current: Bool {
        let info = ProcessInfo.processInfo
        return info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
    }
}

struct LeximoryUnavailableView<Actions: View>: View {
    let title: Text
    let systemImage: String
    let message: String?
    let actions: Actions

    init(_ title: String, systemImage: String, message: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.init(Text(title), systemImage: systemImage, message: message, actions: actions)
    }

    init(_ title: Text, systemImage: String, message: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        ContentUnavailableView {
            Label {
                title.displayFont(.title2)
                    .foregroundStyle(.primary)
            } icon: {
                Image(systemName: systemImage)
            }
        } description: {
            if let message {
                Text(message).interfaceFont(.body).foregroundStyle(.secondary)
            }
        } actions: {
            actions.interfaceFont(.body)
        }
    }
}

extension LeximoryUnavailableView where Actions == EmptyView {
    init(_ title: String, systemImage: String, message: String? = nil) {
        self.init(title, systemImage: systemImage, message: message) { EmptyView() }
    }
}

/// A first-load failure page for webpages, articles and ebooks. It continues the loading scene:
/// the same lawn, with the cat come to rest, above a display title, a plain explanation and the
/// corrective actions. The scene steps aside when the page is short or the type is very large.
struct LeximoryLoadFailureView: View {
    struct Action {
        let title: String
        let systemImage: String
        let identifier: String
        let perform: () -> Void
    }

    let title: String
    let message: String
    let retry: Action
    var secondary: Action?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.browserChromeHeight) private var chromeHeight

    var body: some View {
        GeometryReader { geometry in
            let height = max(0, geometry.size.height - chromeHeight)
            let sceneWidth = min(300, geometry.size.width * 0.66, height * 0.5)
            ScrollView {
                VStack(spacing: 0) {
                    if sceneWidth >= 180 && !typeSize.isAccessibilitySize {
                        scene(width: sceneWidth).padding(.bottom, 20)
                    }
                    Text(title)
                        .displayFont(.title2)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .interfaceFont(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                    VStack(spacing: 6) {
                        Button(action: retry.perform) {
                            Label(retry.title, systemImage: retry.systemImage)
                                .interfaceFont(.body, semibold: true)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 26)
                        }
                        .buttonStyle(.leximoryProminentText)
                        .accessibilityIdentifier(retry.identifier)
                        if let secondary {
                            Button(action: secondary.perform) {
                                Label(secondary.title, systemImage: secondary.systemImage)
                                    .interfaceFont(.body)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier(secondary.identifier)
                        }
                    }
                    .frame(maxWidth: 280)
                    .padding(.top, 28)
                }
                .padding(.horizontal, LeximoryLayout.pageInset * 2)
                .padding(.vertical, 24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .contentMargins(.bottom, chromeHeight, for: .scrollContent)
        }
        .modifier(LeximoryFadeIn())
    }

    private func scene(width: CGFloat) -> some View {
        let height = width * 0.56
        return ZStack {
            Image(uiImage: UIImage(named: scheme == .dark ? "lawn-dark.png" : "lawn.png") ?? UIImage())
                .resizable().scaledToFit()
            if let image = CatFrames.frames[0] {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: width * 0.32, height: width * 0.32 * 256 / 469)
                    .brightness(scheme == .dark ? -0.20 : 0)
                    .position(x: width * 0.5, y: height * 0.6)
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

enum LeximoryLayout {
    static let pageInset: CGFloat = 20
    static let cardInset: CGFloat = 14
    static let cardTitleBottom: CGFloat = 16
    static let cardRadius: CGFloat = 46
    static let innerCardRadius: CGFloat = 32
    static let readingMeasure: CGFloat = 640
    static let annotationMeasure: CGFloat = 512
    static let libraryMeasure: CGFloat = 640
    static let textGalleryMeasure: CGFloat = 880
}

struct LeximoryLoadingLabel: View {
    enum Typography { case inline, display }

    let title: String
    let tint: Color
    let typography: Typography
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if reduceMotion {
                    Image(systemName: "hourglass").font(.subheadline)
                } else {
                    ProgressView().controlSize(.small).tint(tint)
                }
            }
            .accessibilityHidden(true)

            Group {
                switch typography {
                case .inline: Text(title).interfaceFont(.subheadline)
                case .display: Text(title).displayFont(.headline)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tint)
    }
}

/// A primary action with an opaque ink fill and a subtle Liquid Glass finish.
/// The fill is painted explicitly so it stays solid whatever the system's glass
/// appearance setting; a sheen and rim supply the glass texture, and interactive
/// glass supplies the native press swell, so the label adds no press scale.
struct LeximoryProminentButtonStyle<S: Shape>: ButtonStyle {
    var shape: S
    var tint: Color = LeximoryPalette.actionFill
    var foreground: Color = LeximoryPalette.paper
    /// Inset for text buttons; icon buttons size their own label.
    var padding = EdgeInsets()

    func makeBody(configuration: Configuration) -> some View {
        ProminentLabel(configuration: configuration, style: self)
    }

    private struct ProminentLabel: View {
        let configuration: Configuration
        let style: LeximoryProminentButtonStyle
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            configuration.label
                .padding(style.padding)
                .foregroundStyle(style.foreground)
                .background { surface }
                .contentShape(style.shape)
                .glassEffect(.regular.tint(style.tint).interactive(isEnabled), in: style.shape)
                .opacity(isEnabled ? 1 : 0.42)
        }

        private var surface: some View {
            // Light catches the top edge of glass; a light fill needs a darker lower edge instead.
            let light = colorScheme == .dark ? Color.black : Color.white
            return ZStack {
                style.shape.fill(style.tint)
                style.shape.fill(LinearGradient(colors: [light.opacity(colorScheme == .dark ? 0 : 0.16), .clear],
                                                startPoint: .top, endPoint: .center))
                style.shape.stroke(LinearGradient(colors: [light.opacity(0.42), light.opacity(0.06), light.opacity(0.2)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
    }
}

extension ButtonStyle where Self == LeximoryProminentButtonStyle<Capsule> {
    /// A custom-sized capsule; the label sets its own frame.
    static var leximoryProminent: LeximoryProminentButtonStyle<Capsule> { .init(shape: Capsule()) }
    /// A text capsule with standard button insets.
    static var leximoryProminentText: LeximoryProminentButtonStyle<Capsule> { .leximoryProminentText() }
    static func leximoryProminentText(tint: Color = LeximoryPalette.actionFill) -> LeximoryProminentButtonStyle<Capsule> {
        .init(shape: Capsule(), tint: tint, padding: EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
    }
}

extension ButtonStyle where Self == LeximoryProminentButtonStyle<Circle> {
    static var leximoryProminentCircle: LeximoryProminentButtonStyle<Circle> { .init(shape: Circle()) }
}

struct LeximoryFadeIn: ViewModifier {
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0.55)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: appeared)
            .onAppear { appeared = true }
    }
}

/// The loading page: a watercolor lawn with the cat running across it, above a display caption.
/// Every full-page or sheet load uses it; only webpages keep the browser's own glass spinner.
/// The scene waits 200 ms so fast loads never flash it. When one loading page hands over to another,
/// as an opening text becomes its reader, the cat keeps running instead of blinking and restarting.
struct ReadingLoadingIndicator: View {
    let label: String
    /// Covers the content beneath once the scene appears, for loads layered over another page.
    var background: Color?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var origin = Date()
    @State private var showsScene = false
    init(_ label: String, background: Color? = nil) { self.label = label; self.background = background }

    var body: some View {
        GeometryReader { geometry in
            let width = min(560, geometry.size.width * 0.8, max(224, geometry.size.height * 0.58))
            VStack(spacing: 20) {
                if showsScene { lawn(width: width); caption }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { if showsScene, let background { background.ignoresSafeArea() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier(showsScene ? "reading-loading-scene" : "reading-loading-pending")
        .task {
            if let running = LoadingSceneHandoff.origin(at: .now) {
                origin = running
                showsScene = true
                LoadingSceneHandoff.appeared(origin)
                return
            }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard !Task.isCancelled else { return }
            origin = LoadingSceneHandoff.origin(at: .now) ?? Date()
            showsScene = true
            LoadingSceneHandoff.appeared(origin)
        }
        .onDisappear { if showsScene { LoadingSceneHandoff.disappeared(origin) } }
    }
    private var caption: some View {
        Text(label).displayFont(.headline)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, LeximoryLayout.pageInset)
    }
    private func lawn(width: CGFloat) -> some View {
        let height = width * 0.56
        return TimelineView(.animation(minimumInterval: 1.0 / 30,
            paused: reduceMotion || scenePhase != .active)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSince(origin)
            let phase = time.truncatingRemainder(dividingBy: 4)
            let outward = phase < 2
            let distance = (1 - cos(phase * .pi / 2)) / 2
            let turn = min(1, max(0, (phase.truncatingRemainder(dividingBy: 2) - 1.8) / 0.2))
            let facing = outward ? turn * 180 : 180 - turn * 180
            ZStack {
                Image(uiImage: UIImage(named: scheme == .dark ? "lawn-dark.png" : "lawn.png") ?? UIImage())
                    .resizable().scaledToFit()
                if let image = CatFrames.frames[reduceMotion ? 0 : 3 + Int(time * 8) % 3] {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: width * 0.32, height: width * 0.32 * 256 / 469)
                        .brightness(scheme == .dark ? -0.20 : 0)
                        .rotation3DEffect(.degrees(facing), axis: (x: 0, y: 1, z: 0))
                        .position(x: width * (0.27 + distance * 0.46), y: height * 0.63)
                }
            }.frame(width: width, height: height)
        }.accessibilityHidden(true)
    }
}

/// Lets a loading scene that replaces a visible one continue its cat's run.
@MainActor private enum LoadingSceneHandoff {
    private static var visible = 0
    private static var origin: Date?
    private static var endedAt: Date?

    static func origin(at now: Date) -> Date? {
        if visible > 0 { return origin }
        guard let endedAt, now.timeIntervalSince(endedAt) < 0.4 else { return nil }
        return origin
    }
    static func appeared(_ start: Date) {
        if visible == 0 { origin = start }
        visible += 1
    }
    static func disappeared(_ start: Date) {
        visible = max(0, visible - 1)
        if visible == 0 { origin = start; endedAt = Date() }
    }
}
