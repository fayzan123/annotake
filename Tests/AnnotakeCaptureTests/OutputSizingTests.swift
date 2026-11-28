import CoreGraphics
import AnnotakeCapture
import Testing

struct OutputSizingTests {
    func fit(_ width: Double, _ height: Double, longEdge: Int = 1920, stripRatio: Double = 0.115) -> OutputSize {
        OutputSizing.fit(sourcePixels: CGSize(width: width, height: height), longEdge: longEdge, stripRatio: stripRatio)
    }

    @Test func retinaDisplay() {
        #expect(fit(3024, 1964) == OutputSize(width: 1920, height: 1246))
    }

    @Test func ultrawideAtOneX() {
        #expect(fit(2560, 1080) == OutputSize(width: 1920, height: 810))
    }

    @Test func compact() {
        #expect(fit(3024, 1964, longEdge: 1568) == OutputSize(width: 1568, height: 1018))
    }

    @Test func portraitWindowReservesStrip() {
        #expect(fit(1800, 2800, stripRatio: 0.1) == OutputSize(width: 1208, height: 1878))
        #expect(fit(1800, 2800, stripRatio: 0) == OutputSize(width: 1234, height: 1920))
    }

    @Test func neverUpscales() {
        #expect(fit(600, 400) == OutputSize(width: 600, height: 400))
    }

    @Test func roundsDownToEven() {
        #expect(fit(801, 601) == OutputSize(width: 800, height: 600))
    }

    // MARK: - A minimum strip (area design §4.5)

    func fit(_ width: Double, _ height: Double, minimumStrip: Int) -> OutputSize {
        OutputSizing.fit(sourcePixels: CGSize(width: width, height: height), longEdge: 1920, stripRatio: 0.115,
                         minimumStrip: minimumStrip)
    }

    /// A narrow frame's floored strip is taller than 11.5% of its width: 112 px under a 568 px frame.
    @Test func minimumStripKeepsATallNarrowAreaWithinTheLimit() {
        let floored = fit(600, 1990, minimumStrip: 112)
        #expect(floored == OutputSize(width: 568, height: 1888))
        #expect(floored.height + 112 <= OutputSizing.maxSide)
        // Without it the frame would be sized for a 69 px strip, and a 112 px one would pass 2000.
        let unfloored = fit(600, 1990)
        #expect(unfloored == OutputSize(width: 578, height: 1920))
        #expect(unfloored.height + 112 > OutputSizing.maxSide)
    }

    @Test func withoutAMinimumStripNothingChanges() {
        let sources: [(Double, Double)] = [(3024, 1964), (2560, 1080), (1800, 2800), (600, 400), (801, 601),
                                           (600, 1990), (5120, 1440), (400, 3000)]
        for (width, height) in sources {
            for ratio in [0.0, 0.1, 0.115] {
                for longEdge in [1568, 1920] {
                    let size = CGSize(width: width, height: height)
                    #expect(OutputSizing.fit(sourcePixels: size, longEdge: longEdge, stripRatio: ratio, minimumStrip: 0)
                        == OutputSizing.fit(sourcePixels: size, longEdge: longEdge, stripRatio: ratio))
                }
            }
        }
    }

    /// The minimum only binds where the ratio's strip is the smaller one.
    @Test func aWideFrameIsSizedByTheRatio() {
        #expect(fit(3024, 1964, minimumStrip: 112) == fit(3024, 1964))
        #expect(fit(1800, 2800, minimumStrip: 112) == fit(1800, 2800))
    }

    @Test func aSmallSourceIsNeverEnlarged() {
        #expect(fit(800, 400, minimumStrip: 112) == OutputSize(width: 800, height: 400))
        #expect(fit(400, 200, minimumStrip: 112) == OutputSize(width: 400, height: 200))
    }

    /// Whatever the source, the frame and the taller of the two strips fit within 2000 px.
    @Test func theFrameAndItsStripAlwaysFit() {
        for width in stride(from: 400.0, through: 4000, by: 150) {
            for height in stride(from: 200.0, through: 4000, by: 130) {
                let size = fit(width, height, minimumStrip: 112)
                let strip = max(Int((0.115 * Double(size.width)).rounded(.up)), 112)
                #expect(size.width <= 2000 && size.height + strip <= 2000, "\(width) × \(height) → \(size)")
            }
        }
    }
}
