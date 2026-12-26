import SwiftUI

enum ReviewStyle {
    static let symbol = "text.rectangle"
    static let filledSymbol = "text.rectangle.fill"
    static let timelineGap: CGFloat = 8
    static let mint = color(0x246D59, 0x95E6CA)
    static let paper = Color(actionTone: 0xFFFEF9)
    static let ink = color(0x29372F, 0xFFF8E9)
    static let stem = color(0xBBD1A6, 0x587E76)
    // One underline and petal tint per watercolor, in sprite-sheet order.
    static let blooms: [(highlight: Color, hue: Double)] = [
        (color(0xDAEFA6, 0x495F2E), 0),    // sprout
        (color(0xC7E5FF, 0x315B80), 0),    // bud
        (color(0xFFF3A6, 0x646122), 9),    // lemon
        (color(0xFFDA89, 0x80551D), -5),   // gold
        (color(0xFFC9A4, 0x824329), -9),   // apricot
        (color(0xFFD1CD, 0x823A43), 4),    // coral
        (color(0xFAC4E2, 0x77345D), -13),  // berry
        (color(0xDDD1FF, 0x554389), 0),    // violet
        (color(0xFFD2DC, 0x7C3B50), 0),    // rose
    ]
    static let button = color(0x46552D, 0xE1E8B6)
    /// Exercise text uses the annotation faces, whose open forms stay legible at these sizes.
    static let promptSize: CGFloat = 18
    static let answerSize: CGFloat = 17
    /// The send button's diameter, which is also the composer field's resting height.
    static let composerButton: CGFloat = 40

    // Exercises follow the web's muted vocabulary palette.
    static let word = color(0x455745, 0xCECDC3)
    static let segment = color(0xE7ECE7, 0x3F3F46)
    static let success = LeximoryPalette.sage

    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

/// Content-sized wrapping, matching the web's flex-wrap rows at any text size.
struct ReviewFlowLayout: Layout {
    var spacing: CGFloat = ReviewStyle.timelineGap
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(width: bounds.width, subviews: subviews)
        for (index, point) in layout.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                 proposal: ProposedViewSize(layout.sizes[index]))
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGPoint], sizes: [CGSize]) {
        var points: [CGPoint] = [], sizes: [CGSize] = []
        var x: CGFloat = 0, y: CGFloat = 0, usedWidth: CGFloat = 0
        var rowStart = 0
        var ascent: CGFloat = 0, descent: CGFloat = 0

        func finishRow() {
            for index in rowStart..<points.count {
                points[index].y += y + ascent
            }
            y += ascent + descent
            rowStart = points.count
            ascent = 0
            descent = 0
            x = 0
        }

        for subview in subviews {
            let dimensions = subview.dimensions(in: ProposedViewSize(width: width, height: nil))
            if x > 0 && x + dimensions.width > width {
                finishRow()
                y += rowSpacing
            }
            // Align mixed scripts on the first line while reserving space for wrapped phrases.
            let baseline = dimensions[VerticalAlignment.firstTextBaseline]
            ascent = max(ascent, baseline)
            descent = max(descent, dimensions.height - baseline)
            points.append(CGPoint(x: x, y: -baseline))
            sizes.append(CGSize(width: dimensions.width, height: dimensions.height))
            usedWidth = max(usedWidth, x + dimensions.width)
            x += dimensions.width + spacing
        }
        finishRow()
        return (CGSize(width: width.isFinite ? width : usedWidth, height: y), points, sizes)
    }
}

struct ReviewProgressRow: View {
    let value: Int
    let language: String

    // One sentence per state, so each language can place the verb and the language name itself.
    private var title: String {
        value == 100 ? String(localized: "查看\(language)复习")
            : value == 0 ? String(localized: "开始\(language)复习") : String(localized: "继续\(language)复习")
    }
    var spokenLabel: String {
        value == 100 ? String(localized: "查看\(language)词汇复习，复习进度 \(value)%")
            : value == 0 ? String(localized: "开始\(language)词汇复习，复习进度 \(value)%")
            : String(localized: "继续\(language)词汇复习，复习进度 \(value)%")
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(title)
                .interfaceFont(.subheadline, semibold: true)
                .fixedSize(horizontal: false, vertical: true)
            if value == 100 {
                Image(systemName: "checkmark.circle.fill")
            } else {
                Image(systemName: "arrow.right")
                    .font(.footnote.weight(.semibold))
            }
            if value > 0 && value < 100 {
                Spacer(minLength: 0)
                ProgressView(value: Double(value), total: 100)
                    .tint(ReviewStyle.mint).frame(maxWidth: 52)
                    .layoutPriority(-1)
                Text("\(value)%").interfaceFont(.footnote).monospacedDigit()
            }
        }
        .foregroundStyle(ReviewStyle.mint)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ReviewTaskID: LayoutValueKey { static let defaultValue = "" }
extension View {
    func reviewTaskID(_ id: String, onPosition: @escaping (CGPoint) -> Void) -> some View {
        layoutValue(key: ReviewTaskID.self, value: id)
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .named("review-lawn"))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { onPosition($0) }
    }
}

/// Seeded placement preserves the web lawn's composition; measured frames avoid collisions.
struct ReviewLawnLayout: Layout {
    let seed: String
    let portrait: Bool
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 360, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var occupied: [CGRect] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: max(0, bounds.width - 40), height: nil))
            var rng = Generator(seed: hash("\(Int32(bitPattern: hash(seed)))-\(view[ReviewTaskID.self])"))
            var best = CGPoint(x: bounds.midX, y: bounds.midY)
            var fewest = Int.max
            for _ in 0..<120 {
                let x = portrait ? 10 + rng.next() * 80 : 20 + rng.next() * 60
                let y = portrait ? 46 + rng.next() * 40 : 26 + rng.next() * 40
                let raw = portrait ? CGPoint(x: 100 - y, y: x) : CGPoint(x: x, y: y)
                let point = CGPoint(x: min(bounds.maxX - size.width / 2 - 12, max(bounds.minX + size.width / 2 + 12, bounds.minX + bounds.width * raw.x / 100)),
                                    y: min(bounds.maxY - size.height / 2 - 12, max(bounds.minY + size.height / 2 + 12, bounds.minY + bounds.height * raw.y / 100)))
                let rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
                let collisions = occupied.filter { $0.insetBy(dx: -10, dy: -10).intersects(rect) }.count
                if collisions < fewest { fewest = collisions; best = point }
                if collisions == 0 { break }
            }
            occupied.append(CGRect(x: best.x - size.width / 2, y: best.y - size.height / 2, width: size.width, height: size.height))
            view.place(at: best, anchor: .center, proposal: ProposedViewSize(size))
        }
    }
    private func hash(_ string: String) -> UInt32 { string.utf16.reduce(UInt32(0)) { ($0 &* 31) &+ UInt32($1) } }
    private struct Generator {
        var seed: UInt32
        mutating func next() -> CGFloat {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return CGFloat(seed) / 4_294_967_296
        }
    }
}
