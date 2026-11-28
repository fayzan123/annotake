@testable import AnnotakeApp
import AnnotakeCapture
import AnnotakeExport
import CoreGraphics
import Testing

/// The chooser's arithmetic (area design §4.2, §4.5): a drag to the area, and the area to the frames it gives.
struct AreaSelectionTests {
    /// The built-in display at 2×, with the default settings.
    static let retina = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2,
                                      settings: Settings())
    /// An ultrawide at 1×, left of the main display.
    static let ultrawide = AreaSelection(screenFrame: CGRect(x: -2560, y: -200, width: 2560, height: 1080), scale: 1,
                                         settings: Settings())

    @Test func aDragFromBottomRightToTopLeftIsNormalised() {
        let area = Self.retina.area(from: CGPoint(x: 720, y: 400), to: CGPoint(x: 100, y: 90))
        #expect(area == CGRect(x: 100, y: 90, width: 620, height: 310))
        #expect(area == Self.retina.area(from: CGPoint(x: 100, y: 90), to: CGPoint(x: 720, y: 400)))
        #expect(area == Self.retina.area(from: CGPoint(x: 100, y: 400), to: CGPoint(x: 720, y: 90)))
        #expect(area == Self.retina.area(from: CGPoint(x: 720, y: 90), to: CGPoint(x: 100, y: 400)))
    }

    @Test func aDragPastTheEdgeIsClampedToTheScreen() {
        #expect(Self.retina.area(from: CGPoint(x: 100, y: 90), to: CGPoint(x: 5000, y: 5000))
            == CGRect(x: 100, y: 90, width: 1412, height: 892))
        #expect(Self.retina.area(from: CGPoint(x: 700, y: 400), to: CGPoint(x: -300, y: -50))
            == CGRect(x: 0, y: 0, width: 700, height: 400))
        // On a screen whose origin is negative, the clamp is to that screen.
        #expect(Self.ultrawide.area(from: CGPoint(x: -2000, y: 100), to: CGPoint(x: 400, y: 2000))
            == CGRect(x: -2000, y: 100, width: 2000, height: 780))
        #expect(Self.ultrawide.area(from: CGPoint(x: -2000, y: 100), to: CGPoint(x: -4000, y: -900))
            == CGRect(x: -2560, y: -200, width: 560, height: 300))
    }

    @Test func theAreaIsInWholePoints() {
        #expect(Self.retina.area(from: CGPoint(x: 100.5, y: 90.25), to: CGPoint(x: 720.5, y: 400.4))
            == CGRect(x: 101, y: 90, width: 620, height: 310))
    }

    /// At 1× an odd side would be resampled into an even frame, softening the text, so the side gives up a point.
    @Test func atOneXTheAreasSidesAreEven() {
        #expect(Self.ultrawide.area(from: CGPoint(x: -2000, y: 100), to: CGPoint(x: -1199, y: 501))
            == CGRect(x: -2000, y: 100, width: 800, height: 400))
        #expect(Self.ultrawide.area(from: CGPoint(x: -2000, y: 100), to: CGPoint(x: -1200, y: 500))
            == CGRect(x: -2000, y: 100, width: 800, height: 400))
        // At 2× every whole point is two pixels already.
        #expect(Self.retina.area(from: CGPoint(x: 100, y: 90), to: CGPoint(x: 721, y: 401))
            == CGRect(x: 100, y: 90, width: 621, height: 311))
    }

    @Test func theFrameSizeIsWhatTheRecordingProduces() {
        #expect(Self.retina.frameSize(for: CGRect(x: 100, y: 90, width: 1240, height: 620))
            == OutputSize(width: 1920, height: 960))
        #expect(Self.retina.frameSize(for: CGRect(x: 100, y: 90, width: 620, height: 310))
            == OutputSize(width: 1240, height: 620))
        #expect(Self.ultrawide.frameSize(for: CGRect(x: -2000, y: 100, width: 800, height: 400))
            == OutputSize(width: 800, height: 400))
        // The whole screen is the size a screen recording gives.
        #expect(Self.retina.frameSize(for: CGRect(x: 0, y: 0, width: 1512, height: 982))
            == OutputSize(width: 1920, height: 1246))
    }

    @Test func theFrameSizeFollowsTheSettings() {
        var settings = Settings()
        settings.compactFrames = true
        let compact = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2,
                                    settings: settings)
        #expect(compact.frameSize(for: CGRect(x: 100, y: 90, width: 1240, height: 620))
            == OutputSize(width: 1568, height: 784))
        // The same call the recording makes.
        let pixels = CGSize(width: 2480, height: 1240)
        #expect(compact.frameSize(for: CGRect(x: 100, y: 90, width: 1240, height: 620))
            == RecordingPipeline.outputSize(sourcePixels: pixels, settings: settings, floors: true))
    }

    /// A tall, narrow area with the caption strip on: the frame leaves room for the floored strip, 112 px, which is
    /// taller than the 11.5% of the width a screen recording reserves.
    @Test func aTallNarrowAreaLeavesRoomForItsFlooredStrip() {
        let portrait = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 1080, height: 1920), scale: 2,
                                     settings: Settings())
        let frame = portrait.frameSize(for: CGRect(x: 100, y: 0, width: 300, height: 1000))
        #expect(frame == OutputSize(width: 566, height: 1888))
        #expect(CropRules.stripReserve(forWidth: frame.width) == 112)
        #expect(frame.height + CropRules.stripReserve(forWidth: frame.width) <= CropRules.maxSide)

        // With the strip off there is nothing to leave room for.
        var settings = Settings()
        settings.captionStrip = false
        let bare = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 1080, height: 1920), scale: 2,
                                 settings: settings)
        #expect(bare.frameSize(for: CGRect(x: 100, y: 0, width: 300, height: 1000)) == OutputSize(width: 576, height: 1920))
    }

    /// Whatever is dragged, the frame and its tallest floored strip fit within 2000 px on both sides.
    @Test func everyAreaFitsWithItsStrip() {
        let tall = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 2160, height: 3840), scale: 1,
                                 settings: Settings())
        for width in stride(from: 200.0, through: 2160, by: 140) {
            for height in stride(from: 100.0, through: 3840, by: 170) {
                for selection in [tall, Self.retina] {
                    let frame = selection.frameSize(for: CGRect(x: 0, y: 0, width: width, height: height))
                    #expect(frame.width <= 2000, "\(width) × \(height)")
                    #expect(frame.height + CropRules.stripReserve(forWidth: frame.width) <= 2000,
                            "\(width) × \(height) → \(frame)")
                }
            }
        }
    }

    /// The crop's minimum: frames of at least 400 × 200 px.
    @Test func aSlipIsNotLargeEnough() {
        let oneX = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1080), scale: 1,
                                 settings: Settings())
        #expect(!Self.retina.isLargeEnough(CGRect(x: 100, y: 90, width: 150, height: 80)))
        #expect(!oneX.isLargeEnough(CGRect(x: 100, y: 90, width: 300, height: 150)))
        #expect(Self.retina.isLargeEnough(CGRect(x: 100, y: 90, width: 200, height: 100)))
        #expect(oneX.isLargeEnough(CGRect(x: 100, y: 90, width: 400, height: 200)))
        // Each side counts by itself, and a click is nothing.
        #expect(!Self.retina.isLargeEnough(CGRect(x: 100, y: 90, width: 199, height: 400)))
        #expect(!Self.retina.isLargeEnough(CGRect(x: 100, y: 90, width: 400, height: 99)))
        #expect(!Self.retina.isLargeEnough(CGRect(x: 100, y: 90, width: 0, height: 0)))
        // What counts is the frame: a strip so wide that it's shrunk under 200 px tall is too small.
        #expect(!oneX.isLargeEnough(CGRect(x: 0, y: 0, width: 2560, height: 250)))
    }

    @Test func theLabelIsTheFrameSize() {
        #expect(AreaSelection.label(OutputSize(width: 1920, height: 960)) == "1920 × 960")
        #expect(AreaSelection.label(OutputSize(width: 1920, height: 960)) == "1920 \u{00D7} 960")
        #expect(AreaSelection.label(Self.retina.frameSize(for: CGRect(x: 100, y: 90, width: 620, height: 310)))
            == "1240 × 620")
    }

    @Test func theTargetIsNamedByItsFrameSizeAndDisplay() {
        #expect(AreaSelection.targetDescription(OutputSize(width: 1920, height: 960),
                                                displayName: "Built-in Retina Display")
            == "Area: 1920 × 960 on Built-in Retina Display")
    }
}
