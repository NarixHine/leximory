import UIKit
import UIKit.UIGestureRecognizerSubclass
import PDFKit

// MARK: - Preference

/// 圈选查词: while reading a PDF, Apple Pencil traces the words to look up and fingers keep scrolling.
@MainActor enum PDFScribblePreference {
    nonisolated static let key = "reader.pdf.scribble-lookup"
    /// Apple Pencil pairs only with iPad.
    static var isSupported: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }
    static var isEnabled: Bool { isSupported && (UserDefaults.standard.object(forKey: key) as? Bool ?? true) }
}

// MARK: - Geometry

/// How a Pencil trace becomes the words it means. Coordinates are PDF page space, where y grows upward.
///
/// A loop, closed or nearly so, takes the words it surrounds. A line takes the words it runs through
/// or sits just beneath, so striking through or underlining works too. Latin words are taken whole once
/// about a third of them is inside; CJK characters are taken one by one, as drawn. When the trace's
/// main reading finds nothing, the other is tried before giving up.
enum PDFScribbleGeometry {
    struct Glyph: Equatable {
        let index: Int
        let bounds: CGRect
    }

    enum Shape: Equatable { case loop, stroke }

    static func shape(of trace: [CGPoint]) -> Shape {
        guard trace.count >= 3, let first = trace.first, let last = trace.last else { return .stroke }
        let open = length(trace)
        let gap = distance(first, last)
        let perimeter = open + gap
        guard perimeter > 0 else { return .stroke }
        // Area against the square of the perimeter: about 0.08 for a circle, near zero for a line.
        let compactness = abs(signedArea(trace)) / (perimeter * perimeter)
        if compactness >= 0.006 { return .loop }
        // A long, thin loop around one line still comes back to where it started.
        if gap <= open * 0.15, compactness >= 0.002 { return .loop }
        return .stroke
    }

    static func capture(text: NSString, glyphs: [Glyph], trace: [CGPoint]) -> NSRange? {
        guard trace.count >= 2, !glyphs.isEmpty else { return nil }
        let reach = boundingBox(trace)
        let heights = glyphs.map(\.bounds.height).filter { $0 > 0 }.sorted()
        let lineHeight = heights.isEmpty ? 12 : heights[heights.count / 2]
        let nearby = glyphs.filter { $0.bounds.intersects(reach.insetBy(dx: -lineHeight, dy: -lineHeight)) }
        guard !nearby.isEmpty else { return nil }
        func surrounded() -> [Int: CGFloat] {
            var scores: [Int: CGFloat] = [:]
            for glyph in nearby where glyph.bounds.intersects(reach) {
                let covered = coverage(of: glyph.bounds, in: trace)
                if covered > 0 { scores[glyph.index] = covered }
            }
            return scores
        }
        func crossed() -> [Int: CGFloat] {
            let tolerance = lineHeight * 0.12
            var scores: [Int: CGFloat] = [:]
            for glyph in nearby {
                // Through the body of the glyph, not the empty space a line box keeps above and below,
                // so a line drawn between two lines reads as underlining the upper one.
                let body = glyph.bounds.insetBy(dx: -tolerance, dy: glyph.bounds.height * 0.2)
                if touches(body, trace: trace, tolerance: 0) || underlines(glyph.bounds, trace: trace) { scores[glyph.index] = 1 }
            }
            return scores
        }
        let readings = shape(of: trace) == .loop ? [surrounded, crossed] : [crossed, surrounded]
        for reading in readings {
            if let range = range(scores: reading(), in: text) { return range }
        }
        return nil
    }

