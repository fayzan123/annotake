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

    /// Rects that aren't trusted become the whole frame, whatever was reported.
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

    // MARK: - Rects that account for the frame (Checkpoint 7: area design §11.4)

    static let grid = CaptureGeometry(outputWidth: 640, outputHeight: 384, pixelsPerPoint: 1).grid

    /// A 640 × 384 frame's signature with these tiles changed from the plain one.
    static func signature(changed tiles: [Int]) -> FrameSignature {
        var signature = FrameSignature(tileCount: grid.count)
        for tile in tiles { signature.setTile(tile, to: 30) }
        return signature
    }

    static func rect(ofTile tile: Int) -> PixelRect {
        PixelRect(x: (tile % grid.columns) * grid.tileSize, y: (tile / grid.columns) * grid.tileSize,
                  width: grid.tileSize, height: grid.tileSize)
    }

    func accounts(_ reported: [PixelRect], changed: [Int], previous: FrameSignature? = signature(changed: [])) -> Bool {
        RecordingPipeline.accountsFor(reported: reported, signature: Self.signature(changed: changed),
                                      previous: previous, grid: Self.grid)
    }

    /// An area recording uses the stream's rects on a frame only when they cover every tile that changed since the
    /// frame before. Rects that are relative to the display, or in another unit, don't, and the frame is whole.
    @Test func rectsOverEveryChangedTileAccountForTheFrame() {
        #expect(accounts([Self.rect(ofTile: 45), Self.rect(ofTile: 46)], changed: [45, 46]))
        // One rect over both, and rects that cover more than changed.
        #expect(accounts([PixelRect(x: 0, y: 0, width: 640, height: 384)], changed: [45, 46]))
        #expect(accounts([Self.rect(ofTile: 45), Self.rect(ofTile: 46), Self.rect(ofTile: 200)], changed: [45]))
        // A caret: 2 px wide, inside its tile.
        let caret = PixelRect(x: Self.rect(ofTile: 45).x + 10, y: Self.rect(ofTile: 45).y, width: 2, height: 32)
        #expect(accounts([caret], changed: [45]))
    }

    @Test func rectsThatMissAChangedTileDoNot() {
        #expect(!accounts([Self.rect(ofTile: 45)], changed: [45, 46 + 40]))
        #expect(!accounts([Self.rect(ofTile: 0)], changed: [45]))
        #expect(!accounts([], changed: [45]), "nothing reported, something changed")
        // The same rects, as they would come relative to a display the area sits 546 points into.
        let shifted = [45, 46].map { tile -> PixelRect in
            var rect = Self.rect(ofTile: tile)
            rect.x += 546
            rect.y += 212
            return rect
        }
        #expect(!accounts(shifted, changed: [45, 46]))
        // Empty rects cover nothing: the first frame's one rect is 0 × 0 (Checkpoint 7's log).
        #expect(!accounts([PixelRect(x: 0, y: 0, width: 0, height: 0)], changed: [45]))
    }

    /// With no frame before it there is nothing to check against, so the first frame is whole.
    @Test func theFirstFrameIsNeverAccountedFor() {
        #expect(!accounts([PixelRect(x: 0, y: 0, width: 640, height: 384)], changed: [45], previous: nil))
        #expect(!accounts([], changed: [], previous: nil))
        // Nor is a frame of another size.
        #expect(!accounts([Self.rect(ofTile: 45)], changed: [45], previous: FrameSignature(tileCount: 12)))
    }

    /// A frame where nothing changed is accounted for by any rects, even none: there is nothing to miss.
    @Test func anUnchangedFrameIsAccountedFor() {
        #expect(accounts([], changed: []))
        #expect(accounts([Self.rect(ofTile: 3)], changed: []))
    }

    /// When the stream scales the area down, a redrawn rect's edge blends a pixel or two into the next tile. A rect
    /// whose last pixel is within 2 px of a changed tile still accounts for it; one further away doesn't.
    @Test func aRectsEdgeMayBleedTwoPixels() {
        #expect(RecordingPipeline.dirtyRectBleed == 2)
        let tile = Self.rect(ofTile: 45)   // x 160..<192
        let near = PixelRect(x: tile.x - 40, y: tile.y, width: 39, height: 32)      // last pixel 158: 2 px from 160
        let far = PixelRect(x: tile.x - 40, y: tile.y, width: 38, height: 32)       // last pixel 157: 3 px from 160
        #expect(accounts([near], changed: [45]))
        #expect(!accounts([far], changed: [45]))
    }

    /// Frames run through the picker as the pipeline runs them: each frame's reported rects are checked against the
    /// frame, then go through `RecordingPipeline.dirtyRects`.
    struct Run {
        var scene: SyntheticScene
        var live: LiveSession
        let output: OutputSize
        let trusted: Bool
        private var previous: FrameSignature?

        init(width: Int = 640, height: Int = 384, trusted: Bool) {
            scene = SyntheticScene(width: width, height: height)
            live = LiveSession(geometry: scene.geometry, initialContext: FrameContext(app: "TestApp", window: "Main"),
                               contextSource: .focus)
            output = OutputSize(width: width, height: height)
            self.trusted = trusted
        }

        /// The next frame at `time`, after the ticks before it. `trusted` is the recording's own setting: false for
        /// an area, whose rects are used only on frames they account for.
        mutating func send(at time: TimeInterval, set changes: [Int: UInt8], reported: [PixelRect]) {
            _ = live.advance(to: time - 0.01)
            let frame = scene.frame(at: time, set: changes, cursor: nil)
            let accounted = !trusted && RecordingPipeline.accountsFor(
                reported: reported, signature: frame.signature, previous: previous, grid: scene.geometry.grid)
            previous = frame.signature
            _ = live.receive(FrameSample(
                index: frame.index, time: frame.time, signature: frame.signature,
                dirtyRects: RecordingPipeline.dirtyRects(reported, output: output, trusted: trusted || accounted),
                cursor: nil))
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
    /// the rects feed is motion. An area recording finds the wrong rects out, since they don't cover what changed,
    /// takes the whole frame, sees the panel moving, waits for it to settle, and keeps it open. (The plan expected
    /// the trusting run to miss the change; it keeps a wrong frame instead.)
    @Test func anAreaRecordingWaitsForTheChangeItsDirtyRectsMissed() {
        #expect(pickedWhileAPanelOpens(trusted: false) == [0, 10])
        // The same scene with the stream's rects trusted blindly sees no motion, and keeps the panel half open:
        // frame 6. That is what proves the test.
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
    /// covers. The stream reports it as it does on a screen, a thin, tall rect, moved by `offset`: zero when the
    /// rects are relative to the area, the area's place on its display when they're relative to that. Returns how
    /// many frames are picked.
    func pickedWhileACaretBlinks(width: Int, height: Int, tiles: [Int], trusted: Bool,
                                 offset: (x: Int, y: Int) = (0, 0)) -> Int {
        var run = Run(width: width, height: height, trusted: trusted)
        let caret = tiles.map { tile -> PixelRect in
            let rect = run.scene.rect(ofTile: tile)
            return PixelRect(x: rect.x + 10 + offset.x, y: rect.y + offset.y, width: 2, height: rect.height)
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

    /// The picker knows a caret by its thin, tall dirty rect. An area recording's rects are relative to the area
    /// (Checkpoint 7's log), so they account for the blink, the picker gets them, and a caret adds no frame, however
    /// small the area: only the start frame is kept. Before Checkpoint 7 the whole frame was dirty on every frame,
    /// and these counts were 4, 20, 1, and 4.
    @Test func aBlinkingCaretAddsNoFramesToAnAreaRecording() {
        // 416 × 224 px: a single form field. The caret covers one tile, then two.
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20], trusted: false) == 1)
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20, 33], trusted: false) == 1)
        #expect(pickedWhileACaretBlinks(width: 800, height: 400, tiles: [20], trusted: false) == 1)
        #expect(pickedWhileACaretBlinks(width: 800, height: 400, tiles: [20, 45], trusted: false) == 1)
        // As on a screen or window recording, which trusts the rects outright.
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20, 33], trusted: true) == 1)
    }

    /// If macOS ever reports the rects relative to the display, they don't account for the blink, every frame is
    /// whole, and the recording is no worse than before the rects were used: the caret adds frames in a small area,
    /// and no change is missed.
    @Test func rectsRelativeToTheDisplayFallBackToTheWholeFrame() {
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20, 33], trusted: false, offset: (546, 212)) == 20)
        #expect(pickedWhileACaretBlinks(width: 416, height: 224, tiles: [20], trusted: false, offset: (64, 64)) == 4)
    }

    /// The log says, for the first frames, what the stream reported and whether the picker got it.
    @Test func theFirstFramesRawDirtyRectsAreLogged() {
        #expect(RecordingPipeline.areaDirtyRectsLine(
            frame: 3, rects: [PixelRect(x: 10, y: 20, width: 300, height: 40), PixelRect(x: 0, y: 0, width: 1240, height: 620)],
            used: true)
            == "area dirty rects: frame 3: 300×40 at (10, 20), 1240×620 at (0, 0); used")
        #expect(RecordingPipeline.areaDirtyRectsLine(frame: 0, rects: [], used: false)
            == "area dirty rects: frame 0: none; whole frame")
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

    @Test func thePickerGetsOnlyRectsTheFrameBearsOut() throws {
        let pipeline = try PillTextTests.sourceLines("Sources/AnnotakeApp/RecordingPipeline.swift")
        let check = try #require(pipeline.firstIndex(of: "let accounted = !configuration.trustsDirtyRects && Self.accountsFor("),
                                 "an area's rects are checked against the frame")
        #expect(pipeline[check + 1] == "reported: captured.dirtyRects, signature: signature, previous: previousSignature,")
        let remember = try #require(pipeline.firstIndex(of: "previousSignature = signature"))
        let rects = "let dirtyRects = Self.dirtyRects(captured.dirtyRects, output: configuration.mapping.output,"
        let start = try #require(pipeline.firstIndex(of: rects), "the frame's rects go through dirtyRects")
        #expect(pipeline[start + 1] == "trusted: configuration.trustsDirtyRects || accounted)")
        #expect(check < remember && remember < start, "checked against the frame before, then remembered")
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
