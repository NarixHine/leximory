import Testing
import UIKit
@testable import Leximory

/// Strokes as Apple Pencil reports them, 240 samples a second, read the way the trace recognizer
/// reads them.
@Suite struct PencilIntentTests {
    typealias Intent = PencilIntent

    struct Outcome {
        let verdict: Intent.Verdict
        /// How far the Pencil had moved from touch-down when the verdict came.
        let decidedAt: CGFloat
    }

    // MARK: Paths

    /// A straight stroke `degrees` from straight down (positive leans right), bowed by a wrist's arc.
    static func line(degrees: Double, length: CGFloat = 120, arc radius: CGFloat? = 700, up: Bool = false) -> [CGPoint] {
        let angle = degrees * .pi / 180
        var heading = CGVector(dx: sin(angle), dy: cos(angle) * (up ? -1 : 1))
        var point = CGPoint(x: 400, y: 500)
        var points = [point]
        for _ in 0..<Int(length * 4) {
            point = CGPoint(x: point.x + heading.dx * 0.25, y: point.y + heading.dy * 0.25)
            points.append(point)
            if let radius {
                let turn = 0.25 / radius
                heading = CGVector(dx: heading.dx * cos(turn) - heading.dy * sin(turn), dy: heading.dx * sin(turn) + heading.dy * cos(turn))
            }
        }
        return points
    }

    /// One and a quarter turns of a loop round a word, set off at `degrees` round it.
    static func loop(rx: CGFloat, ry: CGFloat, from degrees: Double, clockwise: Bool) -> [CGPoint] {
        (0...600).map { step in
            let angle = degrees * .pi / 180 + (clockwise ? 1 : -1) * Double(step) / 480 * 2 * .pi
            return CGPoint(x: 400 + rx * cos(angle), y: 500 + ry * sin(angle))
        }
    }

    static func straight(from start: CGPoint, dx: CGFloat, dy: CGFloat) -> [CGPoint] {
        (0...200).map { CGPoint(x: start.x + dx * CGFloat($0) / 200, y: start.y + dy * CGFloat($0) / 200) }
    }

    // MARK: Drawing