    /// Whole words around the scored characters, spanning from the first chosen to the last.
    static func range(scores: [Int: CGFloat], in text: NSString) -> NSRange? {
        guard let low = scores.keys.min(), let high = scores.keys.max(), low >= 0, high < text.length else { return nil }
        let start = max(0, low - 64), end = min(text.length, high + 65)
        var chosen: [NSRange] = []
        var best: (score: CGFloat, range: NSRange)?
        text.enumerateSubstrings(in: NSRange(location: start, length: end - start), options: [.byWords, .substringNotRequired]) { _, word, _, _ in
            let indices = word.location..<NSMaxRange(word)
            let values = indices.map { scores[$0] ?? 0 }
            guard let strongest = values.max(), strongest > 0 else { return }
            if isIdeographic(text, word) {
                let picked = indices.filter { (scores[$0] ?? 0) >= 0.35 }
                if let first = picked.first, let last = picked.last {
                    chosen.append(text.rangeOfComposedCharacterSequences(for: NSRange(location: first, length: last - first + 1)))
                }
                for index in indices where (scores[index] ?? 0) > (best?.score ?? 0) {
                    best = (scores[index] ?? 0, text.rangeOfComposedCharacterSequence(at: index))
                }
            } else {
                let mean = values.reduce(0, +) / CGFloat(values.count)
                if mean >= 0.35 { chosen.append(word) }
                if strongest > (best?.score ?? 0) { best = (strongest, word) }
            }
        }
        if chosen.isEmpty, let best, best.score >= 0.2 { chosen = [best.range] }
        guard let first = chosen.map(\.location).min(), let last = chosen.map({ NSMaxRange($0) }).max(), last > first else { return nil }
        return NSRange(location: first, length: last - first)
    }

    // MARK: Primitives

    static func boundingBox(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var box = CGRect(origin: first, size: .zero)
        for point in points.dropFirst() { box = box.union(CGRect(origin: point, size: .zero)) }
        return box
    }

    static func length(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    /// Shoelace area of the polygon closed from the last point back to the first.
    static func signedArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for (index, point) in points.enumerated() {
            let next = points[(index + 1) % points.count]
            sum += point.x * next.y - next.x * point.y
        }
        return sum / 2
    }

    /// Nonzero winding, so going round twice still counts as inside.
    static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var winding = 0
        for index in polygon.indices {
            let a = polygon[index], b = polygon[(index + 1) % polygon.count]
            let side = (b.x - a.x) * (point.y - a.y) - (point.x - a.x) * (b.y - a.y)
            if a.y <= point.y {
                if b.y > point.y, side > 0 { winding += 1 }
            } else if b.y <= point.y, side < 0 {
                winding -= 1
            }
        }
        return winding != 0
    }

    /// The share of nine points spread over the glyph that fall inside the loop.
    static func coverage(of rect: CGRect, in polygon: [CGPoint]) -> CGFloat {
        let steps: [CGFloat] = [0.2, 0.5, 0.8]
        var inside = 0
        for x in steps {
            for y in steps where contains(polygon, CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)) {
                inside += 1
            }
        }
        return CGFloat(inside) / 9
    }

    static func touches(_ rect: CGRect, trace: [CGPoint], tolerance: CGFloat) -> Bool {
        let target = rect.insetBy(dx: -tolerance, dy: -tolerance)
        guard target.intersects(boundingBox(trace)) else { return false }
        if trace.count == 1 { return target.contains(trace[0]) }
        return zip(trace, trace.dropFirst()).contains { segment($0.0, $0.1, intersects: target) }
    }

    /// A line drawn just beneath the glyph, within half its height.
    static func underlines(_ rect: CGRect, trace: [CGPoint]) -> Bool {
        guard rect.width > 0, rect.height > 0 else { return false }
        let band = CGRect(x: rect.minX, y: rect.minY - rect.height * 0.45, width: rect.width, height: rect.height * 0.45)
        return touches(band, trace: trace, tolerance: 0)
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

    /// Liang–Barsky clipping of the segment against the rectangle.
    private static func segment(_ a: CGPoint, _ b: CGPoint, intersects rect: CGRect) -> Bool {
        if rect.contains(a) || rect.contains(b) { return true }
        let dx = b.x - a.x, dy = b.y - a.y
        var low: CGFloat = 0, high: CGFloat = 1
        for (p, q) in [(-dx, a.x - rect.minX), (dx, rect.maxX - a.x), (-dy, a.y - rect.minY), (dy, rect.maxY - a.y)] {
            if p == 0 {
                if q < 0 { return false }
            } else {
                let t = q / p
                if p < 0 { low = max(low, t) } else { high = min(high, t) }
                if low > high { return false }
            }
        }
        return true
    }

    private static func isIdeographic(_ text: NSString, _ range: NSRange) -> Bool {
        guard range.length > 0, let scalar = text.substring(with: text.rangeOfComposedCharacterSequence(at: range.location)).unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x3134F:
            return true
        default:
            return false
        }
    }
}

