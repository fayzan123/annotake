import CoreGraphics
import AnnotakeCore
import AnnotakeExport
import Foundation
import Testing

struct FrameRendererTests {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A solid-gray sRGB frame.
    func grayFrame(width: Int, height: Int, value: UInt8 = 128) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let level = CGFloat(value) / 255
        context.setFillColor(CGColor(colorSpace: Self.sRGB, components: [level, level, level, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// The image's pixels as RGBA8 in sRGB, row 0 at the top.
    struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        init(_ image: CGImage) {
            width = image.width
            height = image.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                        bitsPerComponent: 8, bytesPerRow: image.width * 4, space: FrameRendererTests.sRGB,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            self.bytes = bytes
        }

        subscript(x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
            let offset = (y * width + x) * 4
            return (Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2]))
        }
    }

    func isClose(_ pixel: (r: Int, g: Int, b: Int), _ r: Int, _ g: Int, _ b: Int) -> Bool {
        abs(pixel.r - r) <= 3 && abs(pixel.g - g) <= 3 && abs(pixel.b - b) <= 3
    }

    let both = RenderOptions(captionStrip: true, clickMarkers: true)
    let neither = RenderOptions(captionStrip: false, clickMarkers: false)
    let markersOnly = RenderOptions(captionStrip: false, clickMarkers: true)

    @Test func renderAddsStrip() {
        let image = FrameRenderer.render(frame: grayFrame(width: 640, height: 384), line1: #"1/3 · 0:00 · Clicked button "Save""#,
                                         line2: "Safari — Apple", clickPoints: [], options: both)
        #expect(image.width == 640)
        #expect(image.height == 427)
        let pixels = Pixels(image)
        #expect(isClose(pixels[5, 386], 0x1C, 0x1C, 0x1E))
        #expect(isClose(pixels[5, 5], 128, 128, 128))
    }

    @Test func renderWithoutStripIsUnchanged() {
        let frame = grayFrame(width: 640, height: 384)
        let image = FrameRenderer.render(frame: frame, line1: "1/1 · 0:00 · Start", line2: "Safari",
                                         clickPoints: [PixelPoint(x: 100, y: 100)], options: neither)
        #expect(image.width == 640)
        #expect(image.height == 384)
        let rendered = Pixels(image), original = Pixels(frame)
        #expect(zip(rendered.bytes, original.bytes).allSatisfy { abs(Int($0) - Int($1)) <= 3 })
    }

    @Test func markerRingAndHalo() {
        let image = FrameRenderer.render(frame: grayFrame(width: 640, height: 384), line1: "", line2: "",
                                         clickPoints: [PixelPoint(x: 320, y: 192)], options: markersOnly)
        let pixels = Pixels(image)
        let ring = pixels[328, 192]
        #expect(ring.r > 200 && ring.g < 110 && ring.b < 110)
        let halo = pixels[330, 192]
        #expect(halo.r > 200 && halo.g > 200 && halo.b > 200)
        #expect(isClose(pixels[320, 192], 128, 128, 128))
    }

