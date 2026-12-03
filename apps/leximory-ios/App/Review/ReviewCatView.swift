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

struct ReviewMovingCat: View {
    let driver: ReviewCatDriver
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: driver.journey == nil)) { timeline in
            let sample = driver.sample(at: timeline.date)
            ZStack(alignment: .topLeading) {
                if let journey = driver.journey { dust(journey, at: timeline.date) }
                if let frame = ReviewArtwork.whiteFrames[sample.frame] {
                    Image(uiImage: frame).resizable().scaledToFit()
                        .frame(width: ReviewCatRun.width, height: ReviewCatRun.height)
                        .rotationEffect(.degrees(sample.angle))
                        .scaleEffect(x: sample.facingLeft ? -1 : 1, y: 1)
                        .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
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
                do { try await Task.sleep(for: .seconds(journey.motion.duration)) } catch { return }
                driver.finish(journey.id)
            }
    }
    private func dust(_ journey: ReviewCatDriver.Journey, at date: Date) -> some View {
        Canvas { context, _ in
            let elapsed = date.timeIntervalSince(journey.started)
            let last = Int(elapsed / 0.08)
            let first = max(3, Int(max(0, elapsed - 0.4) / 0.08))
            guard first <= last else { return }
            context.addFilter(.blur(radius: 1))
            let dx = journey.motion.end.x - journey.motion.start.x
            let dy = journey.motion.end.y - journey.motion.start.y
            for event in first...last {
                let born = Double(event) * 0.08
                let sample = journey.motion.sample(at: born)
                guard sample.phase == .accelerating || sample.phase == .running else { continue }
                let age = elapsed - born, life = 1 - age / 0.4
                guard life > 0 else { continue }
                let offsetX = -ReviewCatRun.width * 0.2, offsetY = ReviewCatRun.height * 0.3
                let offset = CGPoint(x: offsetX, y: offsetY).applying(sample.spriteTransform)
                let x = sample.position.x + offset.x
                let y = sample.position.y + offset.y
                for particle in 0..<8 {
                    var rng = DustRandom(seed: UInt32(event * 8 + particle + 1))
                    let direction = atan2(-dy, -dx) + (rng.next() - 0.5) * .pi / 4
                    let speed = 60 * (0.5 + rng.next() * 0.5)
                    let center = CGPoint(x: x + (rng.next() - 0.5) * 10 + cos(direction) * speed * age,
                                         y: y + (rng.next() - 0.5) * 5 + (sin(direction) * speed - 20) * age)
                    let radius = 7 * (0.6 + rng.next() * 0.8) * (0.3 + 0.7 * life) / 2
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.opacity = 0.5 * (0.6 + rng.next() * 0.4) * life
                    context.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [Color(red: 0.7, green: 0.63, blue: 0.47), .clear]), center: center, startRadius: 0, endRadius: radius))
                }
            }
        }
    }
    private struct DustRandom {
        var seed: UInt32
        mutating func next() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed) / 4_294_967_296 }
    }
}
