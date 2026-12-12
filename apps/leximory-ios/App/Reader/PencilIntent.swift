import UIKit

/// Tells, within the first few points of an Apple Pencil stroke, whether it means to move the page
/// or to trace words, so one Pencil scrolls, turns pages and traces on the same surface without a
/// mode or a switch.
///
/// The two motions differ in more than their first points, and the evidence arrives in order:
/// - **Before contact**, on iPads that sense a hovering Pencil: a scroll swoops in, already moving
///   the way it will drag; a trace hovers over the words it is about to circle.
/// - **At contact**: a flick lands moving; a trace lands where it aimed and sets off from rest.
/// - **Where it starts**: strokes starting where there is no text, such as a PDF's margins, scroll
///   without waiting (the surface declines to trace there).
/// - **Direction**: underlines, strikes and the long sides of loops run within 40° of the lines; a
///   scroll heads more steeply across them.
/// - **Shape**: a hand dragging a page stays straight for its first centimeters, its wrist's arc far
///   too wide to show; a loop round a word turns at once.
/// - **Speed**: a page turned along the lines is flicked; an underline is drawn with care.
///
/// Each sample updates the reading, which commits as soon as the evidence suffices. A plainly
/// straight stroke across the lines scrolls after 11 to 12 pt, about where a finger's scroll begins
/// and within a frame for a flick; anything less plain is settled by 16 to 22 pt. The nib's slip or
/// hook as it lands, and the wander of a real hand, never count as a loop's turn: a loop is still
/// turning in its latest stretch, which a skid at the start is not.
struct PencilIntent {
    enum Verdict: Equatable { case undecided, navigate, trace }

    /// What the surface under the Pencil can do.
    struct Context: Equatable {
        /// Across the lines of text: down the page for horizontal writing, sideways for vertical.
        var across = CGVector(dx: 0, dy: 1)
        var movesVertically = true
        var movesHorizontally = false
    }

    struct Reading: Equatable {
        /// From touch-down to the latest sample.
        var distance: CGFloat
        /// Which way it has gone, from past the landing once it can tell.
        var heading: CGVector
        /// Radians the stroke has turned past its landing: between the way it set off and the way it
        /// now runs, or twice how far it now runs off its overall line, whichever is more. Nil until
        /// enough of the path lies past the landing to tell.
        var turn: CGFloat?
        /// Radians the latest part of the stroke has turned: from 40% of the way along to now. A slip
        /// or hook as the nib lands falls out of it as the stroke goes on; a loop keeps turning.
        var recentTurn: CGFloat?
        /// Menger curvature through where it set off, its middle and where it is now: 1/r for an arc
        /// of radius r, whatever its length.
        var curvature: CGFloat
        /// Speed over the first 16 ms of contact, in points per second.
        var landing: CGFloat
        /// Speed over the latest 24 ms.
        var speed: CGFloat
        var elapsed: TimeInterval
    }

    static let still: CGFloat = 4
    /// The nib slips a point or two as it lands; shape is read beyond it.
    static let landing: CGFloat = 4
    /// Headings are read over this much of the path, enough to even out a hand's tremor.
    static let span: CGFloat = 4
    /// How far off its line a real Pencil's path wanders over a few points, nib and hand together.
    static let wander: CGFloat = 0.4
    /// How far from the lines of text a stroke may run and still read as along them.
    static let flatness: CGFloat = 40 * .pi / 180
    /// Steeper than this from the lines, a stroke heads squarely across them.
    static let steepness: CGFloat = 60 * .pi / 180

    let context: Context
    /// The Pencil's velocity just before it touched down, in points per second, when the iPad sensed
    /// it hovering.
    let approach: CGVector?
    private var samples: [(point: CGPoint, time: TimeInterval)] = []
    private(set) var verdict: Verdict = .undecided

    init(context: Context = Context(), approach: CGVector? = nil) {
        self.context = context
        self.approach = approach
    }

    /// Adds a sample in a fixed frame, such as the window's, and returns the verdict so far.
    @discardableResult mutating func add(_ point: CGPoint, at time: TimeInterval) -> Verdict {
        if let last = samples.last, hypot(point.x - last.point.x, point.y - last.point.y) < 0.25, time - last.time < 0.004 { return verdict }
        samples.append((point, time))
        if verdict == .undecided { verdict = judge(final: false) }
        return verdict
    }

    /// The Pencil lifted. A stroke that never left its spot stays undecided: a tap.
    @discardableResult mutating func settle() -> Verdict {
        if verdict == .undecided { verdict = judge(final: true) }
        return verdict
    }

