import SwiftUI

struct ReviewMeadow: View {
    let animated: Bool
    @Environment(\.colorScheme) private var scheme

    private static let day = Painting("ReviewMeadowLight")
    private static let night = Painting("ReviewMeadowDark")

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let portrait = size.height > size.width
            let scale = Field.scale(for: size)
            let painting = scheme == .dark ? Self.night : Self.day
            if let image = painting.image {
                Image(uiImage: image).resizable()
                    .frame(width: 720 * scale, height: 540 * scale)
                    .overlay {
                        if animated {
                            TimelineView(.animation(minimumInterval: 1.0 / 24)) { tick in
                                let time = tick.date.timeIntervalSinceReferenceDate
                                Canvas { context, _ in
                                    context.scaleBy(x: scale, y: scale)
                                    for tuft in painting.tufts { tuft.draw(in: context, at: time) }
                                    pollen(in: &context, at: time)
                                }
                            }
                        }
                    }
                    .rotationEffect(.degrees(portrait ? 90 : 0))
                    .position(x: size.width / 2, y: size.height / 2)
            }
        }.clipped()
    }

    struct Field {
        let frame: CGRect
        let animated: Bool

        static func scale(for size: CGSize) -> CGFloat {
            max(max(size.width, size.height) / 720, min(size.width, size.height) / 540)
        }

        // Match the centered, aspect-filled painting, including its clockwise portrait turn.
        func transform(in bounds: CGRect) -> CGAffineTransform {
            let scale = Self.scale(for: frame.size)
            return CGAffineTransform(translationX: frame.midX - bounds.minX, y: frame.midY - bounds.minY)
                .rotated(by: frame.height > frame.width ? .pi / 2 : 0)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -360, y: -270)
        }

        static func coverage(rootY: CGFloat, pawY: CGFloat) -> Double {
            let t = min(1, max(0, (rootY - pawY + 12) / 24))
            return t * t * (3 - 2 * t)
        }
    }

    struct Foreground: View {
        let pawOffset: CGFloat
        @Environment(\.reviewField) private var field
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            GeometryReader { geometry in
                let bounds = geometry.frame(in: .named("review-viewport"))
                let transform = field.transform(in: bounds)
                let painting = scheme == .dark ? ReviewMeadow.night : ReviewMeadow.day
                let pawY = bounds.height / 2 + pawOffset
                let visible = painting.tufts.filter {
                    ($0.plant == .tallGrass || $0.root.applying(transform).y > pawY - 12) &&
                    $0.rect.insetBy(dx: -6, dy: -6).applying(transform).intersects(CGRect(origin: .zero, size: bounds.size))
                }
                if !field.frame.isEmpty && !visible.isEmpty {
                    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !field.animated)) { tick in
                        let time = field.animated ? tick.date.timeIntervalSinceReferenceDate : nil
                        Canvas { context, _ in
                            // Seed heads cast a short shadow on the fur even when both are pale.
                            context.addFilter(.shadow(color: Color(red: 0.10, green: 0.19, blue: 0.06)
                                .opacity(scheme == .dark ? 0.42 : 0.55), radius: 1.25, x: 1.2, y: 2.2))
                            context.concatenate(transform)
                            for tuft in visible {
                                context.opacity = tuft.plant == .tallGrass ? 1
                                    : Field.coverage(rootY: tuft.root.applying(transform).y, pawY: pawY)
                                tuft.draw(in: context, at: time, foreground: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func pollen(in context: inout GraphicsContext, at time: Double) {
        let light = scheme == .dark ? Color(red: 0.76, green: 0.94, blue: 0.93) : Color.white
        for index in 0..<16 {
            let seed = Double(index)
            let cycle = time / (9 + seed.truncatingRemainder(dividingBy: 5)) + seed * 0.618
            let age = cycle - floor(cycle)
            let x = (seed * 277).truncatingRemainder(dividingBy: 700) + age * 80
            let y = (seed * 157).truncatingRemainder(dividingBy: 540) + 7 * sin(time * 0.8 + seed) - age * 26
            let radius = 0.7 + 0.45 * cos(seed * 7)
            context.opacity = pow(sin(.pi * age), 2) * (scheme == .dark ? 0.44 : 0.8)
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)), with: .color(light))
        }
    }

    // Both paintings share these landmarks in a 720 × 540 landscape coordinate space.
    private struct Painting {
        let image: UIImage?
        let tufts: [Tuft]

        @MainActor init(_ name: String) {
            image = UIImage(named: name)
            guard let image else { tufts = []; return }
            let dark = name == "ReviewMeadowDark"
            tufts = [
                Tuft(image, dark: dark, plant: .tallGrass, x: 158, y: 181, width: 190, height: 104, root: CGPoint(x: 84, y: 248)),
                Tuft(image, dark: dark, plant: .tallGrass, x: 183, y: 248, width: 205, height: 75, root: CGPoint(x: 136, y: 285)),
                Tuft(image, dark: dark, plant: .clover, x: 47, y: 237, width: 85, height: 68, root: CGPoint(x: 39, y: 274)),
                Tuft(image, dark: dark, plant: .tallGrass, x: 535, y: 54, width: 98, height: 89, root: CGPoint(x: 485, y: 110)),
                Tuft(image, dark: dark, plant: .clover, x: 601, y: 65, width: 77, height: 66, root: CGPoint(x: 585, y: 96)),
                Tuft(image, dark: dark, plant: .tallGrass, x: 660, y: 139, width: 118, height: 92, root: CGPoint(x: 704, y: 175)),
                Tuft(image, dark: dark, plant: .tallGrass, x: 493, y: 382, width: 159, height: 76, root: CGPoint(x: 566, y: 408)),
                Tuft(image, dark: dark, plant: .tallGrass, x: 438, y: 428, width: 142, height: 62, root: CGPoint(x: 493, y: 450)),
                Tuft(image, dark: dark, plant: .clover, x: 572, y: 441, width: 89, height: 76, root: CGPoint(x: 561, y: 477)),
            ]
        }
    }

    private struct Tuft {
        enum Plant { case tallGrass, clover }
        let plant: Plant
        let patch: Image
        let foliage: Image
        let rect: CGRect
        let root: CGPoint

        // Feather only the perimeter so each moving tip covers its original brushstroke.
        @MainActor init(_ image: UIImage, dark: Bool, plant: Plant, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, root: CGPoint) {
            self.plant = plant
            self.root = root
            let rect = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
            self.rect = rect
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.size.width / 720
            let crop = UIGraphicsImageRenderer(size: rect.size, format: format).image { renderer in
                let context = renderer.cgContext
                context.saveGState()
                context.scaleBy(x: width / 2, y: height / 2)
                let colors = [UIColor.white.cgColor, UIColor.clear.cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: nil) {
                    let center = CGPoint(x: 1, y: 1)
                    context.drawRadialGradient(gradient, startCenter: center, startRadius: 0.72,
                                               endCenter: center, endRadius: 1, options: .drawsBeforeStartLocation)
                }
                context.restoreGState()
                image.draw(in: CGRect(x: -rect.minX, y: -rect.minY, width: 720, height: 540), blendMode: .sourceIn, alpha: 1)
            }
            patch = Image(uiImage: crop)
            foliage = Image(uiImage: Self.isolate(crop, dark: dark))
        }

        // Extract the pale seed heads and saturated leaves once per painting. Preserve
        // the feathered alpha so the surrounding watercolor wash never covers the cat.
        @MainActor private static func isolate(_ crop: UIImage, dark: Bool) -> UIImage {
            guard let source = crop.cgImage,
                  let bitmap = CGContext(data: nil, width: source.width, height: source.height,
                                         bitsPerComponent: 8, bytesPerRow: source.width * 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let data = bitmap.data else { return UIImage() }
            bitmap.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            for i in stride(from: 0, to: source.width * source.height * 4, by: 4) {
                let alpha = Int(pixels[i + 3])
                guard alpha > 0 else { continue }
                let red = Int(pixels[i]) * 255 / alpha
                let green = Int(pixels[i + 1]) * 255 / alpha
                let contrast = dark ? green - 42 : max(red - 218, green - red - 35)
                let weight = min(18, max(0, contrast))
                if !dark {
                    // Deepen the warm ochre and green strokes against the white coat.
                    pixels[i] = UInt8(Int(pixels[i]) * 78 / 100)
                    pixels[i + 1] = UInt8(Int(pixels[i + 1]) * 81 / 100)
                    pixels[i + 2] = UInt8(Int(pixels[i + 2]) * 63 / 100)
                }
                for channel in i...i+3 {
                    pixels[channel] = UInt8(Int(pixels[channel]) * weight / 18)
                }
            }
            guard let result = bitmap.makeImage() else { return UIImage() }
            return UIImage(cgImage: result, scale: crop.scale, orientation: .up)
        }

        func draw(in context: GraphicsContext, at time: Double?, foreground: Bool = false) {
            var layer = context
            let phase = (time ?? 0) * 1.22 - rect.midX * 0.012 - rect.midY * 0.006
            let sway = time == nil ? 0 : sin(phase) + 0.32 * sin(phase * 2.4 + rect.midY)
            layer.translateBy(x: root.x, y: root.y)
            layer.rotate(by: .degrees(sway * (plant == .clover ? 2.1 : 1.35)))
            layer.draw(foreground ? foliage : patch, in: rect.offsetBy(dx: -root.x, dy: -root.y))
        }
    }
}

extension EnvironmentValues {
    @Entry var reviewField = ReviewMeadow.Field(frame: .zero, animated: false)
}
