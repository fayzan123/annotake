import AnnotakeCore
import AnnotakeExport
import Testing

struct CropRulesTests {
    func clamped(_ x: Int, _ y: Int, _ width: Int, _ height: Int, frame: (Int, Int) = (1920, 1080),
                 stripReserve: Int = 0) -> PixelRect? {
        CropRules.clamped(PixelRect(x: x, y: y, width: width, height: height), frameWidth: frame.0, frameHeight: frame.1,
                          stripReserve: stripReserve)
    }

    @Test func theNumbers() {
        #expect(CropRules.minimumWidth == 400)
        #expect(CropRules.minimumHeight == 200)
        #expect(CropRules.captionSizingFloor == 1024)
        #expect(CropRules.markerSizingFloor == 960)
        #expect(CropRules.maxSide == 2000)
    }

    @Test func aCropInsideTheFrameIsUnchanged() {
        #expect(clamped(400, 200, 800, 400) == PixelRect(x: 400, y: 200, width: 800, height: 400))
        #expect(clamped(0, 0, 1920, 1080) == PixelRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test func anOverhangingCropIsClampedToTheFrame() {
        #expect(clamped(1400, 800, 800, 400) == PixelRect(x: 1400, y: 800, width: 520, height: 280))
        #expect(clamped(-100, -50, 800, 400) == PixelRect(x: 0, y: 0, width: 700, height: 350))
    }

    @Test func underTheMinimumAfterClampingIsNil() {
        #expect(clamped(1800, 1000, 800, 400) == nil)   // 120 × 80 is left
        #expect(clamped(0, 0, 399, 400) == nil)
        #expect(clamped(0, 0, 400, 199) == nil)
        #expect(clamped(0, 0, 400, 200) == PixelRect(x: 0, y: 0, width: 400, height: 200))
        #expect(clamped(2000, 0, 800, 400) == nil)       // wholly outside
        #expect(clamped(0, 0, 0, 0) == nil)
    }

    /// A tall crop is cut from the bottom so that it and its caption strip fit the 2000 px side.
    @Test func aTallCropLeavesRoomForTheStrip() {
        #expect(clamped(0, 0, 600, 1920, frame: (600, 1920), stripReserve: 112)
                == PixelRect(x: 0, y: 0, width: 600, height: 1888))
        #expect(clamped(0, 0, 600, 1920, frame: (600, 1920)) == PixelRect(x: 0, y: 0, width: 600, height: 1920))
        #expect(clamped(0, 0, 600, 1000, frame: (600, 1920), stripReserve: 112)
                == PixelRect(x: 0, y: 0, width: 600, height: 1000))
    }

    /// The reserve is the tallest strip a cropped frame of that width can get.
    @Test func theStripReserveIsTheTallestFlooredStrip() {
        #expect(CropRules.stripReserve(forWidth: 600) == 112)
        #expect(CropRules.stripReserve(forWidth: 1024) == 112)
        #expect(CropRules.stripReserve(forWidth: 1920) == CaptionLayout.maxStripHeight(forWidth: 1920))
    }
}
