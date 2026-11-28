import AppKit
@testable import AnnotakeApp
import AnnotakeCore
import AnnotakeExport
import Carbon.HIToolbox
import Foundation
import Testing

@MainActor
struct FilmstripKeysTests {
    static let title = "2026-10-11 at 09.30.00 · 10 frames"

    /// Frames 1–10, in a filmstrip narrower than they are, laid out.
    private func filmstrip(frames: Int = 10) -> FilmstripView {
        let view = FilmstripView(frame: CGRect(x: 0, y: 0, width: 600, height: FilmstripView.height))
        view.title = Self.title
        view.strip.tiles = (1...frames).map {
            FilmstripTile(frameIndex: $0, url: URL(fileURLWithPath: "/"), caption: "", image: nil, aspect: 1.32)
        }
        view.strip.selection = FilmstripSelection(frameIndices: Array(1...frames))
        view.layoutSubtreeIfNeeded()
        return view
    }

    private func press(_ keyCode: Int, on responder: NSResponder, repeat isARepeat: Bool = false) {
        responder.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                                 isARepeat: isARepeat, keyCode: UInt16(keyCode))!)
    }

    private func click(_ strip: FilmstripStripView, at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: strip.convert(point, to: nil), modifierFlags: [],
                                           timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1,
                                           pressure: 1)!
            type == .leftMouseDown ? strip.mouseDown(with: event) : strip.mouseUp(with: event)
        }
    }

    @Test func arrowsMoveTheRingAndStopAtTheEnds() {
        let strip = filmstrip().strip
        #expect(strip.selection.current == 0)
        press(kVK_LeftArrow, on: strip)
        #expect(strip.selection.current == 0)
        for _ in 0..<12 { press(kVK_RightArrow, on: strip) }
        #expect(strip.selection.current == 9)
        press(kVK_LeftArrow, on: strip)
        #expect(strip.selection.current == 8)
    }

    @Test(arguments: [kVK_Delete, kVK_ForwardDelete])
    func deleteRemovesTheCurrentFrameAndRestoresIt(key: Int) {
        let strip = filmstrip().strip
        press(kVK_RightArrow, on: strip)
        press(key, on: strip)
        #expect(strip.selection.removed == [2])
        press(key, on: strip)
        #expect(strip.selection.removed == [])
    }

    @Test func holdingDeleteDoesNotFlipTheFrameBack() {
        let strip = filmstrip().strip
        press(kVK_Delete, on: strip)
        press(kVK_Delete, on: strip, repeat: true)
        #expect(strip.selection.removed == [1])
    }

    @Test func deleteKeepsTheLastFrame() {
        let strip = filmstrip(frames: 2).strip
        press(kVK_Delete, on: strip)
        press(kVK_RightArrow, on: strip)
        press(kVK_Delete, on: strip)
        #expect(strip.selection.removed == [1])
    }

    @Test func aClickOnAFrameShowsItFullScreen() {
        let strip = filmstrip().strip
        var shown = 0
        strip.onShowFrame = { shown += 1 }
        let third = strip.tileRects()[2]
        click(strip, at: CGPoint(x: third.midX, y: third.midY))
        #expect(shown == 1)
        #expect(strip.selection.current == 2)
        #expect(strip.selection.removed == [])
    }

    @Test func aClickOnItsCrossRemovesAFrame() {
        let strip = filmstrip().strip
        var shown = 0
        strip.onShowFrame = { shown += 1 }
        let cross = strip.closeRect(for: strip.tileRects()[2])
        click(strip, at: CGPoint(x: cross.midX, y: cross.midY))
        #expect(strip.selection.removed == [3])
        #expect(shown == 0)
    }

    @Test func aRemovedFrameComesBackFromRestoreAndShowsFromElsewhere() {
        let strip = filmstrip().strip
        var shown = 0
        strip.onShowFrame = { shown += 1 }
        press(kVK_Delete, on: strip)
        let first = strip.tileRects()[0]
        click(strip, at: CGPoint(x: first.minX + 10, y: first.maxY - 10))
        #expect(shown == 1)
        #expect(strip.selection.removed == [1])
        let restore = strip.restoreRect(for: first)
        click(strip, at: CGPoint(x: restore.midX, y: restore.midY))
        #expect(strip.selection.removed == [])
        #expect(shown == 1)
    }

    @Test func spaceShowsTheCurrentFrameFullScreen() {
        let strip = filmstrip().strip
        var shown = 0
        strip.onShowFrame = { shown += 1 }
        press(kVK_Space, on: strip)
        #expect(shown == 1)
    }

    @Test func theStripScrollsToKeepTheRingInView() {
        let view = filmstrip()
        for _ in 0..<6 { press(kVK_RightArrow, on: view.strip) }
        #expect(view.scrollView.contentView.bounds.minX > 0)
        #expect(view.scrollView.contentView.bounds.contains(view.strip.tileRects()[6]))
        for _ in 0..<6 { press(kVK_LeftArrow, on: view.strip) }
        #expect(view.scrollView.contentView.bounds.minX == 0)
    }

    @Test func theHeaderCountsTheFramesToRemove() {
        let view = filmstrip()
        #expect(view.heading == Self.title)
        press(kVK_Delete, on: view.strip)
        press(kVK_RightArrow, on: view.strip)
        press(kVK_Delete, on: view.strip)
        #expect(view.heading == "2026-10-11 at 09.30.00 · 10 frames · 2 to remove")
    }

    @Test func keysGoToTheStripWhenTheFilmstripOpens() {
        let view = filmstrip()
        let panel = FilmstripController.makePanel(view, frame: view.frame)
        #expect(panel.firstResponder === view.strip)
    }

    @Test(arguments: [kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape])
    func returnAndEscapeCloseTheFilmstrip(key: Int) {
        let view = filmstrip()
        let panel = FilmstripController.makePanel(view, frame: view.frame)
        var closed = 0
        panel.onClose = { closed += 1 }
        press(key, on: view.strip)
        #expect(closed == 1)
    }

    // MARK: - Crops (spec §3.4)

    static let rect = PixelRect(x: 400, y: 200, width: 500, height: 300)

    @Test func headerCountsCrops() {
        let view = filmstrip(frames: 20)
        view.title = "2026-10-11 at 09.30.00 · 20 frames"
        view.strip.selection.setCrop(Self.rect, for: 4)
        view.strip.selection.setCrop(Self.rect, for: 5)
        #expect(view.heading == "2026-10-11 at 09.30.00 · 20 frames · 2 to crop")
        for index in [1, 2, 3] { view.strip.selection.toggle(index) }
        #expect(view.heading == "2026-10-11 at 09.30.00 · 20 frames · 3 to remove · 2 to crop")
        view.strip.selection.resetCrop(4)
        view.strip.selection.resetCrop(5)
        #expect(view.heading == "2026-10-11 at 09.30.00 · 20 frames · 3 to remove")
    }

    @Test func aTileWithACropChangeIsMarked() {
        let strip = filmstrip().strip
        #expect((0..<10).allSatisfy { !strip.showsCropMark(at: $0) })
        strip.selection.setCrop(Self.rect, for: 3)
        #expect((0..<10).map { strip.showsCropMark(at: $0) } == [false, false, true] + Array(repeating: false, count: 7))
        // In the corner away from the ✕, and on the frame.
        let tile = strip.tileRects()[2]
        let mark = strip.cropMarkRect(for: tile)
        #expect(tile.contains(mark))
        #expect(!mark.intersects(strip.closeRect(for: tile)))
        // A removed frame shows Restore, not the mark.
        strip.selection.toggle(3)
        #expect(!strip.showsCropMark(at: 2))
    }

    @Test func aPendingResetIsMarkedToo() {
        let view = filmstrip()
        view.strip.selection = FilmstripSelection(frameIndices: Array(1...10), savedCrops: [2: Self.rect])
        #expect(!view.strip.showsCropMark(at: 1))   // a crop the capture already has is no change
        view.strip.selection.resetCrop(2)
        #expect(view.strip.showsCropMark(at: 1))
        #expect(view.heading == "2026-10-11 at 09.30.00 · 10 frames · 1 to crop")
    }

    @Test func theHintSaysWhereToCrop() {
        #expect(FilmstripView.hint.hasPrefix("Click a frame or press Space to see it full screen and crop it · "))
    }

    // MARK: - Closing applies the edits

    /// A filmstrip for a real capture in a temp folder, adopted by a controller without showing its panel.
    private func openFilmstrip(_ capture: FinishedCapture) -> (FilmstripController, FilmstripView) {
        let view = FilmstripView(frame: CGRect(x: 0, y: 0, width: 800, height: FilmstripView.height))
        FilmstripController.configure(view, capture: capture)
        let controller = FilmstripController()
        controller.adopt(view, panel: FilmstripController.makePanel(view, frame: view.frame), capture: capture, cardID: 7)
        return (controller, view)
    }

    /// Closes the filmstrip and waits for the capture its edit leaves.
    private func closeAndWait(_ controller: FilmstripController) async -> (capture: FinishedCapture, cardID: Int) {
        await withCheckedContinuation { continuation in
            controller.onTrimmed = { capture, id in continuation.resume(returning: (capture, id)) }
            controller.close()
        }
    }

    /// Review focus: crops and removals in one close. The folder ends as CaptureExporter.edit leaves it.
    @Test func closingAppliesCropsAndRemovalsTogether() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "annotake-filmstrip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let capture = try CropEditingTests.capture(frameIndices: [0, 1, 2, 5], in: root)
        let (controller, view) = openFilmstrip(capture)
        var saving: [Int] = []
        controller.onTrimStarted = { saving.append($0) }
        #expect(controller.openCardID == 7)

        view.strip.selection.toggle(1)
        view.strip.selection.setCrop(Self.rect, for: 2)
        let (edited, cardID) = await closeAndWait(controller)

        #expect(saving == [7])   // the card shows "Saving…" meanwhile, as for removals
        #expect(cardID == 7)
        #expect(controller.openCardID == nil)
        #expect(edited.manifest.result.frames.map(\.frameIndex) == [0, 2, 5])
        #expect(edited.manifest.crops == [2: Self.rect])
        #expect(edited.manifest.removed.map(\.frameIndex) == [1])
        let pngs = try FileManager.default.contentsOfDirectory(atPath: capture.folder.path).filter { $0.hasSuffix(".png") }.sorted()
        #expect(pngs == ["01_0m00s.png", "02_0m02s.png", "03_0m05s.png"])
        #expect(try edited.frameURLs.map { try PNGFile.read($0).width } == [1000, 500, 1000])
        #expect(FileManager.default.fileExists(atPath: capture.folder.appending(path: ".raw/removed/frame-000001.png").path))
        #expect(try CaptureExporter.load(capture.folder) == edited)
    }

    @Test func closingWithOnlyACropAppliesIt() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "annotake-filmstrip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let capture = try CropEditingTests.capture(frameIndices: [0, 1, 2], in: root)
        let (controller, view) = openFilmstrip(capture)
        view.strip.selection.setCrop(Self.rect, for: 0)
        view.strip.selection.applyCropToAll(from: 0)
        view.strip.selection.resetCrop(2)
        let (edited, _) = await closeAndWait(controller)
        #expect(edited.manifest.crops == [0: Self.rect, 1: Self.rect])
        #expect(try edited.frameURLs.map { try PNGFile.read($0).width } == [500, 500, 1000])

        // Reopened, the crops are the capture's own: resetting one and closing puts that frame back.
        let (again, reopened) = openFilmstrip(edited)
        #expect(reopened.strip.selection.cropCount == 0)
        #expect(reopened.strip.tiles[0].renderedCrop == Self.rect)
        reopened.strip.selection.resetCrop(0)
        let (reset, _) = await closeAndWait(again)
        #expect(reset.manifest.crops == [1: Self.rect])
        #expect(try reset.frameURLs.map { try PNGFile.read($0).width } == [1000, 500, 1000])
    }

    @Test func closingWithNothingChangedLeavesTheCaptureAlone() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "annotake-filmstrip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let capture = try CropEditingTests.capture(frameIndices: [0, 1, 2], in: root)
        let (controller, view) = openFilmstrip(capture)
        var saving = 0, trimmed = 0
        controller.onTrimStarted = { _ in saving += 1 }
        controller.onTrimmed = { _, _ in trimmed += 1 }
        // A crop set and then reset is no change.
        view.strip.selection.setCrop(Self.rect, for: 1)
        view.strip.selection.resetCrop(1)
        controller.close()
        #expect(saving == 0 && trimmed == 0)
        #expect(controller.openCardID == nil)
    }

    /// A failed edit leaves the capture as it was, and the card gets it back.
    @Test func aFailedEditGivesTheCardItsCaptureBack() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "annotake-filmstrip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let capture = try CropEditingTests.capture(frameIndices: [0, 1, 2], in: root)
        let (controller, view) = openFilmstrip(capture)
        try FileManager.default.removeItem(at: capture.rawFrameURL(frameIndex: 2))
        view.strip.selection.setCrop(Self.rect, for: 1)
        let (after, _) = await closeAndWait(controller)
        #expect(after == capture)
        #expect(try CaptureExporter.load(capture.folder) == capture)
    }
}
