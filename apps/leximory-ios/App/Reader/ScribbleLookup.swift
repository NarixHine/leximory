import UIKit
import UIKit.UIGestureRecognizerSubclass

// MARK: - Preference

/// 圈选查词: while reading, Apple Pencil traces the words to look up and fingers keep scrolling.
/// One switch for every reading surface: PDFs, articles, EPUBs and webpages.
@MainActor enum ScribbleLookupPreference {
    /// Kept from when only PDFs offered it, so an earlier choice still holds.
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

/// How a Pencil trace becomes the words it means. Coordinates have y growing upward, as on a PDF
/// page; surfaces measured in UIKit space pass `yDown`.
///
/// A loop, closed or nearly so, takes the words it surrounds on the lines it spans from top to bottom,
/// plus the words its own line runs through there, so a hurried loop that clips a letter still means
/// that word, while rising into the line above or dipping into the line below does not. A line takes the words it runs through or sits just
/// beneath, so striking through or underlining works too. Any word the trace touches is taken whole, as
/// is one about a third inside; CJK characters are taken one by one, as drawn. When the trace's main
/// reading finds nothing, the other is tried before giving up.
enum ScribbleGeometry {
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

    static func capture(text: NSString, glyphs: [Glyph], trace: [CGPoint], yDown: Bool = false) -> NSRange? {
        if yDown {
            return capture(text: text, glyphs: glyphs.map { Glyph(index: $0.index, bounds: flipped($0.bounds)) },
                           trace: trace.map { CGPoint(x: $0.x, y: -$0.y) })
        }
        guard trace.count >= 2, !glyphs.isEmpty else { return nil }
        let reach = boundingBox(trace)
        let heights = glyphs.map(\.bounds.height).filter { $0 > 0 }.sorted()
        let lineHeight = heights.isEmpty ? 12 : heights[heights.count / 2]
        let nearby = glyphs.filter { $0.bounds.intersects(reach.insetBy(dx: -lineHeight, dy: -lineHeight)) }
        guard !nearby.isEmpty else { return nil }
        let vertical = runsDown(nearby)
        // Through the ink, not the edge a loop runs along between characters, and through the body of
        // the line, not the space it keeps above and below, so a line drawn between two lines reads as
        // underlining the upper one. CJK characters sit edge to edge with no spaces between words, so
        // a loop round some always runs along its neighbors' edges: theirs is a deeper core.
        func touched(_ glyph: Glyph) -> Bool {
            let box = glyph.bounds
            let along: CGFloat = isIdeographic(text, NSRange(location: glyph.index, length: 1)) ? 0.3 : 0.2
            let body = vertical ? box.insetBy(dx: box.width * 0.2, dy: box.height * along) : box.insetBy(dx: box.width * along, dy: box.height * 0.2)
            return touches(body, trace: trace, tolerance: 0)
        }
        // A loop has to rise above the words it goes round, into the lower half of the line before, and
        // dip into the line after: it surrounds only the lines it spans from top to bottom somewhere.
        func spanned(_ glyph: Glyph) -> Bool {
            let box = glyph.bounds
            return [0.2, 0.5, 0.8].allSatisfy { (share: CGFloat) in
                contains(trace, vertical ? CGPoint(x: box.minX + box.width * share, y: box.midY)
                                         : CGPoint(x: box.midX, y: box.minY + box.height * share))
            }
        }
        func surrounded() -> [Int: CGFloat] {
            let lines = nearby.filter { $0.bounds.intersects(reach) && spanned($0) }.map(\.bounds)
            var scores: [Int: CGFloat] = [:]
            for glyph in nearby where glyph.bounds.intersects(reach) && lines.contains(where: { sameLine($0, glyph.bounds, vertical: vertical) }) {
                let covered = touched(glyph) ? 1 : coverage(of: glyph.bounds, in: trace)
                if covered > 0 { scores[glyph.index] = covered }
            }
            return scores
        }
        // Struck through, or underlined where the line runs beneath the words rather than through any:
        // a stroke across the top of a line also sits just beneath the line before.
        func crossed() -> [Int: CGFloat] {
            let struck = nearby.filter(touched)
            let taken = struck.isEmpty ? nearby.filter { underlines($0.bounds, trace: trace) } : struck
            return Dictionary(uniqueKeysWithValues: taken.map { ($0.index, CGFloat(1)) })
        }
        let readings = shape(of: trace) == .loop ? [surrounded, crossed] : [crossed, surrounded]
        for reading in readings {
            if let range = range(scores: reading(), in: text) { return range }
        }
        return nil
    }

