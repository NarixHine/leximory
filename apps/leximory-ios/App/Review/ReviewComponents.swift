import SwiftUI

enum ReviewStyle {
    static let symbol = "text.rectangle"
    static let filledSymbol = "text.rectangle.fill"
    static let timelineGap: CGFloat = 8
    /// Space between date groups.
    static let dayGap: CGFloat = 20
    /// Vertical padding inside each review row's touch target; the visible gap between rows is twice this.
    static let progressRowInset: CGFloat = 6
    /// Exercise text uses the annotation faces, whose open forms stay legible at these sizes.
    static let promptSize: CGFloat = 18
    static let answerSize: CGFloat = 17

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
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width {
                x = 0; y += rowHeight + rowSpacing; rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y)); sizes.append(size)
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width.isFinite ? width : usedWidth, height: y + rowHeight), points, sizes)
    }
}

struct ReviewProgressRow: View {
    let value: Int
    let language: String
    let conversationCompleted: Bool

    private var verb: String { value == 0 ? "开始" : "继续" }
    var spokenLabel: String { "\(verb)\(language)词汇复习，复习进度 \(value)%" }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title.fixedSize(horizontal: true, vertical: false)
                guide
                indicators
            }
            VStack(alignment: .leading, spacing: 8) {
                title.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    guide
                    indicators
                }
            }
        }
        .padding(.vertical, ReviewStyle.progressRowInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private var title: some View {
        let name = Text(language).foregroundStyle(LeximoryPalette.ink)
        return Text("\(verb)\(name)词汇复习")
            .interfaceFont(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var guide: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: geometry.size.width, y: 0.5))
            }
            .stroke(Color(uiColor: .separator), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .frame(minWidth: 12, maxWidth: .infinity)
        .frame(height: 1)
        .accessibilityHidden(true)
    }

    private var indicators: some View {
        let state = value < 1 ? 0 : value < 30 ? 1 : value < 60 ? 2 : 3
        return HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(1...3, id: \.self) { step in
                    let reached = state >= step
                    let segment = UnevenRoundedRectangle(topLeadingRadius: step == 1 ? 4 : 0,
                                                         bottomLeadingRadius: step == 1 ? 4 : 0,
                                                         bottomTrailingRadius: step == 3 ? 4 : 0,
                                                         topTrailingRadius: step == 3 ? 4 : 0)
                    segment.fill(reached ? .white : Color(uiColor: .systemGray3))
                        .overlay {
                            if reached {
                                segment.strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
                            }
                        }
                        .frame(width: 18, height: 8)
                }
            }
            if state == 3 {
                Image(systemName: conversationCompleted ? "star.fill" : "star")
                    .font(.footnote)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .imageScale(.small)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .accessibilityHidden(true)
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
