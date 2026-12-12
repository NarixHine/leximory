import SwiftUI
import LeximoryCore

@MainActor @Observable final class ReviewCatDriver {
    struct Journey {
        let id = UUID()
        let motion: ReviewCatRun
        let started = Date()
    }
    private(set) var journey: Journey?
    private var position = CGPoint.zero
    private var size = CGSize.zero
    private var movementBounds = CGRect.zero
    private var angle = 0.0
    private var facingLeft = false

    func resize(_ newSize: CGSize, lawn: CGRect) {
        let bounds = ReviewCatRun.movementBounds(in: lawn)
        guard (newSize != size || bounds != movementBounds), newSize.width > 0, newSize.height > 0 else { return }
        movementBounds = bounds
        let current = sample(at: Date())
        position = size == .zero ? CGPoint(x: newSize.width / 2, y: newSize.height / 2)
            : CGPoint(x: current.position.x / size.width * newSize.width, y: current.position.y / size.height * newSize.height)
        position = constrained(position)
        angle = current.angle; facingLeft = current.facingLeft
        size = newSize; journey = nil
    }
    func move(to target: CGPoint, reduceMotion: Bool) {
        let current = sample(at: Date())
        position = current.position; angle = current.angle; facingLeft = current.facingLeft
        let target = constrained(target)
        let motion = ReviewCatRun(from: position, to: target, previousAngle: angle)
        if reduceMotion {
            position = target
            if motion.duration > 0 { angle = motion.angle; facingLeft = motion.facingLeft }
            journey = nil; return
        }
        journey = motion.duration == 0 ? nil : Journey(motion: motion)
    }
    private func constrained(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(movementBounds.maxX, max(movementBounds.minX, point.x)),
                y: min(movementBounds.maxY, max(movementBounds.minY, point.y)))
    }
    func finish(_ id: UUID) {
        guard let journey, journey.id == id else { return }
        position = journey.motion.end; angle = journey.motion.angle; facingLeft = journey.motion.facingLeft
        self.journey = nil
    }
    func stop() {
        guard journey != nil else { return }
        let current = sample(at: Date())
        position = current.position; angle = current.angle; facingLeft = current.facingLeft; journey = nil
    }
    func sample(at date: Date) -> ReviewCatRun.Sample {
        if let journey { return journey.motion.sample(at: date.timeIntervalSince(journey.started)) }
        return .resting(at: position, angle: angle, facingLeft: facingLeft)
    }
}