    /// Whether the text runs in columns: consecutive glyphs mostly step down rather than across.
    static func runsDown(_ glyphs: [Glyph]) -> Bool {
        let ordered = glyphs.sorted { $0.index < $1.index }
        var down = 0, across = 0
        for (a, b) in zip(ordered, ordered.dropFirst()) where b.index == a.index + 1 {
            let dx = abs(b.bounds.midX - a.bounds.midX), dy = abs(b.bounds.midY - a.bounds.midY)
            if dy > dx { down += 1 } else if dx > dy { across += 1 }
        }
        return down > across
    }

    /// Whether two glyphs share a line, or a column in vertical writing.
    static func sameLine(_ a: CGRect, _ b: CGRect, vertical: Bool) -> Bool {
        vertical ? min(a.maxX, b.maxX) - max(a.minX, b.minX) >= min(a.width, b.width) * 0.5
                 : min(a.maxY, b.maxY) - max(a.minY, b.minY) >= min(a.height, b.height) * 0.5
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
                // Touched, or with a letter wholly inside, or about a third inside.
                let mean = values.reduce(0, +) / CGFloat(values.count)
                if strongest >= 1 || mean >= 0.35 { chosen.append(word) }
                if strongest > (best?.score ?? 0) { best = (strongest, word) }
            }
        }
        if chosen.isEmpty, let best, best.score >= 0.2 { chosen = [best.range] }
        guard let first = chosen.map(\.location).min(), let last = chosen.map({ NSMaxRange($0) }).max(), last > first else { return nil }
        return NSRange(location: first, length: last - first)
    }

    /// The captured glyphs joined into one box per line (or per column, in vertical writing), in
    /// reading order. Any coordinate space works.
    static func lineRects(_ glyphs: [Glyph], in range: NSRange) -> [CGRect] {
        var rects: [CGRect] = []
        for glyph in glyphs.filter({ NSLocationInRange($0.index, range) }).sorted(by: { $0.index < $1.index }) {
            let next = glyph.bounds
            if let current = rects.last, continues(current, with: next) {
                rects[rects.count - 1] = current.union(next)
            } else {
                rects.append(next)
            }
        }
        return rects
    }

    /// Whether the next glyph carries the line on: level with it and further along, across or down.
    static func continues(_ line: CGRect, with next: CGRect) -> Bool {
        let across = min(line.maxY, next.maxY) - max(line.minY, next.minY)
        if across >= min(line.height, next.height) * 0.5, next.minX >= line.maxX - next.width * 0.5 { return true }
        let down = min(line.maxX, next.maxX) - max(line.minX, next.minX)
        // A column already, or a single glyph that may start one.
        let column = line.height > line.width || (line.width <= next.width * 1.5 && line.height <= next.height * 1.5)
        return column && down >= min(line.width, next.width) * 0.5 && next.minY >= line.maxY - next.height * 0.5
            && across < min(line.height, next.height) * 0.5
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

    private static func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: -rect.maxY, width: rect.width, height: rect.height)
    }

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
        guard range.length > 0, range.location < text.length, let scalar = text.substring(with: text.rangeOfComposedCharacterSequence(at: range.location)).unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x3134F:
            return true
        default:
            return false
        }
    }
}

// MARK: - Gesture

