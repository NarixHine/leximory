import SwiftUI
import LeximoryCore

/// A paragraph set as the reader sets it, with the reader's annotation underline under each word
/// rarer than the threshold: roughly what pre-annotation marks at this level.
struct VocabularySample: View {
    let language: String
    let fragments: [VocabularyBank.Fragment]
    let threshold: Double

    private var annotated: [String] {
        fragments.filter { ($0.rank.map(Double.init) ?? 0) > threshold }.map(\.text)
    }

    var body: some View {
        SampleParagraph(language: learningLanguageName(language), fragments: fragments, threshold: threshold)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(fragments.map(\.text).joined())
            .accessibilityValue(annotated.isEmpty ? String(localized: "没有画线的词") : String(localized: "画线的词：\(annotated.joined(separator: String(localized: "、")))"))
    }
}

private struct SampleParagraph: UIViewRepresentable {
    let language: String
    let fragments: [VocabularyBank.Fragment]
    let threshold: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> SampleTextView { SampleTextView(frame: .zero, textContainer: nil) }

    func updateUIView(_ view: SampleTextView, context: Context) {
        let text = fragments.map(\.text).joined()
        let style = "\(language) \(scheme) \(dynamicType)"
        if view.text != text || view.style != style {
            view.style = style
            view.attributedText = ReaderAttributes.paragraph(text, language: language, printInk: scheme == .light)
            view.invalidateIntrinsicContentSize()
        }
        var location = 0, ranges: [NSRange] = []
        for fragment in fragments {
            let length = (fragment.text as NSString).length
            if let rank = fragment.rank, Double(rank) > threshold { ranges.append(NSRange(location: location, length: length)) }
            location += length
        }
        view.update(annotated: ranges, animated: !reduceMotion)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SampleTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

/// Draws the underline on a layer beneath the text, as `RubyTextView` does.
final class SampleTextView: UITextView {
    var style = ""
    private var annotated: [NSRange] = []
    private var laidOutWidth: CGFloat = 0
    private let underlines = CAShapeLayer()

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isEditable = false; isSelectable = false; isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        self.textContainer.lineFragmentPadding = 0
        layer.insertSublayer(underlines, at: 0)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: SampleTextView, _) in view.redraw(animated: false) }
    }
    required init?(coder: NSCoder) { nil }

    func update(annotated ranges: [NSRange], animated: Bool) {
        guard ranges != annotated else { return }
        annotated = ranges
        redraw(animated: animated && window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != laidOutWidth { laidOutWidth = bounds.width; redraw(animated: false) }
    }

    private func redraw(animated: Bool) {
        let path = CGMutablePath()
        for range in annotated where NSMaxRange(range) <= textStorage.length {
            let clearance = inkClearance(for: range)
            for segment in segments(for: range) {
                path.addPath(Self.annotationUnderline(below: segment, clearance: clearance))
            }
        }
        if animated {
            let fade = CATransition()
            fade.type = .fade; fade.duration = 0.25
            underlines.add(fade, forKey: "underlines")
        }
        CATransaction.begin(); CATransaction.setDisableActions(!animated)
        underlines.fillColor = LeximoryPalette.annotationUnderlineUI.resolvedColor(with: traitCollection).cgColor
        underlines.path = path
        CATransaction.commit()
    }
}

/// The loading pages' lawn, used as the check's progress: the cat runs a stretch with each answer
/// and rests between them, reaching the far side when the check is done.
struct VocabularyLawn: View {
    let progress: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var from: Double = 0
    @State private var to: Double = 0
    @State private var started = Date.distantPast
    @State private var running = false
    private static let run = 0.6

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = width * 0.56
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !running)) { context in
                let elapsed = context.date.timeIntervalSince(started)
                let t = reduceMotion ? 1 : min(1, max(0, elapsed / Self.run))
                let eased = t < 1 ? (1 - cos(t * .pi)) / 2 : 1
                let position = from + (to - from) * eased
                ZStack {
                    Image(uiImage: UIImage(named: scheme == .dark ? "lawn-dark.png" : "lawn.png") ?? UIImage())
                        .resizable().scaledToFit()
                    if let image = CatFrames.frames[t < 1 ? 3 + Int(elapsed * 10) % 3 : 0] {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: width * 0.32, height: width * 0.32 * 256 / 469)
                            .brightness(scheme == .dark ? -0.20 : 0)
                            .position(x: width * (0.22 + position * 0.56), y: height * 0.63)
                    }
                }
                .frame(width: width, height: height)
            }
        }
        .aspectRatio(1 / 0.56, contentMode: .fit)
        .onAppear { from = progress; to = progress }
        .onChange(of: progress) { _, value in
            from = to; to = value; started = Date(); running = true
        }
        .task(id: started) {
            try? await Task.sleep(for: .seconds(Self.run))
            if !Task.isCancelled { running = false }
        }
        .accessibilityElement()
        .accessibilityLabel("进度")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}

extension VocabularyBank.Language {
    /// The level's name in the interface language. The bank names levels by the exams a Chinese reader
    /// knows; other interfaces name English levels by CEFR (Eiken in Japanese) and keep the shared ones.
    func displayLabel(for vocabulary: Double) -> String { Self.displayLabel(level(for: vocabulary).label) }

    static func displayLabel(_ label: String) -> String {
        switch label {
        case "初中": String(localized: "初中")
        case "高考": String(localized: "高考")
        case "四级": String(localized: "四级")
        case "六级": String(localized: "六级")
        case "雅思托福": String(localized: "雅思托福")
        case "GRE": String(localized: "GRE")
        case "N1 以上": String(localized: "N1 以上")
        case "接近母语者": String(localized: "接近母语者")
        default: label
        }
    }
}
