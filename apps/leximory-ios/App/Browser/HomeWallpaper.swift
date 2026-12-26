import SwiftUI
import AVFoundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

enum HomeWallpaperAppearance: String, CaseIterable, Identifiable, Sendable {
    case light, dark
    var id: Self { self }
    var title: String { self == .light ? String(localized: "浅色") : String(localized: "深色") }
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
    init(_ scheme: ColorScheme) { self = scheme == .dark ? .dark : .light }
}

enum HomeWallpaperChoice: String, Codable, Sendable {
    case bundled, photo, solid

    var title: String {
        switch self {
        case .bundled: String(localized: "默认")
        case .photo: String(localized: "自选照片")
        case .solid: String(localized: "纯色")
        }
    }
}

struct HomeWallpaper: Sendable {
    let image: UIImage
    /// A seamless loop that starts on the still's exact frame and plays over it on Home.
    private(set) var loop: URL?
    private var catPosition: CGFloat?

    static let defaultLight = bundled(named: "HomeWallpaperLight", loops: true)
    static let defaultDark = bundled(named: "HomeWallpaperDark", loops: true)

    static func defaultWallpaper(for appearance: HomeWallpaperAppearance) -> Self? {
        appearance == .light ? defaultLight : defaultDark
    }

    private static func bundled(named name: String, loops: Bool = false) -> Self? {
        guard let image = UIImage(named: name) else { return nil }
        let loop = loops ? Bundle.main.url(forResource: name, withExtension: "mp4") : nil
        return Self(image: image, loop: loop, catPosition: 0.126)
    }

    static func prepare(_ data: Data) throws -> (wallpaper: Self, jpeg: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2560,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary),
              let canvas = CGContext(data: nil, width: thumbnail.width, height: thumbnail.height,
                bitsPerComponent: 8, bytesPerRow: thumbnail.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        canvas.setFillColor(UIColor.white.cgColor)
        canvas.fill(CGRect(x: 0, y: 0, width: thumbnail.width, height: thumbnail.height))
        canvas.draw(thumbnail, in: CGRect(x: 0, y: 0, width: thumbnail.width, height: thumbnail.height))
        guard let image = canvas.makeImage() else { throw CocoaError(.fileReadCorruptFile) }
        let jpeg = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return (Self(image: UIImage(cgImage: image)), jpeg as Data)
    }

    func imageFrame(in canvas: CGRect) -> CGRect {
        // In phone landscape the scrolling grid cuts through the cat. Frame the meadow to its right.
        let shortLandscape = canvas.height < 500 && canvas.width > canvas.height
        let visibleFraction = shortLandscape ? catPosition.map { 1 - $0 - 0.05 } ?? 1 : 1
        let scale = max(canvas.width / (image.size.width * visibleFraction), canvas.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        guard let catPosition else {
            return CGRect(x: canvas.midX - width / 2, y: canvas.midY - height / 2, width: width, height: height)
        }
        if shortLandscape {
            return CGRect(x: canvas.maxX - width, y: canvas.maxY - height, width: width, height: height)
        }
        // Frame the cat in the left margin on iPad. Stacked cards get the open part of the sky.
        let offset = canvas.width < 650 ? (width - canvas.width) / 2
            : min(width - canvas.width, max(0, width * catPosition - canvas.width * 0.12))
        return CGRect(x: canvas.minX - offset, y: canvas.maxY - height, width: width, height: height)
    }
}

@MainActor @Observable final class HomeWallpaperStore {
    private(set) var light = HomeWallpaper.defaultLight
    private(set) var dark = HomeWallpaper.defaultDark
    private(set) var lightChoice = HomeWallpaperChoice.bundled
    private(set) var darkChoice = HomeWallpaperChoice.bundled
    private(set) var loaded = false
    @ObservationIgnored private let directory: URL