    /// Whether the Pencil has stayed where it touched down.
    var isStill: Bool { (reading?.distance ?? 0) < Self.still }

    var reading: Reading? {
        guard let origin = samples.first, let last = samples.last else { return nil }
        let dx = last.point.x - origin.point.x, dy = last.point.y - origin.point.y
        let distance = hypot(dx, dy)
        guard distance > 0 else {
            return Reading(distance: 0, heading: CGVector(dx: 0, dy: 0), turn: 0, recentTurn: 0, curvature: 0, landing: 0, speed: 0,
                           elapsed: last.time - origin.time)
        }
        var heading = CGVector(dx: dx / distance, dy: dy / distance)
        // How far the heading has rotated: just past the landing, against the latest stretch,
        // both measured along the path so sample spacing makes no difference. A loop's rotation
        // keeps growing; a hand's tremor only rocks it a few degrees either way.
        var lengths: [CGFloat] = [0]
        for (a, b) in zip(samples, samples.dropFirst()) { lengths.append(lengths[lengths.count - 1] + Self.gap(a.point, b.point)) }
        func point(along distance: CGFloat) -> CGPoint {
            guard let index = lengths.firstIndex(where: { $0 >= distance }), index > 0 else { return samples[0].point }
            let a = samples[index - 1].point, b = samples[index].point
            let t = (distance - lengths[index - 1]) / max(lengths[index] - lengths[index - 1], .ulpOfOne)
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        // Shape is read from past the slip as the nib lands.
        let cleared = Self.landing, travelled = lengths[lengths.count - 1]
        let clear = point(along: cleared)
        let latest = Self.unit(from: point(along: travelled - Self.span), to: last.point)
        var turn: CGFloat?
        if travelled - cleared >= Self.span * 2 {
            let opening = Self.unit(from: clear, to: point(along: cleared + Self.span))
            // Also against the way it has gone overall: a loop that has rounded its end runs off the
            // line of its chord even when its two ends happen to run alike.
            let overall = Self.unit(from: clear, to: last.point)
            turn = max(Self.between(opening, latest), 2 * Self.between(overall, latest))
        }
        var recentTurn: CGFloat?
        let anchor = max(cleared, travelled * 0.4)
        if travelled - anchor >= Self.span * 2 {
            recentTurn = Self.between(Self.unit(from: point(along: anchor), to: point(along: anchor + Self.span)), latest)
        }
        var curvature: CGFloat = 0
        if travelled - cleared >= 2, Self.gap(clear, last.point) > 0 {
            // The way it has gone, without the nib's slip as it landed.
            heading = Self.unit(from: clear, to: last.point)
            let middle = point(along: (cleared + travelled) / 2)
            let a = Self.gap(clear, middle), b = Self.gap(middle, last.point), c = Self.gap(clear, last.point)
            let doubleArea = abs((middle.x - clear.x) * (last.point.y - clear.y) - (middle.y - clear.y) * (last.point.x - clear.x))
            if a > 0, b > 0, c > 0 { curvature = 2 * doubleArea / (a * b * c) }
        }
        let landing = samples.last(where: { $0.time > origin.time && $0.time - origin.time <= 0.016 }).map {
            Self.gap($0.point, origin.point) / CGFloat($0.time - origin.time)
        } ?? 0
        let recent = samples.first(where: { last.time - $0.time <= 0.024 }) ?? origin
        let speed = last.time > recent.time ? Self.gap(last.point, recent.point) / CGFloat(last.time - recent.time) : 0
        return Reading(distance: distance, heading: heading, turn: turn, recentTurn: recentTurn, curvature: curvature,
                       landing: landing, speed: speed, elapsed: last.time - origin.time)
    }

    // MARK: Judgment

    private func judge(final: Bool) -> Verdict {
        guard let reading, reading.distance >= Self.still else { return .undecided }
        let distance = reading.distance
        let degrees = CGFloat.pi / 180
        let turn = reading.turn ?? 0, recent = reading.recentTurn ?? 0
        // A loop keeps turning. A hand dragging a page never turns this far, and a hook as the nib
        // lands shows only in the whole turn, not the recent one.
        if distance >= 12, turn > 30 * degrees, recent > 22 * degrees { return .trace }
        // The curvature a path wandering by `wander` could fake over what has been read of its shape;
        // a loop round a word, radius 25 pt and less, curves well past it by 16 pt.
        let shape = max(distance - Self.landing, 1)
        let wander = 8 * Self.wander / (shape * shape)

        let swooped = approach.map { $0.dx * reading.heading.dx + $0.dy * reading.heading.dy >= 180 } ?? false
        let ballistic = swooped || reading.landing >= 220

        // Underlines, strikes and the long sides of loops run within `flatness` of the lines;
        // anything steeper heads across them.
        let along = CGVector(dx: context.across.dy, dy: -context.across.dx)
        let slope = Self.angle(reading.heading, along)
        let movesAcross = abs(context.across.dy) >= abs(context.across.dx) ? context.movesVertically : context.movesHorizontally
        let movesAlong = abs(context.across.dy) >= abs(context.across.dx) ? context.movesHorizontally : context.movesVertically
        if slope <= Self.flatness {
            // Where underlines and strikes run: only a flick moves the page this way.
            let flicked = movesAlong && ballistic && reading.speed >= 450 && turn <= 10 * degrees
            if flicked, distance >= 8 { return .navigate }
            if distance >= (movesAlong && ballistic ? 16 : 8) || final { return flicked ? .navigate : .trace }
            return .undecided
        }
        guard movesAcross else { return distance >= 8 || final ? .trace : .undecided }
        // Heading across the lines, where the page goes. Plainly straight, it scrolls as soon as a
        // loop setting off this way would have shown its turn: about where a finger's scroll begins,
        // within a frame for a flick. A slant, where a loop sets off from near its gently curving
        // flat side, runs straight a little longer.
        let steep = slope >= Self.steepness
        let quick: CGFloat = steep ? (ballistic ? 11 : 12) : 16
        if reading.turn != nil, distance >= quick, turn <= 6 * degrees, reading.curvature <= wander { return .navigate }
        // By 16 pt a loop round a word is still turning past 22°, while a drag, however it landed,
        // has settled within 8°. Between the two, a few more points tell.
        if distance >= 16, recent <= 8 * degrees, turn <= 60 * degrees { return .navigate }
        if distance >= 16, recent > 22 * degrees, turn > 22 * degrees { return .trace }
        if distance >= 22 || final { return recent <= 12 * degrees ? .navigate : .trace }
        return .undecided
    }

    /// Radians between a direction's line and an axis, from 0 to π/2.
    private static func angle(_ a: CGVector, _ b: CGVector) -> CGFloat {
        let la = hypot(a.dx, a.dy), lb = hypot(b.dx, b.dy)
        guard la > 0, lb > 0 else { return .pi / 2 }
        return acos(min(1, abs(a.dx * b.dx + a.dy * b.dy) / (la * lb)))
    }

    private static func gap(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// Radians between two unit directions, from 0 to π.
    private static func between(_ a: CGVector, _ b: CGVector) -> CGFloat { acos(max(-1, min(1, a.dx * b.dx + a.dy * b.dy))) }

    private static func unit(from a: CGPoint, to b: CGPoint) -> CGVector {
        let length = max(gap(a, b), .ulpOfOne)
        return CGVector(dx: (b.x - a.x) / length, dy: (b.y - a.y) / length)
    }
}

/// Where a hovering Apple Pencil has just been, to tell how it was moving as it touched down. Only
/// iPads that sense the Pencil above the screen report it; elsewhere there is nothing to add.
@MainActor final class PencilApproach: NSObject {
    let recognizer = UIHoverGestureRecognizer()
    private var samples: [(point: CGPoint, time: TimeInterval)] = []

    override init() {
        super.init()
        recognizer.addTarget(self, action: #selector(hovered(_:)))
    }

    /// The hovering Pencil's velocity over the 60 ms before `time`, in window points per second.
    func velocity(before time: TimeInterval) -> CGVector? {
        let window = samples.filter { $0.time <= time + 0.002 && time - $0.time <= 0.06 }
        guard let first = window.first, let last = window.last, last.time - first.time >= 0.008,
              time - last.time <= 0.03 else { return nil }
        let span = CGFloat(last.time - first.time)
        return CGVector(dx: (last.point.x - first.point.x) / span, dy: (last.point.y - first.point.y) / span)
    }

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            // A pointer hovers at no height; a Pencil above the glass does.
            guard recognizer.zOffset > 0 else { return }
            samples.append((recognizer.location(in: nil), CACurrentMediaTime()))
            if samples.count > 24 { samples.removeFirst(samples.count - 24) }
        default:
            break
        }
    }
}
