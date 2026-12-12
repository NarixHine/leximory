import UIKit

/// 圈选查词 in an article. The Pencil scrolls the text view as well as tracing in it.
/// Glyphs are measured from TextKit's line fragments, so a trace reads exactly the characters drawn.
@MainActor final class TextScribbleLookup: ScribbleLookup {
    private weak var view: RubyTextView?
    private let navigation: ScribbleNavigation
    /// Opens the lookup for a captured range; false when the range cannot be looked up.
    var onCapture: ((NSRange) -> Bool)?

    init(view: RubyTextView) {
        self.view = view
        navigation = ScribbleNavigation(view)
        super.init(host: view)
    }

    override func armed(at point: CGPoint?) -> Bool {
        guard ScribbleLookupPreference.isEnabled, let view, view.window != nil, view.textStorage.length > 0 else { return false }
        return onCapture != nil
    }

    /// Margins hold nothing to trace: a Pencil stroke starting there scrolls without waiting.
    override func allowsTrace(at point: CGPoint) -> Bool {
        guard let view else { return false }
        let reach = Self.textReach
        return !view.scribbleGlyphs(in: CGRect(x: point.x - reach, y: point.y - reach, width: reach * 2, height: reach * 2)).isEmpty
    }

    override func navigationRecognizers() -> [UIGestureRecognizer] { navigation.recognizers }
    override func navigationContext() -> PencilIntent.Context { navigation.context }

    override func setScrollingSuspended(_ suspended: Bool) { navigation.suspend(suspended) }

    override func traceWillBegin() {
        guard let view else { return }
        ReadingGlassMenu.dismiss(from: view)
        view.selectedTextRange = nil
    }

    override func markSurface() -> (layer: CALayer, convert: (CGRect) -> CGRect, unit: CGFloat)? {
        // A scroll view's layer is in content coordinates, so the mark scrolls with the words.
        guard let view else { return nil }
        return (view.layer, { $0 }, 1)
    }

    override func capture(_ points: [CGPoint]) -> Capture? {
        guard let view, points.count >= 2 else { return nil }
        let reach = ScribbleGeometry.boundingBox(points).insetBy(dx: -24, dy: -24)
        let glyphs = view.scribbleGlyphs(in: reach)
        guard let range = ScribbleGeometry.capture(text: view.textStorage.string as NSString, glyphs: glyphs, trace: points, yDown: true) else { return nil }
        return Capture(range: range, rects: ScribbleGeometry.lineRects(view.scribbleGlyphs(in: range), in: range))
    }

    override func lookUp(_ capture: Capture, at point: CGPoint) -> Bool {
        onCapture?(capture.range) ?? false
    }
}

extension RubyTextView {
    /// Each visible character's box, from its baseline to the font's ascender and descender, in the
    /// view's content coordinates. Whitespace has no box.
    func scribbleGlyphs(in rect: CGRect) -> [ScribbleGeometry.Glyph] {
        let inset = textContainerInset
        let local = rect.offsetBy(dx: -inset.left, dy: -inset.top)
        guard let manager = textLayoutManager,
              let first = manager.textLayoutFragment(for: CGPoint(x: max(0, local.minX), y: max(0, local.minY)))
                ?? manager.textLayoutFragment(for: CGPoint(x: 0, y: max(0, local.minY))) else { return [] }
        return glyphs(from: first.rangeInElement.location) { fragment in
            if fragment.minY > local.maxY { return nil }
            return fragment.maxY >= local.minY
        } including: { $0.intersects(rect) }
    }

    /// The boxes of the characters in `range`.
    func scribbleGlyphs(in range: NSRange) -> [ScribbleGeometry.Glyph] {
        guard let manager = textLayoutManager, let storage = manager.textContentManager,
              let start = storage.location(storage.documentRange.location, offsetBy: range.location),
              let end = storage.location(start, offsetBy: range.length) else { return [] }
        let paragraph = manager.textLayoutFragment(for: start)?.rangeInElement.location ?? start
        return glyphs(from: paragraph) { _ in true } stop: { location in
            location.compare(end) != .orderedAscending
        } including: { _ in true }
        .filter { NSLocationInRange($0.index, range) }
    }

    /// Walks layout fragments from `start`. `visit` returns nil to stop, false to skip a fragment.
    private func glyphs(from start: NSTextLocation, visit: (CGRect) -> Bool?, stop: ((NSTextLocation) -> Bool)? = nil,
                        including: (CGRect) -> Bool) -> [ScribbleGeometry.Glyph] {
        guard let manager = textLayoutManager, let storage = manager.textContentManager else { return [] }
        let inset = textContainerInset
        var glyphs: [ScribbleGeometry.Glyph] = []
        manager.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            if let stop, stop(fragment.rangeInElement.location) { return false }
            let frame = fragment.layoutFragmentFrame
            guard let wanted = visit(frame) else { return false }
            guard wanted else { return true }
            let base = storage.offset(from: storage.documentRange.location, to: fragment.rangeInElement.location)
            for line in fragment.textLineFragments {
                let text = line.attributedString, string = text.string as NSString
                let lineEnd = NSMaxRange(line.characterRange)
                let origin = CGPoint(x: inset.left + frame.minX + line.typographicBounds.minX,
                                     y: inset.top + frame.minY + line.typographicBounds.minY)
                let baseline = origin.y + line.glyphOrigin.y
                var index = line.characterRange.location
                while index < lineEnd {
                    let composed = string.rangeOfComposedCharacterSequence(at: index)
                    defer { index = NSMaxRange(composed) }
                    guard string.substring(with: composed).rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil,
                          let font = text.attribute(.font, at: composed.location, effectiveRange: nil) as? UIFont else { continue }
                    let left = line.locationForCharacter(at: composed.location).x
                    let right = NSMaxRange(composed) < lineEnd ? line.locationForCharacter(at: NSMaxRange(composed)).x : line.typographicBounds.width
                    guard right != left else { continue }
                    let box = CGRect(x: origin.x + min(left, right), y: baseline - font.ascender,
                                     width: abs(right - left), height: font.ascender - font.descender)
                    if including(box) { glyphs.append(.init(index: base + composed.location, bounds: box)) }
                }
            }
            return true
        }
        return glyphs
    }
}
