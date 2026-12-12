import SwiftUI
import Testing
@testable import Leximory

@MainActor struct ReviewMeadowTests {
    @Test func portraitUsesClockwiseCropAndScrollOffset() {
        let field = ReviewMeadow.Field(frame: CGRect(x: 0, y: -40, width: 360, height: 720), animated: false)
        let bounds = CGRect(x: 30, y: 90, width: 210, height: 210)
        let point = CGPoint(x: 480, y: 381).applying(field.transform(in: bounds))
        #expect(abs(point.x - 39) < 0.001)
        #expect(abs(point.y - 350) < 0.001)
        #expect(ReviewMeadow.Field.coverage(rootY: 150, pawY: 120) == 1)
        #expect(ReviewMeadow.Field.coverage(rootY: 150, pawY: 150) == 0.5)
        #expect(ReviewMeadow.Field.coverage(rootY: 150, pawY: 175) == 0)
    }

    @Test(arguments: [false, true])
    func catPassesUnderTallGrassAndInFrontOfLowClover(dark: Bool) throws {
        let frame = try #require(ReviewArtwork.whiteFrames[4])
        func render(x: CGFloat, y: CGFloat, portrait: Bool, depth: Bool) throws -> UIImage {
            let viewport = CGRect(x: 0, y: 0, width: portrait ? 540 : 720, height: portrait ? 720 : 540)
            let scene = ZStack {
                ReviewMeadow(animated: false)
                ReviewCatSprite(frame: frame, lift: 0, height: 100).position(x: x, y: y)
            }
            .frame(width: viewport.width, height: viewport.height)
            .coordinateSpace(name: "review-viewport")
            .environment(\.reviewField, ReviewMeadow.Field(frame: depth ? viewport : .zero, animated: false))
            .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: scene)
            renderer.scale = 2
            return try #require(renderer.uiImage)
        }
        // In portrait the first seed head is below its root, well past the clover fade.
        let underGrass = try render(x: 381, y: 180, portrait: true, depth: true)
        Attachment.record(try #require(underGrass.pngData()), named: "meadow-\(dark ? "night" : "day").png")
        #expect(underGrass.pngData() != (try render(x: 381, y: 180, portrait: true, depth: false)).pngData())
        // Sample the clover alone. A tall seed head also falls within the sprite canvas.
        func cloverPixels(catY: CGFloat, depth: Bool) throws -> Data {
            let scene = try render(x: 572, y: catY, portrait: false, depth: depth)
            let crop = try #require(scene.cgImage?.cropping(to: CGRect(x: 1090, y: 840, width: 100, height: 95)))
            return try #require(UIImage(cgImage: crop).pngData())
        }
        let behind = try cloverPixels(catY: 438, depth: true)
        let inFront = try cloverPixels(catY: 466, depth: true)
        #expect(behind != (try cloverPixels(catY: 438, depth: false)))
        #expect(inFront == (try cloverPixels(catY: 466, depth: false)))
    }
}