    init(namespace: String, root: URL = URL.applicationSupportDirectory) {
        let key = SHA256.hash(data: Data(namespace.utf8)).map { String(format: "%02x", $0) }.joined()
        directory = root.appending(path: "HomeWallpapers/" + key, directoryHint: .isDirectory)
    }
    subscript(_ appearance: HomeWallpaperAppearance) -> HomeWallpaper? { appearance == .light ? light : dark }
    func choice(for appearance: HomeWallpaperAppearance) -> HomeWallpaperChoice { appearance == .light ? lightChoice : darkChoice }

    func load() async {
        guard !loaded else { return }
        let directory = directory
        let result = await Task.detached(priority: .userInitiated) {
            HomeWallpaperAppearance.allCases.map { appearance -> (HomeWallpaperChoice, HomeWallpaper?) in
                let photoURL = directory.appending(path: appearance.rawValue + ".jpg")
                let choice = (try? Data(contentsOf: directory.appending(path: appearance.rawValue + ".json")))
                    .flatMap { try? JSONDecoder().decode(HomeWallpaperChoice.self, from: $0) }
                    ?? (FileManager.default.fileExists(atPath: photoURL.path) ? .photo : .bundled)
                switch choice {
                case .solid: return (.solid, nil)
                case .photo:
                    if let data = try? Data(contentsOf: photoURL), let wallpaper = try? HomeWallpaper.prepare(data).wallpaper {
                        return (.photo, wallpaper)
                    }
                    return (.bundled, HomeWallpaper.defaultWallpaper(for: appearance))
                case .bundled: return (.bundled, HomeWallpaper.defaultWallpaper(for: appearance))
                }
            }
        }.value
        guard !loaded else { return }
        (lightChoice, light) = result[0]; (darkChoice, dark) = result[1]; loaded = true
    }

    func set(_ data: Data, for appearance: HomeWallpaperAppearance) async throws {
        let prepared = try await Task.detached(priority: .userInitiated) { try HomeWallpaper.prepare(data) }.value
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try prepared.jpeg.write(to: directory.appending(path: appearance.rawValue + ".jpg"), options: .atomic)
        try persist(.photo, for: appearance)
        if appearance == .light { light = prepared.wallpaper; lightChoice = .photo }
        else { dark = prepared.wallpaper; darkChoice = .photo }
    }

    func restoreDefault(_ appearance: HomeWallpaperAppearance) throws {
        try persist(.bundled, for: appearance)
        if appearance == .light { light = HomeWallpaper.defaultLight; lightChoice = .bundled }
        else { dark = HomeWallpaper.defaultDark; darkChoice = .bundled }
        try? FileManager.default.removeItem(at: directory.appending(path: appearance.rawValue + ".jpg"))
    }

    func useSolidColor(_ appearance: HomeWallpaperAppearance) throws {
        try persist(.solid, for: appearance)
        if appearance == .light { light = nil; lightChoice = .solid }
        else { dark = nil; darkChoice = .solid }
        try? FileManager.default.removeItem(at: directory.appending(path: appearance.rawValue + ".jpg"))
    }

    func removeAll() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        light = HomeWallpaper.defaultLight; lightChoice = .bundled
        dark = HomeWallpaper.defaultDark; darkChoice = .bundled
        loaded = true
    }

    private func persist(_ choice: HomeWallpaperChoice, for appearance: HomeWallpaperAppearance) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(choice).write(to: directory.appending(path: appearance.rawValue + ".json"), options: .atomic)
    }
}

private struct HomeWallpaperContext {
    let wallpaper: HomeWallpaper
    let bounds: CGRect
    let coordinateSpace: Namespace.ID
}
private extension EnvironmentValues {
    @Entry var homeWallpaperContext: HomeWallpaperContext? = nil
}

extension EnvironmentValues {
    var hasHomeWallpaper: Bool { homeWallpaperContext != nil }
}