    /// Draws `path` at `speed`, landing already moving or setting off from rest, as a real Pencil
    /// reports it: the nib slips `slip` points sideways as it lands, the hand trembles 0.25 pt
    /// (0.05 mm) across the stroke at 10 Hz, and every sample is off by up to 0.15 pt.
    static func draw(_ path: [CGPoint], speed: CGFloat, fromRest: Bool, context: Intent.Context = .init(),
                     approach: CGVector? = nil, lift: CGFloat? = nil, slip: CGFloat = 1.5) -> Outcome {
        var lengths: [CGFloat] = [0]
        for (a, b) in zip(path, path.dropFirst()) { lengths.append(lengths[lengths.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
        func point(at distance: CGFloat) -> CGPoint {
            guard let index = lengths.firstIndex(where: { $0 >= distance }), index > 0 else { return path[0] }
            let a = path[index - 1], b = path[index]
            let t = (distance - lengths[index - 1]) / max(lengths[index] - lengths[index - 1], .ulpOfOne)
            let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
            let length = max(hypot(b.x - a.x, b.y - a.y), .ulpOfOne)
            let wobble = 0.25 * sin(distance / max(speed / 10, 15) * 2 * .pi) + slip * max(0, 1 - distance / 3)
            return CGPoint(x: x - (b.y - a.y) / length * wobble, y: y + (b.x - a.x) / length * wobble)
        }
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func noise() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return (CGFloat(seed >> 40) / CGFloat(1 << 24) - 0.5) * 0.3
        }
        var intent = Intent(context: context, approach: approach)
        let start: TimeInterval = 1000
        intent.add(point(at: 0), at: start)
        var travelled: CGFloat = 0, time: TimeInterval = 0
        let end = min(lift ?? lengths[lengths.count - 1], lengths[lengths.count - 1])
        while travelled < end {
            time += 1.0 / 240
            // From rest, the Pencil takes 80 ms to reach its speed.
            let velocity = fromRest ? speed * min(1, CGFloat(time) / 0.08) : speed
            travelled = min(end, travelled + velocity / 240)
            let sample = point(at: travelled)
            let verdict = intent.add(CGPoint(x: sample.x + noise(), y: sample.y + noise()), at: start + time)
            if verdict != .undecided { return Outcome(verdict: verdict, decidedAt: intent.reading?.distance ?? 0) }
        }
        return Outcome(verdict: intent.settle(), decidedAt: intent.reading?.distance ?? 0)
    }

    static let tilts: [Double] = [-22, -12, 0, 12, 22]

    // MARK: Scrolling

    @Test(arguments: [false, true])
    func flicksScrollAtOnce(up: Bool) {
        for tilt in Self.tilts {
            let outcome = Self.draw(Self.line(degrees: tilt, up: up), speed: 700, fromRest: false)
            #expect(outcome.verdict == .navigate, "tilt \(tilt)")
            #expect(outcome.decidedAt <= 12 + 700 / 240, "tilt \(tilt): \(outcome.decidedAt)")
        }
    }

    @Test(arguments: [false, true])
    func carefulDragsScrollSoon(up: Bool) {
        for tilt in Self.tilts {
            for speed: CGFloat in [120, 250, 500] {
                let outcome = Self.draw(Self.line(degrees: tilt, up: up), speed: speed, fromRest: true)
                #expect(outcome.verdict == .navigate, "tilt \(tilt), \(speed) pt/s")
                // A very slow drag rocks with the hand's tremor as much as a wide loop turns, so it
                // runs a few points more; the page still moves by everything it was dragged.
                #expect(outcome.decidedAt <= (speed < 200 ? 20 : 16 + speed / 240), "tilt \(tilt), \(speed) pt/s: \(outcome.decidedAt)")
            }
        }
    }

    @Test func aHoveringPencilThatSwoopsInScrollsAtOnce() {
        // Landing gently, but it came down already sweeping down the page.
        let swooped = Self.draw(Self.line(degrees: 5), speed: 300, fromRest: true, approach: CGVector(dx: 20, dy: 520))
        #expect(swooped.verdict == .navigate)
        #expect(swooped.decidedAt <= 16 + 300 / 240)
    }

    @Test func aSloppyLandingStillScrolls() {
        // The nib slips up to 3 pt sideways, either way, before the drag sets off.
        for slip: CGFloat in [-3, -2, 2, 3] {
            for tilt in [-15.0, 0, 15] {
                for (speed, fromRest) in [(CGFloat(150), true), (700, false)] {
                    let outcome = Self.draw(Self.line(degrees: tilt), speed: speed, fromRest: fromRest, slip: slip)
                    #expect(outcome.verdict == .navigate, "slip \(slip), tilt \(tilt), \(speed) pt/s")
                    #expect(outcome.decidedAt <= 22)
                }
            }
        }
    }

    // MARK: Tracing

    @Test(arguments: [false, true])
    func loopsNeverScroll(clockwise: Bool) {
        // Round a word, a phrase and a character, set off from every side, quickly or with care.
        let shapes: [(CGFloat, CGFloat)] = [(30, 14), (50, 18), (80, 20), (18, 18), (24, 22)]
        for (rx, ry) in shapes {
            for start in stride(from: 0.0, to: 360, by: 15) {
                for (speed, fromRest) in [(CGFloat(220), true), (500, true), (700, false)] {
                    let outcome = Self.draw(Self.loop(rx: rx, ry: ry, from: start, clockwise: clockwise), speed: speed, fromRest: fromRest)
                    #expect(outcome.verdict == .trace, "\(rx)×\(ry) from \(start)°, \(speed) pt/s, from rest \(fromRest)")
                }
            }
        }
    }

    @Test func linesAlongTheTextTrace() {
        // Underlines and strikes, slow or quick, wherever the page only scrolls down.
        for tilt in [-8.0, 0, 8] {
            for (speed, fromRest) in [(CGFloat(150), true), (400, true), (900, false)] {
                let rightward = Self.draw(Self.line(degrees: 90 + tilt, arc: nil), speed: speed, fromRest: fromRest)
                #expect(rightward.verdict == .trace)
                #expect(rightward.decidedAt <= 8 + speed / 240, "\(speed) pt/s: \(rightward.decidedAt)")
            }
        }
    }

    @Test func onlyNearlyFlatStrokesTrace() {
        // Scrolls slant freely; traces lie nearly flat along the lines.
        for slant in [0.0, 20, 35] {
            for sign in [1.0, -1] {
                for (speed, fromRest) in [(CGFloat(200), true), (700, false)] {
                    let scroll = Self.draw(Self.line(degrees: slant * sign, up: sign < 0), speed: speed, fromRest: fromRest)
                    #expect(scroll.verdict == .navigate, "\(slant * sign)°, \(speed) pt/s")
                }
            }
        }
        for tilt in [55.0, 65, 80, 100, 115, 125, -55, -125] {
            #expect(Self.draw(Self.line(degrees: tilt, arc: nil), speed: 300, fromRest: true).verdict == .trace, "\(tilt)°")
        }
    }

    @Test func shortStrokesAreReadAsTheyLift() {
        // A Pencil tap, and a stroke under a short word lifted before 10 pt.
        #expect(Self.draw(Self.line(degrees: 90, arc: nil), speed: 150, fromRest: true, lift: 2).verdict == .undecided)
        #expect(Self.draw(Self.line(degrees: 90, arc: nil), speed: 150, fromRest: true, lift: 7).verdict == .trace)
        // A short downward nudge asks for nothing to be looked up.
        #expect(Self.draw(Self.line(degrees: 0), speed: 150, fromRest: true, lift: 7).verdict == .navigate)
    }

    // MARK: Surfaces

    @Test func horizontalBooksTurnOnAFlickAndUnderlineWithCare() {
        let book = Intent.Context(across: CGVector(dx: 0, dy: 1), movesVertically: false, movesHorizontally: true)
        for direction in [90.0, -90] {
            let flick = Self.draw(Self.line(degrees: direction, arc: 900), speed: 800, fromRest: false, context: book)
            #expect(flick.verdict == .navigate)
            #expect(flick.decidedAt <= 9 + 800 / 240)
            #expect(Self.draw(Self.line(degrees: direction, arc: nil), speed: 220, fromRest: true, context: book).verdict == .trace)
        }
        // Down the page is no way the book moves.
        #expect(Self.draw(Self.line(degrees: 0), speed: 700, fromRest: false, context: book).verdict == .trace)
    }

    @Test func verticalBooksTurnAcrossTheirColumnsAndTraceDownThem() {
        let book = Intent.Context(across: CGVector(dx: 1, dy: 0), movesVertically: false, movesHorizontally: true)
        for direction in [90.0, -90] {
            #expect(Self.draw(Self.line(degrees: direction), speed: 250, fromRest: true, context: book).verdict == .navigate)
        }
        #expect(Self.draw(Self.line(degrees: 0, arc: nil), speed: 250, fromRest: true, context: book).verdict == .trace)
        for start in stride(from: 0.0, to: 360, by: 30) {
            #expect(Self.draw(Self.loop(rx: 14, ry: 40, from: start, clockwise: true), speed: 400, fromRest: false, context: book).verdict == .trace)
        }
    }

    @Test func aZoomedPageScrollsDownAndTracesAlong() {
        let zoomed = Intent.Context(movesVertically: true, movesHorizontally: true)
        #expect(Self.draw(Self.line(degrees: 0), speed: 250, fromRest: true, context: zoomed).verdict == .navigate)
        #expect(Self.draw(Self.line(degrees: 90, arc: nil), speed: 250, fromRest: true, context: zoomed).verdict == .trace)
        // Flung sideways, it pans.
        #expect(Self.draw(Self.line(degrees: 90, arc: 900), speed: 900, fromRest: false, context: zoomed).verdict == .navigate)
    }

    @Test func holdingStillStaysStill() {
        var intent = Intent()
        intent.add(CGPoint(x: 10, y: 10), at: 0)
        intent.add(CGPoint(x: 11, y: 10.5), at: 0.3)
        intent.add(CGPoint(x: 10.5, y: 11), at: 0.6)
        #expect(intent.verdict == .undecided)
        #expect(intent.isStill)
    }
}