// MARK: - Gesture

/// Follows one Apple Pencil touch once it travels. A tap stays a tap, and holding the Pencil still
/// leaves the touch to PDFKit's own text selection.
final class PencilTraceGestureRecognizer: UIGestureRecognizer {
    static let travel: CGFloat = 10
    static let holdLimit: TimeInterval = 0.45
    private(set) var points: [CGPoint] = []
    private(set) var predicted: [CGPoint] = []
    private var touch: UITouch?
    private var startTime: TimeInterval = 0

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touch == nil, touches.count == 1, let first = touches.first else {
            for other in touches where other !== touch { ignore(other, for: event) }
            return
        }
        touch = first
        startTime = first.timestamp
        points = [first.preciseLocation(in: view)]
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        for sample in event.coalescedTouches(for: touch) ?? [touch] { append(sample.preciseLocation(in: view)) }
        predicted = (event.predictedTouches(for: touch) ?? []).map { $0.preciseLocation(in: view) }
        if state == .possible {
            guard let origin = points.first else { return }
            if touch.timestamp - startTime > Self.holdLimit {
                state = .failed
            } else if hypot(touch.preciseLocation(in: view).x - origin.x, touch.preciseLocation(in: view).y - origin.y) >= Self.travel {
                state = .began
            }
        } else {
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        append(touch.preciseLocation(in: view))
        predicted = []
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        touch = nil
        points = []
        predicted = []
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    private func append(_ point: CGPoint) {
        if let last = points.last, hypot(point.x - last.x, point.y - last.y) < 0.75 { return }
        points.append(point)
    }
}

// MARK: - Lookup

/// Turns Apple Pencil traces on a PDF into 猫忆查 lookups, as if the words had been selected and
/// 猫忆查 chosen. While the reader is offline, the traced words get the selection menu instead, so
/// 辞典, 荧光笔 and 复制 still answer.
///
/// The words being traced, and then explained, carry a rounded outline on the page until the
/// lookup or its menu closes. PDFKit does not draw a selection set from code, so the mark is ours.
@MainActor final class PDFScribbleLookup: NSObject, UIGestureRecognizerDelegate {
    private weak var pdf: LearningPDFView?
    private let reader: EbookReaderState
    let recognizer = PencilTraceGestureRecognizer()
    /// Lets touch handlers that started with the Pencil step aside.
    var willBegin: (() -> Void)?
    private var trace: PDFScribbleTraceView?
    private var mark: CAShapeLayer?
    private var lastPreview: CFTimeInterval = 0
    private var glyphBounds: [ObjectIdentifier: [Int: CGRect]] = [:]
    private var pagesWithText: [Int: Bool] = [:]

