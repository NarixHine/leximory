import SwiftUI
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

enum HomeWallpaperAppearance: String, CaseIterable, Identifiable, Sendable {
    case light, dark
    var id: Self { self }
    var title: String { self == .light ? "浅色" : "深色" }
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
    init(_ scheme: ColorScheme) { self = scheme == .dark ? .dark : .light }
}

enum HomeWallpaperChoice: String, Codable, Sendable {
    case bundled, photo, solid

    var title: String {
        switch self {
        case .bundled: "默认"
        case .photo: "自选照片"
        case .solid: "纯色"
        }
    }
}

struct HomeWallpaper: Sendable {
    let image: UIImage
    private let luminance: [Double]
    private var catPosition: CGFloat?
    private static let sampleSize = 48

    static let defaultLight = bundled(named: "HomeWallpaperLight", catPosition: 0.126)
    static let defaultDark = bundled(named: "HomeWallpaperDark", catPosition: 0.184)

    static func defaultWallpaper(for appearance: HomeWallpaperAppearance) -> Self? {
        appearance == .light ? defaultLight : defaultDark
    }

    private static func bundled(named name: String, catPosition: CGFloat) -> Self? {
        guard let image = UIImage(named: name), let cgImage = image.cgImage else { return nil }
        return Self(image: image, luminance: samples(cgImage), catPosition: catPosition)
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
        return (Self(image: UIImage(cgImage: image), luminance: samples(image)), jpeg as Data)
    }

    private static func samples(_ image: CGImage) -> [Double] {
        let size = sampleSize
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size,
                bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        func linear(_ byte: UInt8) -> Double {
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return stride(from: 0, to: bytes.count, by: 4).map {
            0.2126 * linear(bytes[$0]) + 0.7152 * linear(bytes[$0 + 1]) + 0.0722 * linear(bytes[$0 + 2])
        }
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

    func usesLightInk(in rect: CGRect, canvas: CGRect) -> Bool {
        guard canvas.width > 0, canvas.height > 0 else { return false }
        let frame = imageFrame(in: canvas)
        let visible = rect.intersection(canvas)
        guard !visible.isNull, !visible.isEmpty else { return false }
        let size = Self.sampleSize
        let left = max(0, min(size - 1, Int((visible.minX - frame.minX) / frame.width * CGFloat(size))))
        let right = max(left, min(size - 1, Int((visible.maxX - frame.minX) / frame.width * CGFloat(size))))
        let top = max(0, min(size - 1, Int((visible.minY - frame.minY) / frame.height * CGFloat(size))))
        let bottom = max(top, min(size - 1, Int((visible.maxY - frame.minY) / frame.height * CGFloat(size))))
        var sum = 0.0
        for y in top...bottom { for x in left...right { sum += luminance[y * size + x] } }
        let average = sum / Double((right - left + 1) * (bottom - top + 1))
        return (1.05 / (average + 0.05)) > ((average + 0.05) / 0.05)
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

    var body: some View {
        let frame = wallpaper.imageFrame(in: CGRect(origin: .zero, size: size))
        Image(uiImage: wallpaper.image)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .frame(width: size.width, height: size.height)
            .clipped()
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
                        HomeWallpaperImage(wallpaper: wallpaper, size: geometry.size)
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

private struct WallpaperInk: ViewModifier {
    let secondary: Bool
    let shadow: Bool
    @Environment(\.homeWallpaperContext) private var context
    @Environment(\.colorScheme) private var colorScheme
    @State private var frame = CGRect.zero
    @ViewBuilder func body(content: Content) -> some View {
        if let context {
            let light = context.wallpaper.usesLightInk(in: frame, canvas: context.bounds)
            content.foregroundStyle(light ? Color.white : Color.black)
                .shadow(color: (light ? Color.black : Color.white).opacity(shadow ? 0.52 : 0), radius: 2)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(context.coordinateSpace)) } action: { frame = $0 }
        } else {
            content.foregroundStyle(secondary ? Color.secondary : Color.primary)
                .shadow(color: (colorScheme == .dark ? Color.black : Color.white).opacity(shadow ? 0.36 : 0), radius: 2)
        }
    }
}
extension View {
    func homeWallpaperInk(secondary: Bool = false, shadow: Bool = true) -> some View { modifier(WallpaperInk(secondary: secondary, shadow: shadow)) }
}
