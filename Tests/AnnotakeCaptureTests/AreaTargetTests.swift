import CoreGraphics
import AnnotakeCapture
import AnnotakeCore
import Testing

/// An area of one display, as the capture needs it (area design §5).
struct AreaTargetTests {
    static let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)
    static let builtInPixels = CGSize(width: 3024, height: 1964)
    /// An ultrawide at 1×, left of the main display and a little above it.
    static let left = CGRect(x: -2560, y: -200, width: 2560, height: 1080)
    static let leftPixels = CGSize(width: 2560, height: 1080)

    @Test func mainDisplayAtTwoX() throws {
        let area = CGRect(x: 100, y: 50, width: 620, height: 310)
        let target = try #require(AreaTarget(area: area, displayFrame: Self.builtIn,
                                             displayPixelSize: Self.builtInPixels))
        #expect(target.screenRect == area)
        #expect(target.sourceRect == area)
        #expect(target.sourcePixels == CGSize(width: 1240, height: 620))
    }

    /// The source rect is relative to its own display, whose global origin is negative here.
    @Test func displayLeftOfTheMainOneAtOneX() throws {
        let area = CGRect(x: -2000, y: 100, width: 800, height: 400)
        let target = try #require(AreaTarget(area: area, displayFrame: Self.left, displayPixelSize: Self.leftPixels))
        #expect(target.screenRect == area)
        #expect(target.sourceRect == CGRect(x: 560, y: 300, width: 800, height: 400))
        #expect(target.sourcePixels == CGSize(width: 800, height: 400))
    }

    @Test func displayAboveTheMainOne() throws {
        let above = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        let area = CGRect(x: 300, y: -900, width: 640, height: 480)
        let target = try #require(AreaTarget(area: area, displayFrame: above,
                                             displayPixelSize: CGSize(width: 1920, height: 1080)))
        #expect(target.screenRect == area)
        #expect(target.sourceRect == CGRect(x: 300, y: 180, width: 640, height: 480))
        #expect(target.sourcePixels == CGSize(width: 640, height: 480))
    }

    @Test func aRetinaDisplayWithANegativeOrigin() throws {
        let display = CGRect(x: -1512, y: 0, width: 1512, height: 982)
        let area = CGRect(x: -1000, y: 200, width: 500, height: 300)
        let target = try #require(AreaTarget(area: area, displayFrame: display, displayPixelSize: Self.builtInPixels))
        #expect(target.sourceRect == CGRect(x: 512, y: 200, width: 500, height: 300))
        #expect(target.sourcePixels == CGSize(width: 1000, height: 600))
    }

    @Test func anAreaPastTheEdgeIsClamped() throws {
        let overhanging = CGRect(x: 1400, y: 900, width: 400, height: 300)
        let target = try #require(AreaTarget(area: overhanging, displayFrame: Self.builtIn,
                                             displayPixelSize: Self.builtInPixels))
        #expect(target.screenRect == CGRect(x: 1400, y: 900, width: 112, height: 82))
        #expect(target.sourceRect == target.screenRect)
        #expect(target.sourcePixels == CGSize(width: 224, height: 164))

        let before = CGRect(x: -2700, y: -400, width: 400, height: 400)
        let clamped = try #require(AreaTarget(area: before, displayFrame: Self.left, displayPixelSize: Self.leftPixels))
        #expect(clamped.screenRect == CGRect(x: -2560, y: -200, width: 260, height: 200))
        #expect(clamped.sourceRect == CGRect(x: 0, y: 0, width: 260, height: 200))
    }

    @Test func fractionalInputSnapsToWholePoints() throws {
        let target = try #require(AreaTarget(area: CGRect(x: 10.4, y: 10.6, width: 100.2, height: 99.7),
                                             displayFrame: Self.builtIn, displayPixelSize: Self.builtInPixels))
        #expect(target.screenRect == CGRect(x: 10, y: 11, width: 101, height: 99))
        #expect(target.sourceRect == target.screenRect)
        #expect(target.sourcePixels == CGSize(width: 202, height: 198))
    }

    @Test func aRectWithNegativeSizeIsNormalised() throws {
        let target = try #require(AreaTarget(area: CGRect(x: 720, y: 360, width: -620, height: -310),
                                             displayFrame: Self.builtIn, displayPixelSize: Self.builtInPixels))
        #expect(target.screenRect == CGRect(x: 100, y: 50, width: 620, height: 310))
    }

    @Test func anAreaOffTheDisplayIsNil() {
        #expect(AreaTarget(area: CGRect(x: 2000, y: 100, width: 400, height: 300), displayFrame: Self.builtIn,
                           displayPixelSize: Self.builtInPixels) == nil)
        #expect(AreaTarget(area: CGRect(x: 100, y: 100, width: 400, height: 300), displayFrame: Self.left,
                           displayPixelSize: Self.leftPixels) == nil)
        // Touching the edge leaves nothing either, and neither does an empty rect or an empty display.
        #expect(AreaTarget(area: CGRect(x: 1512, y: 0, width: 400, height: 300), displayFrame: Self.builtIn,
                           displayPixelSize: Self.builtInPixels) == nil)
        #expect(AreaTarget(area: CGRect(x: 100, y: 100, width: 0.2, height: 300), displayFrame: Self.builtIn,
                           displayPixelSize: Self.builtInPixels) == nil)
        #expect(AreaTarget(area: CGRect(x: 0, y: 0, width: 100, height: 100), displayFrame: .zero,
                           displayPixelSize: .zero) == nil)
    }

    /// TargetMapping takes the area as it takes a screen or a window: a click maps to the area's own pixels, and
    /// one outside it maps to nothing.
    @Test func clicksMapIntoTheArea() throws {
        let target = try #require(AreaTarget(area: CGRect(x: -2000, y: 100, width: 800, height: 400),
                                             displayFrame: Self.left, displayPixelSize: Self.leftPixels))
        let mapping = TargetMapping(screenRect: target.screenRect, output: OutputSize(width: 800, height: 400))
        #expect(mapping.outputPoint(CGPoint(x: -1900, y: 150)) == PixelPoint(x: 100, y: 50))
        #expect(mapping.outputPoint(CGPoint(x: -2001, y: 150)) == nil)
        #expect(mapping.outputPoint(CGPoint(x: -1200, y: 150)) == nil)
        #expect(mapping.pixelsPerPoint == 1)

        let retina = try #require(AreaTarget(area: CGRect(x: 100, y: 50, width: 620, height: 310),
                                             displayFrame: Self.builtIn, displayPixelSize: Self.builtInPixels))
        let sharp = TargetMapping(screenRect: retina.screenRect, output: OutputSize(width: 1240, height: 620))
        #expect(sharp.outputPoint(CGPoint(x: 110, y: 60)) == PixelPoint(x: 20, y: 20))
        #expect(sharp.pixelsPerPoint == 2)
    }
}