    init(pdf: LearningPDFView, reader: EbookReaderState) {
        self.pdf = pdf
        self.reader = reader
        super.init()
        recognizer.addTarget(self, action: #selector(traced(_:)))
        recognizer.delegate = self
        pdf.addGestureRecognizer(recognizer)
    }

    /// Whether a Pencil touch here traces words rather than scrolls. Pages without a text layer scroll.
    func armed(at point: CGPoint? = nil) -> Bool {
        guard PDFScribblePreference.isEnabled, reader.ready, !reader.drawingEnabled,
              let pdf, let document = pdf.document else { return false }
        guard let point, let page = pdf.page(for: point, nearest: true) else { return true }
        let index = document.index(for: page)
        if let known = pagesWithText[index] { return known }
        let hasText = page.numberOfCharacters > 0
        pagesWithText[index] = hasText
        return hasText
    }

    func tearDown() {
        recognizer.isEnabled = false
        pdf?.removeGestureRecognizer(recognizer)
        pdf?.setScrollingSuspended(false)
        trace?.removeFromSuperview(); trace = nil
        mark?.removeFromSuperlayer(); mark = nil
    }

    /// The lookup closed: its words let go of their mark.
    func endLookup() {
        guard trace == nil else { return }
        clearMark()
    }

    // MARK: Gesture delegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard touch.type == .pencil, let pdf else { return false }
        let point = touch.location(in: pdf)
        guard armed(at: point) else { return false }
        // Leave the handles of an existing selection to PDFKit.
        if let selection = pdf.currentSelection,
           let first = selection.pages.first, let last = selection.pages.last,
           let head = selection.selectionsByLine().first?.bounds(for: first),
           let tail = selection.selectionsByLine().last?.bounds(for: last) {
            let handles = [pdf.convert(CGPoint(x: head.minX, y: head.midY), from: first),
                           pdf.convert(CGPoint(x: tail.maxX, y: tail.midY), from: last)]
            if handles.contains(where: { hypot($0.x - point.x, $0.y - point.y) < 22 }) { return false }
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }

    @objc private func traced(_ recognizer: PencilTraceGestureRecognizer) {
        switch recognizer.state {
        case .began:
            begin(recognizer.points)
            extend(recognizer.points, predicted: recognizer.predicted, force: true)
        case .changed:
            extend(recognizer.points, predicted: recognizer.predicted, force: false)
        case .ended:
            finish(recognizer.points)
        default:
            cancel()
        }
    }

    // MARK: Trace

    func begin(_ points: [CGPoint]) {
        guard let pdf, let start = points.first else { return }
        willBegin?()
        reader.annotationSelection = nil
        pdf.dismissSelection()
        // A resting palm must not move the page out from under the trace.
        pdf.setScrollingSuspended(true)
        glyphBounds = [:]
        mark?.removeFromSuperlayer(); mark = nil
        trace?.removeFromSuperview()
        let view = PDFScribbleTraceView(frame: pdf.bounds, dark: pdf.traitCollection.userInterfaceStyle == .dark)
        pdf.addSubview(view)
        trace = view
        view.begin(at: start)
    }

    func extend(_ points: [CGPoint], predicted: [CGPoint] = [], force: Bool) {
        guard let trace else { return }
        trace.draw(points + predicted, loop: PDFScribbleGeometry.shape(of: points) == .loop)
        let now = CACurrentMediaTime()
        guard force || now - lastPreview >= 1.0 / 30 else { return }
        lastPreview = now
        showMark(capture(points)?.selection)
    }

    /// Looks up the traced words. Returns whether the trace found any.
    @discardableResult func finish(_ points: [CGPoint]) -> Bool {
        guard let pdf else { return false }
        pdf.setScrollingSuspended(false)
        guard let captured = capture(points), let selection = EbookSelection.pdf(captured.selection, in: pdf) else {
            trace?.dissolve(); trace = nil
            clearMark()
            return false
        }
        trace?.complete(); trace = nil
        showMark(captured.selection)
        #if !targetEnvironment(macCatalyst)
        if let end = points.last { UICanvasFeedbackGenerator(view: pdf).pathCompleted(at: end) }
        #endif
        if reader.readOnly {
            reader.selection = selection
            reader.menuSelection = selection
            let anchor = pdf.convert(selection.rect, from: nil).insetBy(dx: 0, dy: -12)
            ReadingGlassMenu.present(from: pdf, rect: anchor,
                elements: EbookLearningMenu.composedActions(reader: reader, selection: selection, source: pdf)) { [weak self] in
                guard let self else { return }
                if reader.selection == selection { reader.selection = nil }
                if reader.menuSelection == selection { reader.menuSelection = nil }
                endLookup()
            }
        } else {
            reader.selectionAction = EbookSelectionAction(kind: .define, selection: selection)
        }
        return true
    }

    func cancel() {
        pdf?.setScrollingSuspended(false)
        trace?.dissolve(); trace = nil
        clearMark()
    }

    // MARK: Mark

    /// The words the trace caught, held as if the lasso had tightened around them: a rounded selection-
    /// blue outline hugging each line over a faint tint. It must never pass for a highlight, which is a
    /// flat, square-ended fill and may itself be blue, so the outline carries the mark and the tint
    /// stays too light to read as ink. Painted on the page surface under the dark-mode filter, like
    /// PDFKit's own selection, so the blue matches it in both appearances.
    private func showMark(_ selection: PDFSelection?) {
        guard let pdf, let surface = pdf.documentView else { return }
        let layer = mark ?? CAShapeLayer()
        if mark == nil {
            layer.fillColor = PDFScribbleTraceView.ink.withAlphaComponent(0.1).cgColor
            layer.strokeColor = PDFScribbleTraceView.ink.cgColor
            layer.lineJoin = .round
            layer.zPosition = 1
            surface.layer.addSublayer(layer)
            mark = layer
        }
        // The surface scales with zoom; keep the outline and its clearance constant on screen.
        let unit = surface.convert(CGRect(x: 0, y: 0, width: 1, height: 1), from: pdf).width
        let path = CGMutablePath()
        for line in selection.map(lineRects) ?? [] {
            let rect = surface.convert(line.insetBy(dx: -3, dy: -1.5), from: pdf)
            let radius = min(rect.height / 2, 7 * unit)
            path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.lineWidth = 1.5 * unit
        layer.path = path
        CATransaction.commit()
    }

    private func clearMark() {
        guard let layer = mark else { return }
        mark = nil
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = 0.2
        layer.opacity = 0
        layer.add(fade, forKey: "fade")
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            layer.removeFromSuperlayer()
        }
    }

    // MARK: Capture

    private func capture(_ points: [CGPoint]) -> (page: PDFPage, selection: PDFSelection)? {
        guard let pdf, points.count >= 2, let page = dominantPage(points), let text = page.string else { return nil }
        let trace = points.map { pdf.convert($0, to: page) }
        let glyphs = glyphs(on: page, in: PDFScribbleGeometry.boundingBox(trace).insetBy(dx: -24, dy: -24))
        guard let range = PDFScribbleGeometry.capture(text: text as NSString, glyphs: glyphs, trace: trace),
              let selection = page.selection(for: range) else { return nil }
        return (page, selection)
    }

    /// The page holding most of the trace; a lookup reads one page.
    private func dominantPage(_ points: [CGPoint]) -> PDFPage? {
        guard let pdf else { return nil }
        let stride = max(1, points.count / 24)
        var counts: [ObjectIdentifier: (page: PDFPage, count: Int)] = [:]
        for index in Swift.stride(from: 0, to: points.count, by: stride) {
            guard let page = pdf.page(for: points[index], nearest: true) else { continue }
            counts[ObjectIdentifier(page), default: (page, 0)].count += 1
        }
        return counts.values.max { $0.count < $1.count }?.page
    }

    private func glyphs(on page: PDFPage, in rect: CGRect) -> [PDFScribbleGeometry.Glyph] {
        guard let candidates = page.selection(for: rect) else { return [] }
        let key = ObjectIdentifier(page)
        var cache = glyphBounds[key] ?? [:]
        var glyphs: [PDFScribbleGeometry.Glyph] = []
        for item in 0..<candidates.numberOfTextRanges(on: page) {
            let range = candidates.range(at: item, on: page)
            guard range.location != NSNotFound else { continue }
            for index in range.location..<NSMaxRange(range) {
                // Measured the way the final selection draws. characterBounds(at:) can disagree with it
                // by a character after the line breaks PDFKit inserts into the page text.
                let bounds = cache[index] ?? page.selection(for: NSRange(location: index, length: 1))?.bounds(for: page) ?? .null
                cache[index] = bounds
                guard !bounds.isNull, !bounds.isEmpty, bounds.width.isFinite, bounds.height.isFinite else { continue }
                glyphs.append(.init(index: index, bounds: bounds))
            }
        }
        glyphBounds[key] = cache
        return glyphs
    }

    private func lineRects(_ selection: PDFSelection) -> [CGRect] {
        guard let pdf else { return [] }
        return selection.selectionsByLine().flatMap { line in
            line.pages.map { pdf.convert(line.bounds(for: $0), from: $0) }
        }
    }
}

// MARK: - Trace view

/// The trace of 圈选查词, unlike handwriting in every way: a fine dotted lasso in selection blue,
/// the color of selection-based 猫忆查, that marches toward the Pencil, a light wash over the area it closes, and the 猫忆查 paw at its
/// clasp, just outside where it began. It never stays on the page; it fades as the lookup opens.
///
/// It lives inside the PDF view, under the dark-mode page filter. Its blue goes through the filter
/// unchanged, as PDFKit's selection does; the paw's colors are compensated to match the menu.
@MainActor final class PDFScribbleTraceView: UIView {
    private static let dotSpacing: CGFloat = 7
    private let area = CAShapeLayer()
    private let lasso = CAShapeLayer()
    private let badge = UIView()
    private var showsArea = false