private struct HomeWallpaperImage: View {
    let wallpaper: HomeWallpaper
    let size: CGSize
    /// Only Home itself plays the loop; blurred backdrops keep the still, where motion would not show.
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let frame = wallpaper.imageFrame(in: CGRect(origin: .zero, size: size))
        Image(uiImage: wallpaper.image)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .overlay {
                // The still stays beneath, so nothing changes until the first frame is ready.
                if animated, !reduceMotion, let loop = wallpaper.loop {
                    // Keyed by the clip, so switching appearance replaces the player instead of keeping the old loop.
                    HomeWallpaperLoop(url: loop, playing: scenePhase == .active).id(loop)
                }
            }
            .position(x: frame.midX, y: frame.midY)
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

/// Plays a bundled clip on a loop without AVPlayer. A player activates the app's audio session even when
/// muted and silent, which stops music from other apps; a sample-buffer layer never touches it.
private struct HomeWallpaperLoop: UIViewRepresentable {
    let url: URL
    let playing: Bool

    func makeUIView(context: Context) -> LoopView { LoopView(url: url) }
    func updateUIView(_ view: LoopView, context: Context) { view.setPlaying(playing) }
    static func dismantleUIView(_ view: LoopView, coordinator: ()) { view.stop() }

    /// The clip's compressed frames, read once and re-timed for each pass of the loop.
    struct Clip: @unchecked Sendable {
        let samples: [CMSampleBuffer]
        let duration: CMTime

        static func load(_ url: URL) async throws -> Self {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
            let duration = try await asset.load(.duration)
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
            var samples: [CMSampleBuffer] = []
            while let sample = output.copyNextSampleBuffer() {
                if CMSampleBufferGetNumSamples(sample) > 0 { samples.append(sample) }
            }
            guard !samples.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            return Self(samples: samples, duration: duration)
        }
    }

    final class LoopView: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        private var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
        private var renderer: AVSampleBufferVideoRenderer { displayLayer.sampleBufferRenderer }
        private let timebase: CMTimebase
        private var clip: Clip?
        private var nextSample = 0
        private var pass: Int64 = 0
        private var playing = false
        private var loading: Task<Void, Never>?

        init(url: URL) {
            var timebase: CMTimebase?
            CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &timebase)
            self.timebase = timebase!
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            displayLayer.videoGravity = .resize
            displayLayer.controlTimebase = self.timebase
            loading = Task { [weak self] in
                guard let clip = try? await Clip.load(url), !Task.isCancelled else { return }
                self?.start(clip)
            }
        }
        required init?(coder: NSCoder) { nil }

        func setPlaying(_ playing: Bool) {
            self.playing = playing
            // Decoding stops while the app is in the background; begin the loop afresh when it returns.
            if playing, let clip, renderer.requiresFlushToResumeDecoding || renderer.status == .failed { start(clip) }
            CMTimebaseSetRate(timebase, rate: playing && clip != nil ? 1 : 0)
        }

        func stop() {
            loading?.cancel()
            renderer.stopRequestingMediaData()
            CMTimebaseSetRate(timebase, rate: 0)
        }

        private func start(_ clip: Clip) {
            self.clip = clip
            renderer.stopRequestingMediaData()
            renderer.flush()
            nextSample = 0; pass = 0
            CMTimebaseSetTime(timebase, time: CMSampleBufferGetPresentationTimeStamp(clip.samples[0]))
            renderer.requestMediaDataWhenReady(on: .main) { [weak self] in
                MainActor.assumeIsolated { self?.enqueue() }
            }
            setPlaying(playing)
        }

        private func enqueue() {
            guard let clip else { return }
            while renderer.isReadyForMoreMediaData {
                if let sample = retimed(clip.samples[nextSample], by: CMTimeMultiply(clip.duration, multiplier: Int32(truncatingIfNeeded: pass))) {
                    renderer.enqueue(sample)
                }
                nextSample += 1
                if nextSample == clip.samples.count { nextSample = 0; pass += 1 }
            }
        }