    @Test func markerLayout() {
        let layouts = FrameRenderer.markerLayout(
            clickPoints: [PixelPoint(x: 200, y: 100), PixelPoint(x: 400, y: 300), PixelPoint(x: -50, y: 10)],
            width: 640, height: 384)
        #expect(layouts.map(\.center) == [PixelPoint(x: 200, y: 100), PixelPoint(x: 400, y: 300)])
        #expect(layouts.map(\.radius) == [8, 8])
        #expect(layouts.map(\.badge) == [
            MarkerLayout.Badge(center: PixelPoint(x: 208, y: 92), radius: 3.6, number: 1),
            MarkerLayout.Badge(center: PixelPoint(x: 408, y: 292), radius: 3.6, number: 2),
        ])

        let single = FrameRenderer.markerLayout(clickPoints: [PixelPoint(x: 200, y: 100)], width: 640, height: 384)
        #expect(single.count == 1)
        #expect(single.first?.badge == nil)
    }

    // MARK: - Cropped frames (spec §4.2)

    /// A 1920 × 1080 gray frame with a white 10 px block at (400, 200) and a black one ending at (1200, 600):
    /// the first and last pixels of the crop (400, 200, 800, 400).
    func markedFrame() -> CGImage {
        let width = 1920, height = 1080
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(colorSpace: Self.sRGB, components: [0.5, 0.5, 0.5, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(colorSpace: Self.sRGB, components: [1, 1, 1, 1])!)
        context.fill(CGRect(x: 400, y: height - 200 - 10, width: 10, height: 10))
        context.setFillColor(CGColor(colorSpace: Self.sRGB, components: [0, 0, 0, 1])!)
        context.fill(CGRect(x: 1190, y: height - 590 - 10, width: 10, height: 10))
        return context.makeImage()!
    }

    let crop = PixelRect(x: 400, y: 200, width: 800, height: 400)
    let caption = #"3/8 · 0:07 · Clicked button "Save""#

    @Test func cropRendersOnlyTheCrop() {
        let image = FrameRenderer.render(frame: markedFrame(), line1: caption, line2: "Safari — Apple",
                                         clickPoints: [], options: both, crop: crop)
        let strip = FrameRenderer.stripHeight(line1: caption, width: 800, options: both, cropped: true)
        #expect(strip == CaptionLayout.stripHeight(lineCount1: 1, width: 800, sizingWidth: 1024))
        #expect(image.width == 800)
        #expect(image.height == 400 + strip)

        let pixels = Pixels(image)
        #expect(isClose(pixels[2, 2], 255, 255, 255))         // the frame's (402, 202)
        #expect(isClose(pixels[797, 397], 0, 0, 0))           // the frame's (1197, 597)
        #expect(isClose(pixels[400, 200], 128, 128, 128))
        #expect(isClose(pixels[5, 402], 0x1C, 0x1C, 0x1E))    // the strip starts right under the crop
    }

    @Test func cropWithoutTheStripIsJustTheCrop() {
        let image = FrameRenderer.render(frame: markedFrame(), line1: caption, line2: "", clickPoints: [],
                                         options: neither, crop: crop)
        #expect(image.width == 800)
        #expect(image.height == 400)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 800, options: neither, cropped: true) == 0)
    }

    @Test func croppedMarkersShiftAndKeepAMinimumSize() {
        let inside = FrameRenderer.markerLayout(clickPoints: [PixelPoint(x: 500, y: 300)], croppedTo: crop)
        #expect(inside.map(\.center) == [PixelPoint(x: 100, y: 100)])
        #expect(inside.map(\.radius) == [12])   // sized as if 960 px wide, not 800 ÷ 80 = 10
        #expect(FrameRenderer.markerLayout(clickPoints: [PixelPoint(x: 100, y: 100)], croppedTo: crop).isEmpty)

        // Two clicks, one of them cut away: the one left has no number.
        let one = FrameRenderer.markerLayout(clickPoints: [PixelPoint(x: 100, y: 100), PixelPoint(x: 500, y: 300)],
                                             croppedTo: crop)
        #expect(one.count == 1)
        #expect(one.first?.badge == nil)

        // A crop wider than the floor sizes its markers from its own width, as a frame does.
        let wide = PixelRect(x: 0, y: 0, width: 1600, height: 900)
        #expect(FrameRenderer.markerLayout(clickPoints: [PixelPoint(x: 10, y: 10)], croppedTo: wide).map(\.radius) == [20])
    }

    @Test func croppedMarkerIsDrawnAtTheShiftedSpot() {
        let image = FrameRenderer.render(frame: grayFrame(width: 1920, height: 1080), line1: "", line2: "",
                                         clickPoints: [PixelPoint(x: 800, y: 400), PixelPoint(x: 100, y: 100)],
                                         options: markersOnly, crop: crop)
        let pixels = Pixels(image)
        let ring = pixels[412, 200]   // 12 px right of the click, now at (400, 200)
        #expect(ring.r > 200 && ring.g < 110 && ring.b < 110)
        #expect(isClose(pixels[400, 200], 128, 128, 128))
    }

    /// Global constraint: an uncropped frame renders exactly as before.
    @Test func cropNilMatchesTheRenderWithoutIt() {
        let frame = markedFrame()
        let clicks = [PixelPoint(x: 500, y: 300), PixelPoint(x: 900, y: 500)]
        let without = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: clicks, options: both)
        let with = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: clicks, options: both,
                                        crop: nil)
        #expect(Pixels(with).bytes == Pixels(without).bytes)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 1920, options: both, cropped: false) == 129)
        #expect(without.height == 1080 + 129)
    }

    /// A narrow window recording that isn't cropped keeps its small text: the floors are for crops only.
    @Test func anUncroppedNarrowFrameHasNoFloor() {
        let image = FrameRenderer.render(frame: grayFrame(width: 640, height: 384), line1: caption, line2: "Safari",
                                         clickPoints: [], options: both)
        #expect(image.height == 384 + 43)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 640, options: both, cropped: false) == 43)
    }

    /// What is left after clamping is 120 × 80, under the minimum: the frame renders whole.
    @Test func unusableCropRendersTheFullFrame() {
        let frame = markedFrame()
        let full = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: [], options: both)
        let cropped = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: [], options: both,
                                           crop: PixelRect(x: 1800, y: 1000, width: 800, height: 400))
        #expect(cropped.width == 1920)
        #expect(Pixels(cropped).bytes == Pixels(full).bytes)
    }

    @Test func overhangingCropIsClampedToTheFrame() {
        let image = FrameRenderer.render(frame: markedFrame(), line1: caption, line2: "", clickPoints: [], options: neither,
                                         crop: PixelRect(x: 1400, y: 800, width: 800, height: 400))
        #expect(image.width == 520)
        #expect(image.height == 280)
    }

    /// A tall window cropped to its full height: the strip is sized for 1024 px, so the crop gives up rows
    /// at the bottom to stay within 2000.
    @Test func tallCropLeavesRoomForItsStrip() {
        let image = FrameRenderer.render(frame: grayFrame(width: 600, height: 1920), line1: CaptionLayoutTests.tenLongActions,
                                         line2: "Safari", clickPoints: [], options: both,
                                         crop: PixelRect(x: 0, y: 0, width: 600, height: 1920))
        #expect(image.width == 600)
        #expect(image.height == 2000)
        let short = FrameRenderer.render(frame: grayFrame(width: 600, height: 1920), line1: caption, line2: "Safari",
                                         clickPoints: [], options: both, crop: PixelRect(x: 0, y: 0, width: 600, height: 1920))
        #expect(short.height <= 2000)
        #expect(short.height == 1888 + 70)
    }

    /// Width ÷ 64 would be 6 px text on a 400 px crop; the floor keeps line 1 at 16 px.
    @Test func smallCropKeepsReadableText() {
        let small = PixelRect(x: 0, y: 0, width: 400, height: 300)
        let image = FrameRenderer.render(frame: markedFrame(), line1: caption, line2: "Safari", clickPoints: [],
                                         options: both, crop: small)
        let lines = CaptionLayout.wrap(caption, width: 400, sizingWidth: 1024).count
        #expect(image.width == 400)
        #expect(image.height == 300 + CaptionLayout.stripHeight(lineCount1: lines, width: 400, sizingWidth: 1024))
        #expect(image.height - 300 > CaptionLayout.stripHeight(lineCount1: lines, width: 400))
    }

    // MARK: - Floors for a whole capture (area design §4.5)

    let floored = RenderOptions(captionStrip: true, clickMarkers: true, sizingFloors: true)

    /// An area recording's frames are as narrow as a crop, so they get the crop's floors without one: line 1 at
    /// 16 px, the size for a 1024 px frame, and markers at 12 px, the size for a 960 px one.
    @Test func sizingFloorsGiveAnUncroppedNarrowFrameReadableText() {
        let frame = grayFrame(width: 800, height: 400)
        let click = [PixelPoint(x: 400, y: 200)]
        let image = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: click, options: floored)
        let lines = CaptionLayout.wrap(caption, width: 800, sizingWidth: 1024).count
        #expect(image.width == 800)
        #expect(image.height == 400 + CaptionLayout.stripHeight(lineCount1: lines, width: 800, sizingWidth: 1024))
        #expect(image.height - 400 == 70)
        #expect(CaptionLayout.metrics(forWidth: 1024).fontSize1 == 16)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 800, options: floored, cropped: false) == 70)
        // The ring is 12 px from the click: red there, where a 10 px marker's white halo would be.
        let pixels = Pixels(image)
        let ring = pixels[412, 200]
        #expect(ring.r > 200 && ring.g < 110 && ring.b < 110)
        #expect(isClose(pixels[400, 200], 128, 128, 128))
    }

    /// Screen and window recordings never set the flag, and render as they always have.
    @Test func withoutSizingFloorsTheRenderIsTodays() {
        let frame = grayFrame(width: 800, height: 400)
        let click = [PixelPoint(x: 400, y: 200)]
        let plain = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: click, options: both)
        let explicit = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: click,
                                            options: RenderOptions(captionStrip: true, clickMarkers: true, sizingFloors: false))
        #expect(Pixels(explicit).bytes == Pixels(plain).bytes)
        #expect(!both.sizingFloors)
        // Sized from its own width: 12.5 px text, and a 10 px marker whose ring is red at 10 px and white at 12.
        #expect(plain.height == 400 + CaptionLayout.stripHeight(lineCount1: 1, width: 800))
        #expect(plain.height - 400 == 54)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 800, options: both, cropped: false) == 54)
        let pixels = Pixels(plain)
        let ring = pixels[410, 200], halo = pixels[412, 200]
        #expect(ring.r > 200 && ring.g < 110 && ring.b < 110)
        #expect(halo.r > 200 && halo.g > 200 && halo.b > 200)
    }

    /// At 1024 px and wider the floors don't bind: the frame is its own size's render.
    @Test func sizingFloorsLeaveAWideFrameAlone() {
        let frame = markedFrame()
        let clicks = [PixelPoint(x: 500, y: 300), PixelPoint(x: 900, y: 500)]
        let with = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: clicks, options: floored)
        let without = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: clicks, options: both)
        #expect(Pixels(with).bytes == Pixels(without).bytes)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 1920, options: floored, cropped: false) == 129)
    }

    /// Between the two floors, 960 and 1024, only the caption's binds.
    @Test func betweenTheFloorsOnlyTheCaptionChanges() {
        let frame = grayFrame(width: 1000, height: 500)
        let with = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: [], options: floored)
        let without = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari", clickPoints: [], options: both)
        #expect(with.height == 500 + 70)
        #expect(without.height == 500 + CaptionLayout.stripHeight(lineCount1: 1, width: 1000))
        let markers = RenderOptions(captionStrip: false, clickMarkers: true, sizingFloors: true)
        let click = [PixelPoint(x: 500, y: 250)]
        #expect(Pixels(FrameRenderer.render(frame: frame, line1: "", line2: "", clickPoints: click, options: markers)).bytes
            == Pixels(FrameRenderer.render(frame: frame, line1: "", line2: "", clickPoints: click, options: markersOnly)).bytes)
    }

    /// A crop of a floored capture renders as a crop of any capture does: the floors were already on.
    @Test func aCropOfAFlooredCaptureIsAnyCrop() {
        let frame = markedFrame()
        let with = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari",
                                        clickPoints: [PixelPoint(x: 500, y: 300)], options: floored, crop: crop)
        let without = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari",
                                           clickPoints: [PixelPoint(x: 500, y: 300)], options: both, crop: crop)
        #expect(Pixels(with).bytes == Pixels(without).bytes)
        #expect(FrameRenderer.usableCrop(crop, frameWidth: 1920, frameHeight: 1080, options: floored)
            == FrameRenderer.usableCrop(crop, frameWidth: 1920, frameHeight: 1080, options: both))
    }

    /// With the strip and the markers off, the floors have nothing to size.
    @Test func sizingFloorsWithNothingToDraw() {
        let frame = grayFrame(width: 800, height: 400)
        let bare = RenderOptions(captionStrip: false, clickMarkers: false, sizingFloors: true)
        let image = FrameRenderer.render(frame: frame, line1: caption, line2: "Safari",
                                         clickPoints: [PixelPoint(x: 400, y: 200)], options: bare)
        #expect(image.height == 400)
        #expect(FrameRenderer.stripHeight(line1: caption, width: 800, options: bare, cropped: false) == 0)
        #expect(Pixels(image).bytes == Pixels(frame).bytes)
    }

    /// The tallest floored strip under the narrowest area, with a caption that wraps to three lines: 112 px, the
    /// room output sizing leaves (RecordingPipeline.outputSize with floors).
    @Test func theTallestFlooredStripIsWhatSizingReserves() {
        let image = FrameRenderer.render(frame: grayFrame(width: 568, height: 1888),
                                         line1: CaptionLayoutTests.tenLongActions, line2: "Safari", clickPoints: [],
                                         options: floored)
        #expect(image.height == 1888 + 112)
        #expect(CropRules.stripReserve(forWidth: 568) == 112)
        #expect(CaptionLayout.maxStripHeight(forWidth: CropRules.captionSizingFloor) == 112)
    }

    @Test func longCaptionsStayInBudget() {
        let image = FrameRenderer.render(frame: grayFrame(width: 1920, height: 1246),
                                         line1: CaptionLayoutTests.tenLongActions,
                                         line2: String(repeating: "x", count: 300), clickPoints: [], options: both)
        #expect(image.width == 1920)
        #expect(image.height == 1246 + 207)
        #expect(image.width <= 2000 && image.height <= 2000)
    }

    @Test func pngRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "annotake-png-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "frame.png")
        let image = FrameRenderer.render(frame: grayFrame(width: 640, height: 384), line1: "1/1 · 0:00 · Start",
                                         line2: "Safari", clickPoints: [], options: both)

        try PNGFile.write(image, to: url)
        let read = try PNGFile.read(url)

        #expect(read.width == image.width)
        #expect(read.height == image.height)
        #expect(read.colorSpace?.name == CGColorSpace.sRGB)
    }

    /// Writes build/samples/render.png for a person to look at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ANNOTAKE_WRITE_SAMPLES"] == "1"))
    func writeSampleRender() throws {
        let line1 = #"3/8 · 0:07 · Clicked button "Save" → Clicked checkbox "Remember me""#
        let image = FrameRenderer.render(frame: grayFrame(width: 1920, height: 1246), line1: line1,
                                         line2: "Google Chrome — Dayforce · Timesheets",
                                         clickPoints: [PixelPoint(x: 700, y: 500), PixelPoint(x: 1100, y: 640)],
                                         options: both)
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../build/samples").standardized
        try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
        try PNGFile.write(image, to: samples.appending(path: "render.png"))
    }

    /// Writes build/samples/crop-400.png and crop-800.png: the smallest crop and a mid-sized one, to judge
    /// the caption and marker floors by eye.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ANNOTAKE_WRITE_SAMPLES"] == "1"))
    func writeSampleCrops() throws {
        let line1 = #"3/8 · 0:07 · Clicked button "Save" → Clicked checkbox "Remember me""#
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "build/samples")
        try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
        let clicks = [PixelPoint(x: 500, y: 300), PixelPoint(x: 700, y: 350)]
        for (name, crop) in [("crop-400", PixelRect(x: 400, y: 200, width: 400, height: 200)),
                             ("crop-800", PixelRect(x: 400, y: 200, width: 800, height: 400))] {
            let image = FrameRenderer.render(frame: markedFrame(), line1: line1,
                                             line2: "Google Chrome — Dayforce · Timesheets", clickPoints: clicks,
                                             options: both, crop: crop)
            try PNGFile.write(image, to: samples.appending(path: "\(name).png"))
        }
    }
}