    /// Selection blue, shared by the lasso, its area and the mark on the words it catches. Resolved
    /// for light: under the dark page filter it turns into the same blue PDFKit's selection shows.
    static let ink = UIColor.systemBlue.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))

    init(frame: CGRect, dark: Bool) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        accessibilityElementsHidden = true
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        func paint(_ color: UIColor) -> CGColor { color.compensatingPDFPageFilter(dark: dark).cgColor }

        area.fillColor = Self.ink.withAlphaComponent(0.1).cgColor
        area.opacity = 0
        lasso.fillColor = nil
        lasso.strokeColor = Self.ink.cgColor
        lasso.lineWidth = 3
        lasso.lineCap = .round
        lasso.lineJoin = .round
        lasso.lineDashPattern = [0.01, NSNumber(value: Double(Self.dotSpacing))]
        for layer in [area, lasso] {
            layer.contentsScale = traits.displayScale > 0 ? traits.displayScale : 2
            self.layer.addSublayer(layer)
        }

        let side: CGFloat = 24
        badge.frame = CGRect(x: 0, y: 0, width: side, height: side)
        badge.layer.cornerRadius = side / 2
        badge.backgroundColor = UIColor(cgColor: paint(UIColor(red: 67 / 255, green: 73 / 255, blue: 67 / 255, alpha: 1)))
        badge.layer.borderWidth = 1.5
        badge.layer.borderColor = paint(LeximoryPalette.paperUI.resolvedColor(with: traits))
        let paw = UIImageView(image: UIImage(systemName: "pawprint.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        paw.tintColor = UIColor(cgColor: paint(.white))
        paw.sizeToFit()
        paw.center = CGPoint(x: side / 2, y: side / 2)
        badge.addSubview(paw)
        badge.alpha = 0
        addSubview(badge)
    }

    required init?(coder: NSCoder) { nil }

    func begin(at point: CGPoint) {
        badge.center = point
        if UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.16) { self.badge.alpha = 1 }
        } else {
            badge.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
            UIView.animate(springDuration: 0.3, bounce: 0.35) {
                self.badge.alpha = 1
                self.badge.transform = .identity
            }
            let march = CABasicAnimation(keyPath: "lineDashPhase")
            march.fromValue = 0
            march.toValue = -Self.dotSpacing
            march.duration = 0.45
            march.repeatCount = .infinity
            lasso.add(march, forKey: "march")
        }
    }

    func draw(_ points: [CGPoint], loop: Bool) {
        if let start = points.first, PDFScribbleGeometry.length(points) > 36 {
            let box = PDFScribbleGeometry.boundingBox(points)
            let away = CGPoint(x: start.x - box.midX, y: start.y - box.midY)
            let distance = max(1, hypot(away.x, away.y))
            badge.center = CGPoint(x: start.x + away.x / distance * 12, y: start.y + away.y / distance * 12)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        lasso.path = Self.smoothPath(points, closed: false)
        area.path = Self.smoothPath(points, closed: true)
        CATransaction.commit()
        guard loop != showsArea else { return }
        showsArea = loop
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = area.presentation()?.opacity ?? area.opacity
        fade.duration = 0.16
        area.opacity = loop ? 1 : 0
        area.add(fade, forKey: "fade")
    }

    /// The lookup took the words: the trace gathers and fades, leaving them marked.
    func complete() {
        leave(duration: 0.24, shrink: 0.92)
    }

    /// Nothing to look up: the trace simply goes.
    func dissolve() {
        leave(duration: 0.18, shrink: 1)
    }

    private func leave(duration: TimeInterval, shrink: CGFloat) {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.alpha = 0
            if !reduceMotion { self.badge.transform = CGAffineTransform(scaleX: shrink * 0.7, y: shrink * 0.7) }
        } completion: { _ in
            self.removeFromSuperview()
        }
    }

    /// Quadratic curves through the midpoints, so the dots follow a fluid line.
    static func smoothPath(_ points: [CGPoint], closed: Bool) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count < 3 {
            for point in points.dropFirst() { path.addLine(to: point) }
        } else {
            for index in 1..<(points.count - 1) {
                let next = points[index + 1]
                path.addQuadCurve(to: CGPoint(x: (points[index].x + next.x) / 2, y: (points[index].y + next.y) / 2),
                                  control: points[index])
            }
            path.addLine(to: points[points.count - 1])
        }
        if closed { path.closeSubpath() }
        return path
    }
}