struct ReviewCatSprite: View {
    let frame: UIImage
    let lift: Double
    let height: CGFloat
    var angle = 0.0
    var facingLeft = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let shadow = dark ? Color.black : Color(red: 0.12, green: 0.25, blue: 0.13)
        let light = dark ? Color(red: 0.75, green: 0.86, blue: 1) : Color(red: 1, green: 0.94, blue: 0.72)
        let sprite = Image(uiImage: frame).resizable().scaledToFit()
        let width = height * ReviewCatRun.width / ReviewCatRun.height
        let reflection: CGFloat = facingLeft ? -1 : 1
        ZStack {
            Ellipse()
                .fill(shadow.opacity((dark ? 0.48 : 0.26) * (1 - 0.52 * lift)))
                .frame(width: height * (0.79 + 0.15 * lift), height: height * 0.145)
                .blur(radius: height * (0.046 + lift * 0.03))
                .offset(x: height * 0.06, y: height * 0.27)
            sprite
                .overlay {
                    LinearGradient(colors: [light.opacity(0.32), .clear, shadow.opacity(0.24)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .mask(sprite)
                }
                .colorMultiply(dark ? light : .white)
                .shadow(color: shadow.opacity(0.28 - 0.17 * lift), radius: 1.6 + lift * 3, x: 1, y: 2 + lift * 3)
                .offset(y: -height * 0.045 * lift)
        }
        .frame(width: width, height: height)
        .rotationEffect(.degrees(angle))
        .scaleEffect(x: reflection, y: 1)
        .overlay {
            let diameter = hypot(width, height)
            ReviewMeadow.Foreground(pawOffset: height * 0.24 * cos(angle * .pi / 180))
                .frame(width: diameter, height: diameter)
                .mask {
                    sprite.frame(width: width, height: height)
                        .offset(y: -height * 0.045 * lift)
                        .rotationEffect(.degrees(angle))
                        .scaleEffect(x: reflection, y: 1)
                }
                .allowsHitTesting(false)
        }
    }
}

struct ReviewMovingCat: View {
    let driver: ReviewCatDriver
    @Environment(\.colorScheme) private var scheme
    private static let settlingTime = 0.34

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: driver.journey == nil)) { timeline in
            let sample = driver.sample(at: timeline.date)
            let journey = driver.journey
            let elapsed = journey.map { timeline.date.timeIntervalSince($0.started) } ?? 0
            ZStack(alignment: .topLeading) {
                if let journey { clippings(journey.motion, elapsed: elapsed) }
                if let frame = ReviewArtwork.whiteFrames[sample.frame] {
                    ReviewCatSprite(frame: frame, lift: journey?.motion.lift(at: elapsed) ?? 0, height: ReviewCatRun.height,
                                    angle: sample.angle, facingLeft: sample.facingLeft)
                        .position(sample.position)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .transaction {
            $0.animation = nil
            $0.disablesAnimations = true
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: driver.journey?.id) {
            guard let journey = driver.journey else { return }
            let end = journey.motion.duration - ReviewCatRun.landingDuration + Self.settlingTime
            do { try await Task.sleep(for: .seconds(end)) } catch { return }
            driver.finish(journey.id)
        }
    }

    private func clippings(_ run: ReviewCatRun, elapsed: Double) -> some View {
        let dark = scheme == .dark
        return Canvas { context, _ in
            let time = elapsed - ReviewCatRun.turnDuration
            guard time >= min(run.travelDuration, ReviewCatRun.firstContact) else { return }
            let stride = ReviewCatRun.strideDuration
            let last = Int((time - ReviewCatRun.firstContact) / stride)
            for event in max(0, last - 1)...last {
                let born = ReviewCatRun.firstContact + Double(event) * stride
                guard born < run.travelDuration - 0.10 else { continue }
                scatter(in: context, sample: run.sample(at: ReviewCatRun.turnDuration + born),
                        age: time - born, event: event, dark: dark)
            }
            if time >= run.travelDuration {
                scatter(in: context, sample: run.sample(at: run.duration - 0.01),
                        age: time - run.travelDuration, event: Int(run.travelDuration / stride) + 20, dark: dark)
            }
        }
    }

    private func scatter(in context: GraphicsContext, sample: ReviewCatRun.Sample, age: Double, event: Int, dark: Bool) {
        guard age >= 0, age < Self.settlingTime else { return }
        let landing = sample.phase == .landing
        let paw = CGPoint(x: landing ? 24 : -21, y: 24).applying(sample.spriteTransform)
        let grass = dark ? Color(red: 0.45, green: 0.68, blue: 0.57) : Color(red: 0.37, green: 0.57, blue: 0.18)
        let seed = dark ? Color(red: 0.79, green: 0.9, blue: 0.92) : Color(red: 1, green: 0.96, blue: 0.75)
        var rng = DustRandom(seed: UInt32(event + 1) &* 2_654_435_761)
        for index in 0..<6 {
            let t = age / (Self.settlingTime * (0.7 + 0.3 * rng.next()))
            let speed = (landing ? 0.55 : 1) * (12 + 22 * rng.next())
            let x = (rng.next() - 0.5) * 14 + (landing && index.isMultiple(of: 2) ? 1 : -1) * speed * t
            let y = (rng.next() - 0.5) * 12 * t - (22 + 36 * rng.next()) * t * (1 - t)
            let flight = CGPoint(x: x, y: y).applying(sample.spriteTransform)
            var particle = context
            particle.translateBy(x: sample.position.x + paw.x + flight.x, y: sample.position.y + paw.y + flight.y)
            particle.rotate(by: .radians(rng.next() * .pi + t * 5))
            particle.opacity = max(0, 1 - t * t) * 0.78
            let blade = index.isMultiple(of: 2)
            let length: CGFloat = blade ? 5 : 2.4
            particle.fill(Path(ellipseIn: CGRect(x: -length / 2, y: -0.85, width: length, height: 1.7)),
                          with: .color(blade ? grass : seed))
        }
    }
    private struct DustRandom {
        var seed: UInt32
        mutating func next() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed) / 4_294_967_296 }
    }
}