        private func retimed(_ sample: CMSampleBuffer, by offset: CMTime) -> CMSampleBuffer? {
            guard offset != .zero else { return sample }
            var timing = CMSampleTimingInfo()
            guard CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing) == noErr else { return nil }
            timing.presentationTimeStamp = CMTimeAdd(timing.presentationTimeStamp, offset)
            if timing.decodeTimeStamp.isValid { timing.decodeTimeStamp = CMTimeAdd(timing.decodeTimeStamp, offset) }
            var copy: CMSampleBuffer?
            guard CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample,
                    sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr else { return nil }
            return copy
        }
    }
}

struct HomeWallpaperSurface<Content: View>: View {
    let wallpaper: HomeWallpaper?
    var usesSystemBackground = false
    @ViewBuilder let content: Content
    @State private var bounds = CGRect.zero
    @Namespace private var wallpaperCoordinates
    var body: some View {
        let coordinates = wallpaperCoordinates
        return content
            .environment(\.homeWallpaperContext, wallpaper.map { .init(wallpaper: $0, bounds: bounds, coordinateSpace: coordinates) })
            .background {
                if let wallpaper {
                    GeometryReader { geometry in
                        HomeWallpaperImage(wallpaper: wallpaper, size: geometry.size, animated: true)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(coordinates)) } action: { bounds = $0 }
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                } else {
                    (usesSystemBackground ? Color(uiColor: .systemBackground) : LeximoryPalette.paper).ignoresSafeArea()
                }
            }
            .coordinateSpace(name: coordinates)
    }
}

/// The wallpaper behind the tab overview, framed as Home frames it so the two line up.
/// How far Home has come into focus beneath the tab overview, from 0 to 1.
@MainActor @Observable final class HomeRevealFocus {
    var value: CGFloat = 0
}

/// Home beneath the tab overview is as soft as the overview's own desk, and sharpens as it is uncovered.
struct HomeRevealBlur: ViewModifier {
    let focus: HomeRevealFocus
    let active: Bool
    func body(content: Content) -> some View {
        content.blur(radius: active ? 6 * (1 - focus.value) : 0)
    }
}

struct HomeWallpaperBackdrop: View {
    let wallpaper: HomeWallpaper
    let blurRadius: CGFloat
    var body: some View {
        GeometryReader { geometry in
            HomeWallpaperImage(wallpaper: wallpaper, size: geometry.size)
                .blur(radius: blurRadius, opaque: true)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct HomeWallpaperGlassBackdrop: View {
    let cornerRadius: CGFloat
    let blurRadius: CGFloat
    @Environment(\.homeWallpaperContext) private var context

    var body: some View {
        GeometryReader { geometry in
            if let context, context.bounds.width > 0, context.bounds.height > 0 {
                let frame = geometry.frame(in: .named(context.coordinateSpace))
                HomeWallpaperImage(wallpaper: context.wallpaper, size: context.bounds.size)
                    .offset(x: context.bounds.minX - frame.minX, y: context.bounds.minY - frame.minY)
                    .blur(radius: blurRadius, opaque: true)
                    .accessibilityHidden(true)
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Labels over a wallpaper read as Home Screen labels do: white, lifted by a soft shadow, whatever lies
/// beneath. Over a solid color they take the ordinary system ink.
struct HomeWallpaperLabel: ViewModifier {
    let onWallpaper: Bool
    var secondary = false
    @ViewBuilder func body(content: Content) -> some View {
        if onWallpaper {
            content.foregroundStyle(Color.white.opacity(secondary ? 0.82 : 1))
                .shadow(color: .black.opacity(0.4), radius: 4)
        } else {
            content.foregroundStyle(secondary ? Color.secondary : Color.primary)
        }
    }
}
private struct WallpaperInk: ViewModifier {
    let secondary: Bool
    @Environment(\.hasHomeWallpaper) private var onWallpaper
    func body(content: Content) -> some View {
        content.modifier(HomeWallpaperLabel(onWallpaper: onWallpaper, secondary: secondary))
    }
}
extension View {
    func homeWallpaperInk(secondary: Bool = false) -> some View { modifier(WallpaperInk(secondary: secondary)) }
}