// MARK: - Dark page filter

extension UIColor {
    /// The color to paint inside a PDF view so that it reads as this color once the dark-mode page
    /// filter (an inversion and a 180-degree hue rotation) has run. Light appearance paints it as is.
    /// Translucent colors blend into white and raise their opacity as needed to stay in gamut.
    func compensatingPDFPageFilter(dark: Bool) -> UIColor {
        guard dark else { return self }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let twiceLuminance = 2 * (0.213 * red + 0.715 * green + 0.072 * blue)
        let opacityScale = max(1, twiceLuminance - min(red, green, blue))
        return UIColor(red: 1 - (twiceLuminance - red) / opacityScale,
                       green: 1 - (twiceLuminance - green) / opacityScale,
                       blue: 1 - (twiceLuminance - blue) / opacityScale,
                       alpha: min(1, alpha * opacityScale))
    }
}

// MARK: - Selection

extension EbookSelection {
    /// A PDF selection as 猫忆查 reads it: the quote with up to 1,400 characters of its page on each side.
    @MainActor static func pdf(_ selection: PDFSelection, in view: PDFView) -> EbookSelection? {
        guard let quote = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !quote.isEmpty, quote.count <= 1024,
              let page = selection.pages.first, let pageText = page.string,
              selection.numberOfTextRanges(on: page) > 0 else { return nil }
        let selectedRange = selection.range(at: 0, on: page)
        let text = pageText as NSString
        guard selectedRange.location != NSNotFound, NSMaxRange(selectedRange) <= text.length else { return nil }
        let start = max(0, selectedRange.location - 1400)
        let end = min(text.length, NSMaxRange(selectedRange) + 1400)
        let context = text.substring(with: NSRange(location: start, length: end - start)) as NSString
        let offset = selectedRange.location - start
        let length = (quote as NSString).length
        let location = String((view.document?.index(for: page) ?? 0) + 1)
        let rect = view.convert(view.convert(selection.bounds(for: page), from: page), to: nil)
        if offset + length <= context.length, context.substring(with: NSRange(location: offset, length: length)) == quote {
            return EbookSelection(quote: quote, context: context as String, offset: offset, location: location, rect: rect)
        }
        return EbookSelection(quote: quote, context: quote, offset: 0, location: location, rect: rect)
    }
}
