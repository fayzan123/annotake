import AppKit
@testable import AnnotakeApp
import AnnotakeCapture
import AnnotakeCore
import AnnotakeExport
import Foundation
import Testing

/// The crop drag's geometry (spec §3.4): view points in, raw-frame pixels out.
struct CropEditingTests {
    /// An uncropped 1920 × 1080 frame with a 120 px caption strip, drawn at half size from (100, 100).
    let mapping = CropMapping(imageRect: CGRect(x: 100, y: 100, width: 960, height: 600),
                              renderedSize: CGSize(width: 1920, height: 1200), stripHeight: 120, savedCrop: nil,
                              frameSize: CGSize(width: 1920, height: 1080))

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    @Test func theScreenAreaLeavesOutTheCaptionStrip() {
        #expect(mapping.screenRect == CGRect(x: 100, y: 100, width: 960, height: 540))
    }

    @Test func aDragMapsToFramePixels() {
        #expect(mapping.crop(from: point(100, 100), to: point(580, 370)) == PixelRect(x: 0, y: 0, width: 960, height: 540))
        #expect(mapping.crop(from: point(340, 220), to: point(820, 490)) == PixelRect(x: 480, y: 240, width: 960, height: 540))
    }

    /// Review focus: a drag that runs right to left, or bottom to top, gives the same rectangle.
    @Test func aReversedDragGivesTheSameRectangle() {
        let forward = mapping.crop(from: point(100, 100), to: point(580, 370))
        #expect(mapping.crop(from: point(580, 370), to: point(100, 100)) == forward)
        #expect(mapping.crop(from: point(580, 100), to: point(100, 370)) == forward)
        #expect(mapping.crop(from: point(100, 370), to: point(580, 100)) == forward)
    }

    /// Review focus: a drag that ends outside the frame is clamped to the screen area, never into the strip.
    @Test func aDragEndingOutsideIsClampedToTheFrame() {
        let crop = mapping.crop(from: point(580, 370), to: point(2000, 2000))
        #expect(crop == PixelRect(x: 960, y: 540, width: 960, height: 540))
        #expect(crop.map { $0.y + $0.height } == 1080)   // never past pixel row 1080
        #expect(mapping.crop(from: point(580, 370), to: point(-500, -500)) == PixelRect(x: 0, y: 0, width: 960, height: 540))
        // Ending on the strip stops at the bottom of the screen area.
        #expect(mapping.crop(from: point(100, 100), to: point(1060, 690)) == PixelRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test func aDragThatStartsOffTheScreenAreaDoesNothing() {
        #expect(mapping.crop(from: point(300, 650), to: point(800, 300)) == nil)   // in the caption strip
        #expect(mapping.crop(from: point(50, 50), to: point(800, 500)) == nil)     // on the backdrop
        #expect(mapping.crop(from: point(1100, 300), to: point(300, 300)) == nil)
    }

    @Test func aSelectionUnderTheMinimumIsIgnored() {
        #expect(mapping.crop(from: point(200, 200), to: point(300, 250)) == nil)   // 200 × 100 px
        #expect(mapping.crop(from: point(200, 200), to: point(399, 300)) == nil)   // 398 px wide
        #expect(mapping.crop(from: point(200, 200), to: point(400, 299)) == nil)   // 198 px high
        #expect(mapping.crop(from: point(200, 200), to: point(400, 300)) == PixelRect(x: 200, y: 200, width: 400, height: 200))
    }

    /// A frame rendered with a crop shows only that part, so a drag on it is offset by the crop's origin.
    @Test func aDragOnACroppedFrameCropsFurtherInFramePixels() {
        let saved = PixelRect(x: 400, y: 200, width: 800, height: 400)
        // 800 × 400 plus a 70 px strip, drawn at full size.
        let cropped = CropMapping(imageRect: CGRect(x: 100, y: 100, width: 800, height: 470),
                                  renderedSize: CGSize(width: 800, height: 470), stripHeight: 70, savedCrop: saved,
                                  frameSize: CGSize(width: 1920, height: 1080))
        #expect(cropped.screenRect == CGRect(x: 100, y: 100, width: 800, height: 400))
        let leftHalf = cropped.crop(from: point(100, 100), to: point(500, 500))
        #expect(leftHalf == PixelRect(x: 400, y: 200, width: 400, height: 400))
        #expect(leftHalf?.x == 400 && leftHalf?.y == 200 && leftHalf?.width == 400)
        // Clamped to what's shown, not to the whole frame.
        #expect(cropped.crop(from: point(500, 100), to: point(5000, 5000)) == PixelRect(x: 800, y: 200, width: 400, height: 400))

        // The same frame drawn at double size.
        let large = CropMapping(imageRect: CGRect(x: 0, y: 0, width: 1600, height: 940),
                                renderedSize: CGSize(width: 800, height: 470), stripHeight: 70, savedCrop: saved,
                                frameSize: CGSize(width: 1920, height: 1080))
        #expect(large.crop(from: point(0, 0), to: point(800, 800)) == PixelRect(x: 400, y: 200, width: 400, height: 400))
    }

