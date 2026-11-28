@testable import AnnotakeApp
import AnnotakeCapture
import AnnotakeCore
import AnnotakeExport
import CoreGraphics
import Foundation
import Testing

/// Capturing an area (area design §5). No test builds SessionController or RecordingPipeline's stream: either would
/// start the screen recording engine. So the pieces are tested by themselves, and source lines pin how they're joined.
struct AreaCaptureTests {
    static let output = OutputSize(width: 640, height: 384)
    static let whole = [PixelRect(x: 0, y: 0, width: 640, height: 384)]

    // MARK: - Dirty rects

    /// Nobody has measured what the stream's dirty rects look like with a source rect set, so an area recording
    /// treats the whole frame as dirty on every frame.
    @Test func untrustedDirtyRectsAreTheWholeFrame() {
        let reported = [PixelRect(x: 10, y: 20, width: 30, height: 40), PixelRect(x: 900, y: 900, width: 5, height: 5)]
        #expect(RecordingPipeline.dirtyRects(reported, output: Self.output, trusted: false) == Self.whole)
        #expect(RecordingPipeline.dirtyRects([], output: Self.output, trusted: false) == Self.whole)
        #expect(RecordingPipeline.dirtyRects(reported, output: OutputSize(width: 1240, height: 620), trusted: false)
            == [PixelRect(x: 0, y: 0, width: 1240, height: 620)])
    }

    @Test func trustedDirtyRectsAreTheStreams() {
        let reported = [PixelRect(x: 10, y: 20, width: 30, height: 40), PixelRect(x: 900, y: 900, width: 5, height: 5)]
        #expect(RecordingPipeline.dirtyRects(reported, output: Self.output, trusted: true) == reported)
        #expect(RecordingPipeline.dirtyRects([], output: Self.output, trusted: true) == [])
    }

    /// Frames run through the picker as the pipeline runs them: each frame's reported rects go through
    /// `RecordingPipeline.dirtyRects` first.
    struct Run {
        var scene: SyntheticScene
        var live: LiveSession
        let output: OutputSize
        let trusted: Bool

        init(width: Int = 640, height: Int = 384, trusted: Bool) {
            scene = SyntheticScene(width: width, height: height)
            live = LiveSession(geometry: scene.geometry, initialContext: FrameContext(app: "TestApp", window: "Main"),
                               contextSource: .focus)
            output = OutputSize(width: width, height: height)
            self.trusted = trusted
        }

        /// The next frame at `time`, after the ticks before it.
        mutating func send(at time: TimeInterval, set changes: [Int: UInt8], reported: [PixelRect]) {
            _ = live.advance(to: time - 0.01)
            let frame = scene.frame(at: time, set: changes, cursor: nil)
            _ = live.receive(FrameSample(
                index: frame.index, time: frame.time, signature: frame.signature,
                dirtyRects: RecordingPipeline.dirtyRects(reported, output: output, trusted: trusted), cursor: nil))
        }

        mutating func stop(at time: TimeInterval) -> PickResult {
            _ = live.advance(to: time - 0.01)
            _ = live.stop(at: time)
            var now = time
            while !live.isFinished, now < time + 10 {
                now += LiveSession.tickInterval
                _ = live.advance(to: now)
            }
            #expect(live.isFinished)
            return live.result()
        }
    }

    /// A panel slides open over a second, three tiles more in each of ten frames, and the stream reports the wrong
    /// part of the frame as dirty every time, as it would if its rects were relative to the display and not to the
    /// area. Returns the picked frames' indices; frame 10 is the panel fully open.
    func pickedWhileAPanelOpens(trusted: Bool) -> [Int] {
        var run = Run(trusted: trusted)
        let wrong = [run.scene.rect(ofTile: 0)]
        run.send(at: 0, set: [:], reported: [])
        for step in 0..<10 {
            let tiles = (0..<3).map { 100 + 3 * step + $0 }
            run.send(at: 1.02 + 0.1 * Double(step), set: Dictionary(uniqueKeysWithValues: tiles.map { ($0, UInt8(30)) }),
                     reported: wrong)
        }
        return run.stop(at: 4).frames.map(\.frameIndex)
    }

    /// The picker decides what to keep by comparing whole frames, so a wrong rect never hides a change from it. What
    /// the rects feed is motion: with the whole frame dirty the picker sees the panel moving, waits for it to settle,
    /// and keeps it open. (The plan expected the trusted run to miss the change; it keeps a wrong frame instead.)
    @Test func anAreaRecordingWaitsForTheChangeItsDirtyRectsMissed() {
        #expect(pickedWhileAPanelOpens(trusted: false) == [0, 10])
        // The same scene with the stream's rects trusted sees no motion, and keeps the panel half open: frame 6.
        // That is what proves the test.
        let trusted = pickedWhileAPanelOpens(trusted: true)
        #expect(trusted == [0, 6, 10])
        #expect(trusted.contains { (1...9).contains($0) })
    }

    /// The scene with the stream's own rects right, as on a screen recording: the same as with the whole frame dirty.
    @Test func rightDirtyRectsGiveWhatTheWholeFrameGives() {
        var run = Run(trusted: true)
        run.send(at: 0, set: [:], reported: [])
        for step in 0..<10 {
            let tiles = (0..<3).map { 100 + 3 * step + $0 }
            run.send(at: 1.02 + 0.1 * Double(step), set: Dictionary(uniqueKeysWithValues: tiles.map { ($0, UInt8(30)) }),
                     reported: tiles.map(run.scene.rect(ofTile:)))
        }
        #expect(run.stop(at: 4).frames.map(\.frameIndex) == pickedWhileAPanelOpens(trusted: false))
    }

    /// A caret blinking for 40 s in a field that has focus, with nothing else happening; `tiles` are the tiles it
    /// covers. The stream reports it as it does on a screen: a thin, tall rect. Returns how many frames are picked.
    func pickedWhileACaretBlinks(width: Int, height: Int, tiles: [Int], trusted: Bool) -> Int {
        var run = Run(width: width, height: height, trusted: trusted)
        let caret = tiles.map { tile -> PixelRect in
            let rect = run.scene.rect(ofTile: tile)
            return PixelRect(x: rect.x + 10, y: rect.y, width: 2, height: rect.height)
        }
        run.send(at: 0, set: [:], reported: [])
        var on = false
        for blink in 1...75 {
            on.toggle()
            run.send(at: 0.53 * Double(blink), set: Dictionary(uniqueKeysWithValues: tiles.map { ($0, UInt8(on ? 60 : 200)) }),
                     reported: caret)
        }
        return run.stop(at: 40).frames.count
    }

    /// A known limit, found while building (area design, "Changes from planning and building"). The picker knows a
    /// caret by its thin, tall dirty rect. With the whole frame dirty there is no such rect, so in a small area, where
    /// one or two tiles are a large share of the frame, a blinking caret adds frames. At 1240 px wide it doesn't. When the stream's rects are known to be relative to the area and are used, the counts here become 1.
    @Test func aBlinkingCaretInASmallAreaStillAddsFrames() {
        // 416 × 224 px: a single form field. The caret covers one tile, then two.
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20], trusted: false) == 4)
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20, 33], trusted: false) == 20)
        #expect(pickedWhileACaretBlinks(width: 800, height: 400, tiles: [20], trusted: false) == 1)
        #expect(pickedWhileACaretBlinks(width: 800, height: 400, tiles: [20, 45], trusted: false) == 4)
        #expect(pickedWhileACaretBlinks(width: 1240, height: 620, tiles: [20, 59], trusted: false) == 1)
        // With the caret's rect trusted, as on a screen or window recording, it never adds one.
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20, 33], trusted: true) == 1)
    }

    @Test func theFirstFramesRawDirtyRectsAreLogged() {
        #expect(RecordingPipeline.areaDirtyRectsLine(
            frame: 3, rects: [PixelRect(x: 10, y: 20, width: 300, height: 40), PixelRect(x: 0, y: 0, width: 1240, height: 620)])
            == "area dirty rects: frame 3: 300×40 at (10, 20), 1240×620 at (0, 0)")
        #expect(RecordingPipeline.areaDirtyRectsLine(frame: 0, rects: []) == "area dirty rects: frame 0: none")
        #expect(RecordingPipeline.areaDirtyRectsLoggedFrames == 20)
    }

    // MARK: - The configuration

    func configuration(_ change: (inout RecordingPipeline.Configuration) -> Void = { _ in }) -> RecordingPipeline.Configuration {
        let mapping = TargetMapping(screenRect: CGRect(x: 100, y: 50, width: 620, height: 310),
                                    output: OutputSize(width: 1240, height: 620))
        var configuration = RecordingPipeline.Configuration(
            settings: Settings(), mapping: mapping,
            geometry: CaptureGeometry(outputWidth: 1240, outputHeight: 620, pixelsPerPoint: 2),
            store: CaptureStore(root: ExportRoot.temporary()),
            initialContext: FrameContext(app: "TestApp", window: "Main"), recordedWindowID: nil,
            targetDescription: "Area: 1240 × 620 on Test Display", showsCursor: true,
            cursorHotspot: { nil }, cursorScale: 1)
        change(&configuration)
        return configuration
    }

    /// A screen or window recording gives none of the three, and is what it was.
    @Test func aRecordingIsNotAnAreaUnlessToldSo() {
        let plain = configuration()
        #expect(plain.sourceRect == nil)
        #expect(plain.trustsDirtyRects)
        #expect(!plain.sizingFloors)
        #expect(plain.renderOptions == RenderOptions(captionStrip: true, clickMarkers: true))
    }

    @Test func renderOptionsFollowTheSettingsAndTheFloors() {
        let area = configuration { $0.sizingFloors = true }
        #expect(area.renderOptions == RenderOptions(captionStrip: true, clickMarkers: true, sizingFloors: true))
        let bare = configuration {
            $0.settings.captionStrip = false
            $0.settings.clickMarkers = false
            $0.sizingFloors = true
        }
        #expect(bare.renderOptions == RenderOptions(captionStrip: false, clickMarkers: false, sizingFloors: true))
    }

    /// The export an area recording ends with: its manifest keeps the floors for later re-renders.
    @Test func anAreaRecordingsManifestHasTheFloorsOn() throws {
        let area = configuration { $0.sizingFloors = true }
        defer { try? FileManager.default.removeItem(at: area.store.root) }
        let pending = try area.store.begin()
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        try PNGFile.write(try #require(context.makeImage()), to: pending.rawFrameURL(frameIndex: 0))
        let frame = PickedFrame(frameIndex: 0, time: 0, context: area.initialContext, actions: [], reason: .start)
        let finished = try CaptureExporter.finish(
            pending, in: area.store, result: PickResult(frames: [frame], candidateCount: 1, duration: 1),
            name: "2026-11-28 at 10.00.00", target: area.targetDescription, created: Date(timeIntervalSince1970: 0),
            options: area.renderOptions)
        #expect(finished.manifest.render.sizingFloors)
        #expect(try CaptureExporter.load(finished.folder).manifest.render.sizingFloors)
        #expect(finished.manifest.target == "Area: 1240 × 620 on Test Display")
        let steps = try String(contentsOf: finished.folder.appending(path: "steps.md"), encoding: .utf8)
        #expect(steps.contains("Area: 1240 × 620 on Test Display"))
        // The 800 px frame's strip is sized for 1024 px.
        let line1 = Captions.line1(for: frame, number: 1, total: 1)
        #expect(try PNGFile.read(finished.frameURLs[0]).height
            == 400 + CaptionLayout.stripHeight(lineCount1: CaptionLayout.wrap(line1, width: 800, sizingWidth: 1024).count,
                                               width: 800, sizingWidth: 1024))
    }

    // MARK: - The area's display

    static let builtIn = DisplayInfo(id: 1, uuid: "A", name: "Built-in Retina Display",
                                     frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                     pixelSize: CGSize(width: 3024, height: 1964))
    static let ultrawide = DisplayInfo(id: 2, uuid: "B", name: "E29w-20",
                                       frame: CGRect(x: -2560, y: -200, width: 2560, height: 1080),
                                       pixelSize: CGSize(width: 2560, height: 1080))
    static let snapshot = ContentSnapshot(displays: [builtIn, ultrawide], windows: [], appBundleIDs: [])

    @Test func theAreaIsOnTheDisplayHoldingItsCentre() throws {
        let main = try SessionController.areaTarget(CGRect(x: 100, y: 50, width: 620, height: 310), in: Self.snapshot)
        #expect(main.display == Self.builtIn)
        #expect(main.target.sourceRect == CGRect(x: 100, y: 50, width: 620, height: 310))
        #expect(main.target.sourcePixels == CGSize(width: 1240, height: 620))

        let second = try SessionController.areaTarget(CGRect(x: -2000, y: 100, width: 800, height: 400), in: Self.snapshot)
        #expect(second.display == Self.ultrawide)
        #expect(second.target.screenRect == CGRect(x: -2000, y: 100, width: 800, height: 400))
        #expect(second.target.sourceRect == CGRect(x: 560, y: 300, width: 800, height: 400))
        #expect(second.target.sourcePixels == CGSize(width: 800, height: 400))
    }

    /// The area's display is gone by the time the stream starts: the recording fails, with no fallback to a whole
    /// screen, which would record more than was chosen (area design §6).
    @Test func anAreaWhoseDisplayIsGoneIsNotRecorded() {
        let onlyMain = ContentSnapshot(displays: [Self.builtIn], windows: [], appBundleIDs: [])
        #expect(throws: CaptureError.targetGone) {
            try SessionController.areaTarget(CGRect(x: -2000, y: 100, width: 800, height: 400), in: onlyMain)
        }
        #expect(throws: CaptureError.targetGone) {
            try SessionController.areaTarget(CGRect(x: 100, y: 50, width: 620, height: 310),
                                             in: ContentSnapshot(displays: [], windows: [], appBundleIDs: []))
        }
        // The display is there but the area on it is nothing.
        #expect(throws: CaptureError.targetGone) {
            try SessionController.areaTarget(CGRect(x: 100, y: 50, width: 0.2, height: 0.2), in: Self.snapshot)
        }
    }

    /// A failure of the area's display is the "Couldn't start recording" message.
    @Test func aGoneAreaShowsCouldNotStart() {
        #expect(SessionController.failure(CaptureError.targetGone) == .contentUnavailable)
        #expect(PillText.message(.couldNotStart) == "Couldn't start recording — try again")
    }

    @Test func theLogNamesTheArea() {
        let target = try? SessionController.areaTarget(CGRect(x: -2000, y: 100, width: 800, height: 400), in: Self.snapshot)
        #expect(target.map { SessionController.areaLogNote($0.target) }
            == "800×400 pt at (560, 300) of its display, 800×400 px")
    }

    // MARK: - How the pieces are joined

    @Test func theStreamTakesTheSourceRect() throws {
        let stream = try PillTextTests.sourceLines("Sources/AnnotakeCapture/CaptureStream.swift")
        #expect(stream.contains("if let sourceRect { configuration.sourceRect = sourceRect }"))
        let pipeline = try PillTextTests.sourceLines("Sources/AnnotakeApp/RecordingPipeline.swift")
        #expect(pipeline.contains("filter: filter, output: configuration.mapping.output, sourceRect: configuration.sourceRect,"))
    }

    @Test func thePickerGetsTheWholeFrameForAnArea() throws {
        let pipeline = try PillTextTests.sourceLines("Sources/AnnotakeApp/RecordingPipeline.swift")
        let rects = "let dirtyRects = Self.dirtyRects(captured.dirtyRects, output: configuration.mapping.output,"
        let start = try #require(pipeline.firstIndex(of: rects), "the frame's rects go through dirtyRects")
        #expect(pipeline[start + 1] == "trusted: configuration.trustsDirtyRects)")
        #expect(pipeline.contains("dirtyRects: dirtyRects, cursor: cursor)))"), "and the picker gets the result")
        #expect(!pipeline.contains("dirtyRects: captured.dirtyRects, cursor: cursor)))"))
        #expect(pipeline.contains("let options = configuration.renderOptions"))
    }

    /// The recording's own area decides, never the Record setting, so a settings change while the chooser is open
    /// doesn't matter.
    @Test func theControllerRecordsTheRecordingsArea() throws {
        let controller = try PillTextTests.sourceLines("Sources/AnnotakeApp/SessionController.swift")
        let start = try #require(controller.firstIndex { $0.hasPrefix("private func startCapture(_ recording: Recording)") })
        let end = try #require(controller[start...].firstIndex { $0.hasPrefix("private func stopEngine()") })
        let body = controller[start..<end]
        #expect(body.contains("if let area = recording.area {"))
        #expect(body.contains { $0.contains("try Self.areaTarget(area, in: snapshot)") })
        #expect(body.contains { $0.contains("RecordingPipeline.outputSize(sourcePixels: target.sourcePixels, settings: settings,") })
        #expect(body.contains { $0.contains("floors: target.area != nil)") })
        #expect(body.contains { $0.contains("sourceRect: target.area?.sourceRect, trustsDirtyRects: target.area == nil,") })
        #expect(body.contains { $0.contains("sizingFloors: target.area != nil),") })
        #expect(body.contains { $0.contains("AreaSelection.targetDescription(output, displayName: $0.displayName)") })
    }
}

enum ExportRoot {
    static func temporary() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "annotake-area-tests-\(UUID().uuidString)")
    }
}