/// Follows one Apple Pencil stroke while its intent is read. It begins once the stroke reads as a
/// trace, and fails once it reads as moving the page, leaving the touch to the surface's scrolling or
/// page turning, which waits on it. A tap stays a tap, and holding the Pencil still leaves the touch
/// to the surface's own text selection. Whenever native selection claims the stroke, before or
/// after it reads as a trace, the trace gives way to it.
final class PencilTraceGestureRecognizer: UIGestureRecognizer {
    static let holdLimit: TimeInterval = 0.45
    private(set) var points: [CGPoint] = []
    private(set) var predicted: [CGPoint] = []
    /// Starts reading a stroke's intent as it touches down.
    var intent: ((UITouch) -> PencilIntent)?
    /// A stroke touched down, and may yet trace.
    var touchedDown: (() -> Void)?
    /// The stroke turned out to move the page, or to be a tap or a hold.
    var steppedAside: (() -> Void)?
    /// Gestures that win the stroke whenever they claim it, such as native text selection.
    var yields: ((UIGestureRecognizer) -> Bool)?
    private(set) var reading = PencilIntent()
    private var touch: UITouch?
    private var startTime: TimeInterval = 0
    private var holdCheck: DispatchWorkItem?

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
        reading = intent?(first) ?? PencilIntent()
        reading.add(first.preciseLocation(in: nil), at: first.timestamp)
        touchedDown?()
        // A Pencil held perfectly still sends no further samples; the hold is noticed all the same.
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.touch === first, self.state == .possible else { return }
            if self.claimedElsewhere(first) || self.reading.isStill { self.stepAside() }
        }
        holdCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdLimit, execute: check)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        if claimedElsewhere(touch) { giveWay(); return }
        for sample in event.coalescedTouches(for: touch) ?? [touch] {
            append(sample.preciseLocation(in: view))
            if state == .possible { reading.add(sample.preciseLocation(in: nil), at: sample.timestamp) }
        }
        predicted = (event.predictedTouches(for: touch) ?? []).map { $0.preciseLocation(in: view) }
        guard state == .possible else { state = .changed; return }
        switch reading.verdict {
        case .trace: state = .began
        case .navigate: stepAside()
        case .undecided: if reading.isStill, touch.timestamp - startTime > Self.holdLimit { stepAside() }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        append(touch.preciseLocation(in: view))
        predicted = []
        if claimedElsewhere(touch) { giveWay(); return }
        guard state == .possible else { state = .ended; return }
        // Lifted before the stroke said enough: short traces still look their words up.
        reading.add(touch.preciseLocation(in: nil), at: touch.timestamp)
        if reading.settle() == .trace { state = .ended } else { stepAside() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        if state == .possible { stepAside() } else { state = .cancelled }
    }

    override func reset() {
        super.reset()
        holdCheck?.cancel(); holdCheck = nil
        touch = nil
        points = []
        predicted = []
        reading = PencilIntent()
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    private func stepAside() {
        state = .failed
        steppedAside?()
    }

    /// Whether a gesture this stroke yields to has begun with it.
    private func claimedElsewhere(_ touch: UITouch) -> Bool {
        guard let yields else { return false }
        return (touch.gestureRecognizers ?? []).contains { other in
            other !== self && (other.state == .began || other.state == .changed) && yields(other)
        }
    }

    private func giveWay() {
        if state == .possible { stepAside() } else { state = .cancelled }
    }

    private func append(_ point: CGPoint) {
        if let last = points.last, hypot(point.x - last.x, point.y - last.y) < 0.75 { return }
        points.append(point)
    }
}

// MARK: - Navigation

/// The scroll view a surface's Apple Pencil also moves. Its pan waits on each Pencil stroke's intent,
/// so a scroll catches up to the Pencil the moment it reads as one, and it holds still during a
/// trace so a resting palm cannot move the text.
@MainActor final class ScribbleNavigation {
    private weak var scroll: UIScrollView?

    init(_ scroll: UIScrollView) {
        self.scroll = scroll
    }

    var recognizers: [UIGestureRecognizer] { [scroll?.panGestureRecognizer].compactMap { $0 } }

    /// Moves down always, as a finger's drag at least bounces; sideways only where the content is wider.
    var context: PencilIntent.Context {
        guard let scroll else { return PencilIntent.Context() }
        let inset = scroll.adjustedContentInset
        let wide = scroll.contentSize.width + inset.left + inset.right > scroll.bounds.width + 1
        return PencilIntent.Context(movesHorizontally: wide || scroll.alwaysBounceHorizontal)
    }

    func suspend(_ suspended: Bool) {
        scroll?.panGestureRecognizer.isEnabled = !suspended
        scroll?.pinchGestureRecognizer?.isEnabled = !suspended
    }
}

// MARK: - Lookup

/// Turns Apple Pencil traces into 猫忆查 lookups, as if the words had been selected and 猫忆查
/// chosen, while the same Pencil keeps scrolling and turning pages: each stroke's intent is read
/// as it is drawn (`PencilIntent`), and the surface's own scrolling takes the strokes that move the
/// page. Each reading surface supplies where it can trace, how it moves, the words a trace takes and
/// how a lookup opens there; this class owns the gesture, the trace and the mark, so every surface
/// draws and behaves the same.
///
/// The words being traced, and then explained, carry a rounded outline until the lookup or its
/// menu closes. Surfaces that measure text asynchronously call `captureBecameReady()`; a trace
/// lifted before then waits for it briefly.
@MainActor class ScribbleLookup: NSObject, UIGestureRecognizerDelegate {
    struct Capture {
        let range: NSRange
        /// One box per captured line, in the host view's coordinates.
        let rects: [CGRect]
        var payload: Any? = nil
    }

    private(set) weak var host: UIView?
    let recognizer = PencilTraceGestureRecognizer()
    private let approach = PencilApproach()
    /// Lets touch handlers that started with the Pencil step aside.
    var willBegin: (() -> Void)?
    private var trace: ScribbleTraceView?
    private var mark: CAShapeLayer?
    private var lastPreview: CFTimeInterval = 0
    private var points: [CGPoint] = []
    private var awaiting: [CGPoint]?
    private var awaitLimit: Task<Void, Never>?

    init(host: UIView) {
        self.host = host
        super.init()
        recognizer.addTarget(self, action: #selector(traced(_:)))
        recognizer.delegate = self
        recognizer.intent = { [weak self] touch in
            PencilIntent(context: self?.navigationContext() ?? PencilIntent.Context(),
                         approach: self?.approach.velocity(before: touch.timestamp))
        }
        recognizer.touchedDown = { [weak self] in self?.traceMayBegin() }
        recognizer.steppedAside = { [weak self] in self?.traceWontBegin() }
        recognizer.yields = { [weak self] other in self?.yields(to: other) ?? false }
        host.addGestureRecognizer(recognizer)
        approach.recognizer.delegate = self
        host.addGestureRecognizer(approach.recognizer)
    }

    // MARK: Surface

    /// Whether a Pencil touch here traces words rather than scrolls.
    func armed(at point: CGPoint?) -> Bool { false }
    /// Places where the Pencil must keep its usual meaning, such as selection handles, or where
    /// there is nothing to trace, such as margins, so a stroke there scrolls without waiting.
    func allowsTrace(at point: CGPoint) -> Bool { true }
    /// How close to text, in screen points, a trace can start: a loop starts close beside its words.
    static let textReach: CGFloat = 28
    func setScrollingSuspended(_ suspended: Bool) {}
    /// The gestures that move the page, which wait on each Pencil stroke's intent before taking it.
    func navigationRecognizers() -> [UIGestureRecognizer] { [] }
    /// Which ways the page moves, and which way its lines run.
    func navigationContext() -> PencilIntent.Context { PencilIntent.Context() }
    /// A Pencil stroke touched down and may yet trace: work a trace needs can start early, as long
    /// as it changes nothing the reader can see.
    func traceMayBegin() {}
    /// The stroke moved the page, or was a tap or a hold, after all.
    func traceWontBegin() {}
    /// A trace began: clear selections, menus and anything else the Pencil touched.
    func traceWillBegin() {}
    var canCapture: Bool { true }
    func capture(_ points: [CGPoint]) -> Capture? { nil }
    /// The layer the mark is painted on, so it moves with the text, and how to place host rects in it.
    func markSurface() -> (layer: CALayer, convert: (CGRect) -> CGRect, unit: CGFloat)? { nil }
    /// Opens the lookup for the captured words. Returns false when it cannot.
    func lookUp(_ capture: Capture, at point: CGPoint) -> Bool { false }
    func traceAppearance() -> ScribbleTraceView.Appearance {
        .standard(dark: host?.traitCollection.userInterfaceStyle == .dark)
    }

    // MARK: Life cycle

    func tearDown() {
        recognizer.isEnabled = false
        host?.removeGestureRecognizer(recognizer)
        host?.removeGestureRecognizer(approach.recognizer)
        setScrollingSuspended(false)
        awaitLimit?.cancel(); awaiting = nil
        trace?.removeFromSuperview(); trace = nil
        mark?.removeFromSuperlayer(); mark = nil
    }

    /// The lookup closed: its words let go of their mark.
    func endLookup() {
        guard trace == nil, awaiting == nil else { return }
        clearMark()
    }

    var isTracing: Bool { trace != nil || awaiting != nil }

    /// Native text selection outranks tracing: its loupe, drag-to-select and handles, and the long
    /// presses that open menus or lift a drag. Instant presses that only highlight on touch-down,
    /// and the gestures that move the page, are not selection.
    func yields(to other: UIGestureRecognizer) -> Bool {
        guard other !== recognizer, other !== approach.recognizer,
              !navigationRecognizers().contains(where: { $0 === other }) else { return false }
        if let press = other as? UILongPressGestureRecognizer { return press.minimumPressDuration >= 0.1 }
        let kind = String(describing: type(of: other))
        return kind.contains("TextRefinement") || kind.contains("TextRangeAdjustment")
    }

    // MARK: Gesture delegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === recognizer else { return true }
        guard touch.type == .pencil, let host else { return false }
        let point = touch.location(in: host)
        return armed(at: point) && allowsTrace(at: point)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === approach.recognizer
    }

    /// The page's scrolling waits to see whether a Pencil stroke traces. Fingers never reach the
    /// trace recognizer, so they scroll without waiting.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === recognizer && navigationRecognizers().contains { $0 === other }
    }

    @objc private func traced(_ recognizer: PencilTraceGestureRecognizer) {
        switch recognizer.state {
        case .began:
            begin(recognizer.points)
            extend(recognizer.points, predicted: recognizer.predicted, force: true)
        case .changed:
            extend(recognizer.points, predicted: recognizer.predicted, force: false)
        case .ended:
            // A short trace can be read only once the Pencil lifts.
            if trace == nil { begin(recognizer.points) }
            finish(recognizer.points)
        default:
            cancel()
        }
    }

    // MARK: Trace

    func begin(_ points: [CGPoint]) {
        guard let host, let start = points.first else { return }
        awaitLimit?.cancel(); awaiting = nil
        willBegin?()
        traceWillBegin()
        // A resting palm must not move the text out from under the trace.
        setScrollingSuspended(true)
        mark?.removeFromSuperlayer(); mark = nil
        trace?.removeFromSuperview()
        let view = ScribbleTraceView(frame: host.bounds, appearance: traceAppearance())
        host.addSubview(view)
        trace = view
        self.points = points
        view.begin(at: start)
    }

    func extend(_ points: [CGPoint], predicted: [CGPoint] = [], force: Bool) {
        guard let trace else { return }
        self.points = points
        trace.draw(points + predicted, loop: ScribbleGeometry.shape(of: points) == .loop)
        let now = CACurrentMediaTime()
        guard canCapture, force || now - lastPreview >= 1.0 / 30 else { return }
        lastPreview = now
        showMark(capture(points)?.rects ?? [])
    }

    /// Looks up the traced words. Returns whether the trace found any; a surface still measuring
    /// returns false and finishes once it can.
    @discardableResult func finish(_ points: [CGPoint]) -> Bool {
        setScrollingSuspended(false)
        guard trace != nil else { return false }
        self.points = points
        guard canCapture else {
            awaiting = points
            awaitLimit = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, self.awaiting != nil else { return }
                self.awaiting = nil
                self.trace?.dissolve(); self.trace = nil
                self.clearMark()
            }
            return false
        }
        return complete(points)
    }

    func cancel() {
        setScrollingSuspended(false)
        awaitLimit?.cancel(); awaiting = nil
        trace?.dissolve(); trace = nil
        clearMark()
    }

    /// An asynchronous surface finished measuring: preview the trace so far, or finish one already lifted.
    func captureBecameReady() {
        if let lifted = awaiting {
            awaitLimit?.cancel(); awaiting = nil
            complete(lifted)
        } else if trace != nil {
            showMark(capture(points)?.rects ?? [])
        }
    }

    @discardableResult private func complete(_ points: [CGPoint]) -> Bool {
        guard let host, let captured = capture(points) else {
            trace?.dissolve(); trace = nil
            clearMark()
            return false
        }
        trace?.complete(); trace = nil
        showMark(captured.rects)
        #if !targetEnvironment(macCatalyst)
        if let end = points.last { UICanvasFeedbackGenerator(view: host).pathCompleted(at: end) }
        #endif
        guard lookUp(captured, at: points.last ?? .zero) else { clearMark(); return false }
        return true
    }

    // MARK: Mark

    /// The words the trace caught, held as if the lasso had tightened around them: a rounded selection-
    /// blue outline hugging each line over a faint tint. It must never pass for a highlight, which is a
    /// flat, square-ended fill and may itself be blue, so the outline carries the mark and the tint
    /// stays too light to read as ink.
    func showMark(_ rects: [CGRect]) {
        guard let surface = markSurface() else { return }
        let layer = mark ?? CAShapeLayer()
        if mark == nil {
            let ink = traceAppearance().ink
            layer.fillColor = ink.withAlphaComponent(0.1).cgColor
            layer.strokeColor = ink.cgColor
            layer.lineJoin = .round
            layer.zPosition = 1
            surface.layer.addSublayer(layer)
            mark = layer
        }
        // Keep the outline and its clearance constant on screen, whatever the zoom.
        let unit = surface.unit
        let path = CGMutablePath()
        for line in rects {
            let rect = surface.convert(line.insetBy(dx: -3, dy: -1.5))
            let radius = min(rect.height / 2, rect.width / 2, 7 * unit)
            path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.lineWidth = 1.5 * unit
        layer.path = path
        CATransaction.commit()
    }

    func clearMark() {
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
}

// MARK: - Trace view

/// The trace of 圈选查词, unlike handwriting in every way: a fine dotted lasso in selection blue,
/// the color of selection-based 猫忆查, that marches toward the Pencil, a light wash over the area
/// it closes, and the 猫忆查 paw at its clasp, just outside where it began. It never stays on the
/// page; it fades as the lookup opens.
@MainActor final class ScribbleTraceView: UIView {
    struct Appearance {
        /// The lasso, its area and the mark on the words it catches.
        let ink: UIColor
        /// Paints the paw's surface colors, for views whose content is filtered after drawing.
        let paint: (UIColor) -> UIColor
        let dark: Bool

        static func standard(dark: Bool) -> Appearance {
            Appearance(ink: UIColor.systemBlue.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)),
                       paint: { $0 }, dark: dark)
        }
    }

    private static let dotSpacing: CGFloat = 7
    private let area = CAShapeLayer()
    private let lasso = CAShapeLayer()
    private let badge = UIView()
    private var showsArea = false

    init(frame: CGRect, appearance: Appearance) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        accessibilityElementsHidden = true
        // Above a text view's own fragment views and decorations.
        layer.zPosition = 100
        let traits = UITraitCollection(userInterfaceStyle: appearance.dark ? .dark : .light)
        func paint(_ color: UIColor) -> CGColor { appearance.paint(color).cgColor }

        area.fillColor = appearance.ink.withAlphaComponent(0.1).cgColor
        area.opacity = 0
        lasso.fillColor = nil
        lasso.strokeColor = appearance.ink.cgColor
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

    /// Points arrive in the host's coordinates; the view may sit at a scrolled origin.
    private func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }

    func begin(at point: CGPoint) {
        badge.center = local(point)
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
        if let start = points.first, ScribbleGeometry.length(points) > 36 {
            let box = ScribbleGeometry.boundingBox(points)
            let away = CGPoint(x: start.x - box.midX, y: start.y - box.midY)
            let distance = max(1, hypot(away.x, away.y))
            badge.center = local(CGPoint(x: start.x + away.x / distance * 12, y: start.y + away.y / distance * 12))
        }
        let path = points.map(local)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        lasso.path = Self.smoothPath(path, closed: false)
        area.path = Self.smoothPath(path, closed: true)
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

// MARK: - Captured words without 猫忆查

extension ReadingSelectionMenu {
    /// What traced words offer when 猫忆查 cannot answer, as the selection menu would: the system
    /// dictionary, copy and web search.
    static func capturedActions(quote: String, source: UIView, rect: CGRect, search: ((String) -> Void)?) -> [UIMenuElement] {
        [dictionaryAction(term: quote, source: source, rect: rect),
         UIAction(title: String(localized: "复制")) { _ in UIPasteboard.general.string = quote },
         searchAction(query: quote, perform: search)]
    }

    /// The system dictionary for a term, presented from the view that holds it.
    static func dictionaryAction(term: String, source: UIView, rect: CGRect) -> UIAction {
        UIAction(title: String(localized: "辞典"), image: dictionaryImage) { [weak source] _ in
            guard let source, !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            var responder: UIResponder? = source
            while let current = responder {
                if let controller = current as? UIViewController {
                    guard controller.presentedViewController == nil else { return }
                    let dictionary = UIReferenceLibraryViewController(term: term)
                    dictionary.view.accessibilityIdentifier = "ebook-dictionary"
                    dictionary.popoverPresentationController?.sourceView = source
                    dictionary.popoverPresentationController?.sourceRect = rect
                    controller.present(dictionary, animated: true)
                    return
                }
                responder = current.next
            }
        }
    }
}