    @Test func viewRectInvertsTheDrag() throws {
        for (start, end) in [(point(123, 141), point(777, 512)), (point(100, 100), point(1060, 640)),
                             (point(610, 333), point(331, 601))] {
            let crop = try #require(mapping.crop(from: start, to: end))
            let rect = try #require(mapping.viewRect(for: crop))
            let clampedEnd = point(min(max(end.x, 100), 1060), min(max(end.y, 100), 640))
            #expect(abs(rect.minX - min(start.x, clampedEnd.x)) <= 1)
            #expect(abs(rect.maxX - max(start.x, clampedEnd.x)) <= 1)
            #expect(abs(rect.minY - min(start.y, clampedEnd.y)) <= 1)
            #expect(abs(rect.maxY - max(start.y, clampedEnd.y)) <= 1)
            #expect(mapping.screenRect.insetBy(dx: -0.01, dy: -0.01).contains(rect))
        }
    }

    @Test func viewRectOfACropOutsideWhatIsShownIsNil() {
        let saved = PixelRect(x: 400, y: 200, width: 800, height: 400)
        let cropped = CropMapping(imageRect: CGRect(x: 100, y: 100, width: 800, height: 470),
                                  renderedSize: CGSize(width: 800, height: 470), stripHeight: 70, savedCrop: saved,
                                  frameSize: CGSize(width: 1920, height: 1080))
        #expect(cropped.viewRect(for: PixelRect(x: 1300, y: 700, width: 500, height: 300)) == nil)
        #expect(cropped.viewRect(for: PixelRect(x: 600, y: 300, width: 400, height: 200))
                == CGRect(x: 300, y: 200, width: 400, height: 200))
        // One that reaches past what's shown is cut to it.
        #expect(cropped.viewRect(for: PixelRect(x: 0, y: 0, width: 800, height: 400))
                == CGRect(x: 100, y: 100, width: 400, height: 200))
    }

    @Test func aFrameWithNoSizeHasNoScreenArea() {
        let empty = CropMapping(imageRect: CGRect(x: 0, y: 0, width: 100, height: 100), renderedSize: .zero, stripHeight: 0,
                                savedCrop: nil, frameSize: .zero)
        #expect(empty.crop(from: point(10, 10), to: point(90, 90)) == nil)
        #expect(empty.viewRect(for: PixelRect(x: 0, y: 0, width: 400, height: 200)) == nil)
    }

    /// Export can't import Capture, so it keeps its own copy of the 2000 px limit.
    @Test func theSideLimitsAgree() {
        #expect(CropRules.maxSide == OutputSizing.maxSide)
    }

    // MARK: - The tiles of a real capture

    static func frame(width: Int, height: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(colorSpace: space, components: [0.5, 0.5, 0.5, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A capture of 1000 × 600 frames with the given indices, in a temp folder the caller removes.
    static func capture(frameIndices: [Int], in root: URL) throws -> FinishedCapture {
        let store = CaptureStore(root: root)
        let pending = try store.begin()
        let image = frame(width: 1000, height: 600)
        for index in frameIndices {
            try PNGFile.write(image, to: pending.rawFrameURL(frameIndex: index))
        }
        let context = FrameContext(app: "TestApp", window: "Main")
        let frames = frameIndices.map {
            PickedFrame(frameIndex: $0, time: Double($0), context: context, actions: [], reason: .visual)
        }
        let created = Date(timeIntervalSince1970: 1_790_000_000)
        return try CaptureExporter.finish(
            pending, in: store, result: PickResult(frames: frames, candidateCount: frames.count, duration: 10),
            name: CaptureStore.folderName(for: created), target: "Screen: Test", created: created,
            options: RenderOptions(captionStrip: true, clickMarkers: true))
    }

    @Test @MainActor func tilesCarryWhatTheMappingNeeds() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "annotake-crop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let rect = PixelRect(x: 400, y: 200, width: 500, height: 300)
        var capture = try Self.capture(frameIndices: [0, 1, 2], in: root)
        capture = try CaptureExporter.edit(removing: [], crops: [1: rect], in: capture.folder)

        let view = FilmstripView(frame: CGRect(x: 0, y: 0, width: 800, height: FilmstripView.height))
        FilmstripController.configure(view, capture: capture)
        let tiles = view.strip.tiles
        #expect(tiles.map(\.frameIndex) == [0, 1, 2])
        #expect(tiles.map(\.frameSize) == Array(repeating: CGSize(width: 1000, height: 600), count: 3))

        let strip = CaptionLayout.stripHeight(lineCount1: 1, width: 1000)
        #expect(tiles[0].stripHeight == strip)
        #expect(tiles[0].renderedSize == CGSize(width: 1000, height: 600 + strip))
        #expect(tiles[0].renderedCrop == nil)

        let croppedStrip = CaptionLayout.stripHeight(lineCount1: 1, width: 500, sizingWidth: 1024)
        #expect(tiles[1].renderedCrop == rect)
        #expect(tiles[1].stripHeight == croppedStrip)
        #expect(tiles[1].renderedSize == CGSize(width: 500, height: 300 + croppedStrip))

        // The selection knows the crops the capture has.
        #expect(view.strip.selection.crop(for: 1) == rect)
        #expect(view.strip.selection.crop(for: 0) == nil)
        #expect(view.strip.selection.cropCount == 0)
    }
}
