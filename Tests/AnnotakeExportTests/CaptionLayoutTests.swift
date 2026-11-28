import AnnotakeExport
import Testing

struct CaptionLayoutTests {
    static let longAction = #"Clicked button "Something rather long""#
    static let tenLongActions = Array(repeating: longAction, count: 10).joined(separator: " → ")

    @Test func metricsAt1920() {
        let metrics = CaptionLayout.metrics(forWidth: 1920)
        #expect(metrics.fontSize1 == 30)
        #expect(metrics.fontSize2 == 25.5)
        #expect(metrics.lineHeight1 == 39)
        #expect(metrics.lineHeight2 == 33)
        #expect(metrics.padding == 24)
        #expect(metrics.gap == 9)
        #expect(CaptionLayout.stripHeight(lineCount1: 1, width: 1920) == 129)
        #expect(CaptionLayout.maxStripHeight(forWidth: 1920) == 207)
    }

    @Test func metricsAt640() {
        let metrics = CaptionLayout.metrics(forWidth: 640)
        #expect(metrics.fontSize1 == 10)
        #expect(metrics.fontSize2 == 8.5)
        #expect(metrics.lineHeight1 == 13)
        #expect(metrics.lineHeight2 == 11)
        #expect(metrics.padding == 8)
        #expect(metrics.gap == 3)
        #expect(CaptionLayout.stripHeight(lineCount1: 1, width: 640) == 43)
        #expect(CaptionLayout.maxStripHeight(forWidth: 640) == 69)
    }

    @Test func maxRatioHoldsForAllWidths() {
        for width in 400...2000 {
            #expect(Double(CaptionLayout.maxStripHeight(forWidth: width)) <= CaptionLayout.maxHeightRatio * Double(width),
                    "width \(width)")
        }
    }

    @Test func wrapShortLine() {
        #expect(CaptionLayout.wrap(#"3/8 · 0:07 · Clicked button "Save""#, width: 1920).count == 1)
    }

    @Test func wrapLongLineCapsAtThree() {
        let lines = CaptionLayout.wrap(Self.tenLongActions, width: 640)
        #expect(lines.count == 3)
        #expect(lines.last?.hasSuffix("…") == true)
    }

    // MARK: - Cropped frames: sized as if at least 1024 px wide (spec §4.2)

    @Test func metricsForACropUseTheSizingWidth() {
        let metrics = CaptionLayout.metrics(forWidth: max(800, CropRules.captionSizingFloor))
        #expect(metrics.fontSize1 == 16)
        #expect(metrics.padding == 13)
        #expect(CaptionLayout.stripHeight(lineCount1: 1, width: 800, sizingWidth: 1024) == 70)
        #expect(CaptionLayout.stripHeight(lineCount1: 3, width: 800, sizingWidth: 1024) == 112)
    }

    @Test func stripHeightWithoutASizingWidthIsUnchanged() {
        #expect(CaptionLayout.stripHeight(lineCount1: 1, width: 800) == 54)
        #expect(CaptionLayout.stripHeight(lineCount1: 1, width: 800, sizingWidth: nil) == 54)
        #expect(CaptionLayout.stripHeight(lineCount1: 1, width: 800, sizingWidth: 800) == 54)
        #expect(CaptionLayout.wrap(Self.tenLongActions, width: 640, sizingWidth: nil)
                == CaptionLayout.wrap(Self.tenLongActions, width: 640))
    }

    /// The text is sized for 1024 px and still wraps inside the 800 px crop.
    @Test func wrapForACropBreaksWithinTheCrop() {
        let lines = CaptionLayout.wrap(Self.tenLongActions, width: 800, sizingWidth: 1024)
        #expect(lines.count == 3)
        #expect(lines.last?.hasSuffix("…") == true)
        let metrics = CaptionLayout.metrics(forWidth: 1024)
        let available = Double(800 - 2 * metrics.padding)
        for line in lines {
            #expect(CaptionLayout.width(of: line, fontSize: metrics.fontSize1) <= available + 0.5, "\(line)")
        }
        // Bigger text on a narrower line: fewer characters fit than at the crop's own size.
        let unfloored = CaptionLayout.wrap(Self.tenLongActions, width: 800)
        #expect((lines.first?.count ?? 0) < (unfloored.first?.count ?? 0))
    }

    @Test func aFourHundredPixelCropStillFitsACaption() {
        let lines = CaptionLayout.wrap(#"12/20 · 0:42 · Clicked button "Save changes" → Pressed Return"#,
                                       width: 400, sizingWidth: 1024)
        #expect((1...3).contains(lines.count))
        let metrics = CaptionLayout.metrics(forWidth: 1024)
        for line in lines {
            #expect(CaptionLayout.width(of: line, fontSize: metrics.fontSize1) <= Double(400 - 2 * metrics.padding) + 0.5)
        }
    }
}
