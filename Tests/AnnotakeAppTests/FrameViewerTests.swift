import AppKit
@testable import AnnotakeApp
import AnnotakeCore
import Carbon.HIToolbox
import Testing

@MainActor
struct FrameViewerTests {
    /// Frames 1–5, 3:2, in a filmstrip, and its full-screen view on a 1440 × 900 screen.
    private func viewer() -> (filmstrip: FilmstripView, viewer: FrameViewerView) {
        let filmstrip = FilmstripView(frame: CGRect(x: 0, y: 0, width: 600, height: FilmstripView.height))
        filmstrip.strip.tiles = (1...5).map {
            FilmstripTile(frameIndex: $0, url: URL(fileURLWithPath: "/"), caption: "\($0)/5", image: nil, aspect: 1.5)
        }
        filmstrip.strip.selection = FilmstripSelection(frameIndices: Array(1...5))
        filmstrip.layoutSubtreeIfNeeded()
        let viewer = FrameViewerView(strip: filmstrip.strip)
        viewer.frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        return (filmstrip, viewer)
    }

    private func press(_ keyCode: Int, on responder: NSResponder) {
        responder.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                                 isARepeat: false, keyCode: UInt16(keyCode))!)
    }

    private func click(_ view: NSView, at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                                           timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1,
                                           pressure: 1)!
            type == .leftMouseDown ? view.mouseDown(with: event) : view.mouseUp(with: event)
        }
    }

    private func middle(_ rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    @Test func arrowsFlipThroughTheFramesAndTheRingFollows() {
        let (filmstrip, viewer) = viewer()
        press(kVK_RightArrow, on: viewer)
        press(kVK_RightArrow, on: viewer)
        #expect(filmstrip.strip.selection.current == 2)
        press(kVK_LeftArrow, on: viewer)
        #expect(filmstrip.strip.selection.current == 1)
    }

    @Test func deleteRemovesTheFrameOnScreenAndRestoresIt() {
        let (filmstrip, viewer) = viewer()
        press(kVK_RightArrow, on: viewer)
        press(kVK_Delete, on: viewer)
        #expect(filmstrip.strip.selection.removed == [2])
        press(kVK_Delete, on: viewer)
        #expect(filmstrip.strip.selection.removed == [])
    }

    @Test(arguments: [kVK_Escape, kVK_Space])
    func escapeAndSpaceGoBack(key: Int) {
        let (_, viewer) = viewer()
        var back = 0
        var done = 0
        viewer.onBack = { back += 1 }
        viewer.onDone = { done += 1 }
        press(key, on: viewer)
        #expect(back == 1)
        #expect(done == 0)
    }

    @Test(arguments: [kVK_Return, kVK_ANSI_KeypadEnter])
    func returnAppliesTheRemovals(key: Int) {
        let (_, viewer) = viewer()
        var back = 0
        var done = 0
        viewer.onBack = { back += 1 }
        viewer.onDone = { done += 1 }
        press(key, on: viewer)
        #expect(done == 1)
        #expect(back == 0)
    }

    @Test func theSideButtonsFlip() {
        let (filmstrip, viewer) = viewer()
        click(viewer, at: middle(viewer.nextRect))
        click(viewer, at: middle(viewer.nextRect))
        #expect(filmstrip.strip.selection.current == 2)
        click(viewer, at: middle(viewer.previousRect))
        #expect(filmstrip.strip.selection.current == 1)
    }

    @Test func theCrossAndTheBackdropGoBack() {
        let (_, viewer) = viewer()
        var back = 0
        viewer.onBack = { back += 1 }
        click(viewer, at: middle(viewer.closeRect))
        #expect(back == 1)
        click(viewer, at: CGPoint(x: viewer.bounds.midX, y: viewer.bounds.maxY - 8))
        #expect(back == 2)
    }

    @Test func aClickOnTheFrameItselfDoesNothing() {
        let (filmstrip, viewer) = viewer()
        var back = 0
        var done = 0
        viewer.onBack = { back += 1 }
        viewer.onDone = { done += 1 }
        click(viewer, at: CGPoint(x: viewer.imageRect.minX + 20, y: viewer.imageRect.minY + 20))
        #expect(back == 0)
        #expect(done == 0)
        #expect(filmstrip.strip.selection.current == 0)
        #expect(filmstrip.strip.selection.removed == [])
    }

    @Test func aRemovedFrameComesBackFromRestore() {
        let (filmstrip, viewer) = viewer()
        press(kVK_Delete, on: viewer)
        click(viewer, at: middle(viewer.restoreRect))
        #expect(filmstrip.strip.selection.removed == [])
    }

    @Test func theFrameIsAsLargeAsFitsAtItsShape() {
        let (_, viewer) = viewer()
        let rect = viewer.imageRect
        #expect(abs(rect.width / rect.height - 1.5) < 0.01)
        #expect(rect.minX >= FrameViewerView.sideRoom && rect.maxX <= viewer.bounds.maxX - FrameViewerView.sideRoom)
        #expect(rect.minY >= FrameViewerView.topRoom && rect.maxY <= viewer.bounds.maxY - FrameViewerView.bottomRoom)
        // Height is the limit on a 1440 × 900 screen, so the frame fills it.
        #expect(rect.height == viewer.bounds.height - FrameViewerView.topRoom - FrameViewerView.bottomRoom)
    }

    @Test func theViewerTakesTheKeysAboveTheFilmstrip() {
        let (filmstrip, viewer) = viewer()
        let panel = FilmstripController.makeViewerPanel(viewer, frame: viewer.frame)
        #expect(panel.firstResponder === viewer)
        let filmstripPanel = FilmstripController.makePanel(filmstrip, frame: filmstrip.frame)
        #expect(panel.level.rawValue > filmstripPanel.level.rawValue)
    }

    // MARK: - Cropping (spec §3.4)

    /// Frames 1–5 of a 1500 × 900 recording, each rendered with a 100 px caption strip, full screen on 1440 × 900.
    /// `savedCrops` are crops the capture already has; those frames' PNGs show only the crop.
    private func cropViewer(savedCrops: [Int: PixelRect] = [:]) -> (filmstrip: FilmstripView, viewer: FrameViewerView) {
        let filmstrip = FilmstripView(frame: CGRect(x: 0, y: 0, width: 600, height: FilmstripView.height))
        filmstrip.title = "2026-10-11 at 09.30.00 · 5 frames"
        filmstrip.strip.tiles = (1...5).map { index in
            let crop = savedCrops[index]
            let rendered = crop.map { CGSize(width: $0.width, height: $0.height + 100) } ?? CGSize(width: 1500, height: 1000)
            return FilmstripTile(frameIndex: index, url: URL(fileURLWithPath: "/"), caption: "\(index)/5", image: nil,
                                 aspect: rendered.width / rendered.height, renderedSize: rendered, stripHeight: 100,
                                 frameSize: CGSize(width: 1500, height: 900), renderedCrop: crop)
        }
        filmstrip.strip.selection = FilmstripSelection(frameIndices: Array(1...5), savedCrops: savedCrops)
        filmstrip.layoutSubtreeIfNeeded()
        let viewer = FrameViewerView(strip: filmstrip.strip)
        viewer.frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        return (filmstrip, viewer)
    }

    private func mouse(_ type: NSEvent.EventType, _ view: NSView, at point: CGPoint) {
        let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                                       timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1,
                                       pressure: 1)!
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseUp(with: event)
        }
    }

    /// Down, a drag through the midpoint, and up.
    private func drag(_ view: NSView, from start: CGPoint, to end: CGPoint) {
        mouse(.leftMouseDown, view, at: start)
        mouse(.leftMouseDragged, view, at: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2))
        mouse(.leftMouseDragged, view, at: end)
        mouse(.leftMouseUp, view, at: end)
    }

    private func press(_ character: String, keyCode: Int, flags: NSEvent.ModifierFlags = [], on responder: NSResponder) {
        responder.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                                 windowNumber: 0, context: nil, characters: character,
                                                 charactersIgnoringModifiers: character, isARepeat: false,
                                                 keyCode: UInt16(keyCode))!)
    }

    /// A point on the frame, `dx` and `dy` points from the top-left corner of its screen area.
    private func onFrame(_ viewer: FrameViewerView, _ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: viewer.imageRect.minX + dx, y: viewer.imageRect.minY + dy)
    }

    @Test func dragOnTheFrameSetsItsCrop() throws {
        let (filmstrip, viewer) = cropViewer()
        var back = 0, done = 0
        viewer.onBack = { back += 1 }
        viewer.onDone = { done += 1 }
        #expect(filmstrip.strip.selection.cropCount == 0)

        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))

        let crop = try #require(filmstrip.strip.selection.crop(for: 1))
        #expect(filmstrip.strip.selection.cropCount == 1)
        // 1500 px across 1182 pt: about 1.27 px per point.
        let scale = 1500 / viewer.imageRect.width
        #expect(abs(CGFloat(crop.x) - 100 * scale) <= 1 && abs(CGFloat(crop.y) - 100 * scale) <= 1)
        #expect(abs(CGFloat(crop.width) - 500 * scale) <= 2 && abs(CGFloat(crop.height) - 300 * scale) <= 2)
        // The viewer stays open, on the same frame, with nothing removed.
        #expect(back == 0 && done == 0)
        #expect(filmstrip.strip.selection.current == 0)
        #expect(filmstrip.strip.selection.removed == [])
        // Only this frame.
        #expect(filmstrip.strip.selection.crop(for: 2) == nil)
    }

    @Test func draggingAgainReplacesTheCrop() throws {
        let (filmstrip, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        let first = try #require(filmstrip.strip.selection.crop(for: 1))
        drag(viewer, from: onFrame(viewer, 300, 200), to: onFrame(viewer, 900, 600))
        let second = try #require(filmstrip.strip.selection.crop(for: 1))
        #expect(second != first)
        #expect(filmstrip.strip.selection.cropCount == 1)
    }

    /// Review focus: a drag that runs right to left and ends outside the frame is normalized and clamped to
    /// the screen area, never into the caption strip.
    @Test func aBackwardDragThatLeavesTheFrameIsClamped() throws {
        let (filmstrip, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 600, 400), to: CGPoint(x: -50, y: -50))
        let up = try #require(filmstrip.strip.selection.crop(for: 1))
        #expect(up.x == 0 && up.y == 0)

        drag(viewer, from: onFrame(viewer, 600, 400), to: CGPoint(x: 5000, y: 5000))
        let down = try #require(filmstrip.strip.selection.crop(for: 1))
        #expect(down.x + down.width == 1500)
        #expect(down.y + down.height == 900)   // the frame's last row: the caption strip is never part of a crop
    }

    @Test func clickOnTheFrameStillDoesNothing() {
        let (filmstrip, viewer) = cropViewer()
        var back = 0, done = 0
        viewer.onBack = { back += 1 }
        viewer.onDone = { done += 1 }
        // A press that moves 3 pt is still a click.
        mouse(.leftMouseDown, viewer, at: onFrame(viewer, 200, 200))
        mouse(.leftMouseDragged, viewer, at: onFrame(viewer, 202, 202))
        mouse(.leftMouseUp, viewer, at: onFrame(viewer, 202, 202))
        #expect(back == 0 && done == 0)
        #expect(filmstrip.strip.selection.cropCount == 0)
        #expect(filmstrip.strip.selection.current == 0)
        #expect(filmstrip.strip.selection.removed == [])
        #expect(viewer.selectionRect == nil)
    }

    @Test func clickOnTheBackdropStillGoesBack() {
        let (filmstrip, viewer) = cropViewer()
        var back = 0
        viewer.onBack = { back += 1 }
        let point = CGPoint(x: viewer.bounds.midX, y: viewer.bounds.maxY - 8)
        mouse(.leftMouseDown, viewer, at: point)
        mouse(.leftMouseDragged, viewer, at: CGPoint(x: point.x + 2, y: point.y))
        mouse(.leftMouseUp, viewer, at: CGPoint(x: point.x + 2, y: point.y))
        #expect(back == 1)
        #expect(filmstrip.strip.selection.cropCount == 0)
    }

    @Test func dragFromTheBackdropDoesNotCropOrClose() {
        let (filmstrip, viewer) = cropViewer()
        var back = 0, done = 0
        viewer.onBack = { back += 1 }
        viewer.onDone = { done += 1 }
        drag(viewer, from: CGPoint(x: 20, y: viewer.bounds.midY + 200), to: onFrame(viewer, 600, 400))
        #expect(back == 0 && done == 0)
        #expect(filmstrip.strip.selection.cropCount == 0)
        // From the caption strip under the frame, too.
        drag(viewer, from: CGPoint(x: viewer.imageRect.midX, y: viewer.imageRect.maxY - 10), to: onFrame(viewer, 100, 100))
        #expect(back == 0 && done == 0)
        #expect(filmstrip.strip.selection.cropCount == 0)
    }

    /// A drag never triggers the click actions, wherever it ends.
    @Test func aDragThatEndsOnAButtonDoesNotPressIt() {
        let (filmstrip, viewer) = cropViewer()
        var back = 0
        viewer.onBack = { back += 1 }
        drag(viewer, from: onFrame(viewer, 100, 100), to: middle(viewer.nextRect))
        #expect(filmstrip.strip.selection.current == 0)
        drag(viewer, from: onFrame(viewer, 100, 100), to: middle(viewer.closeRect))
        #expect(back == 0)
        #expect(filmstrip.strip.selection.cropCount == 1)
    }

    @Test func aSelectionTooSmallLeavesThingsAsTheyWere() throws {
        let (filmstrip, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 200, 150))   // about 127 × 63 px
        #expect(filmstrip.strip.selection.cropCount == 0)
        #expect(viewer.selectionRect == nil)

        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        let crop = try #require(filmstrip.strip.selection.crop(for: 1))
        drag(viewer, from: onFrame(viewer, 300, 300), to: onFrame(viewer, 350, 320))
        #expect(filmstrip.strip.selection.crop(for: 1) == crop)
    }

    @Test func theSelectionShowsWhileDraggingAndAtRest() throws {
        let (_, viewer) = cropViewer()
        mouse(.leftMouseDown, viewer, at: onFrame(viewer, 100, 100))
        #expect(viewer.selectionRect == nil)
        mouse(.leftMouseDragged, viewer, at: onFrame(viewer, 400, 300))
        let live = try #require(viewer.selectionRect)
        #expect(live == CGRect(x: viewer.imageRect.minX + 100, y: viewer.imageRect.minY + 100, width: 300, height: 200))
        // No buttons until the drag ends.
        #expect(viewer.applyAllRect == nil && viewer.resetRect == nil)
        mouse(.leftMouseDragged, viewer, at: onFrame(viewer, 600, 400))
        mouse(.leftMouseUp, viewer, at: onFrame(viewer, 600, 400))

        let rest = try #require(viewer.selectionRect)
        #expect(abs(rest.minX - (viewer.imageRect.minX + 100)) <= 1 && abs(rest.width - 500) <= 1)
        #expect(abs(rest.minY - (viewer.imageRect.minY + 100)) <= 1 && abs(rest.height - 300) <= 1)
    }

    @Test func aKeyAppliesToAllFrames() throws {
        let (filmstrip, viewer) = cropViewer()
        press(kVK_RightArrow, on: viewer)
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        let crop = try #require(filmstrip.strip.selection.crop(for: 2))

        press("a", keyCode: kVK_ANSI_A, on: viewer)
        #expect((1...5).map { filmstrip.strip.selection.crop(for: $0) } == Array(repeating: crop, count: 5))
        #expect(filmstrip.strip.selection.cropCount == 5)
        #expect(filmstrip.strip.selection.current == 1)

        // One frame can then be cropped differently.
        press(kVK_RightArrow, on: viewer)
        drag(viewer, from: onFrame(viewer, 300, 200), to: onFrame(viewer, 900, 600))
        #expect(filmstrip.strip.selection.crop(for: 3) != crop)
        #expect(filmstrip.strip.selection.crop(for: 2) == crop)
    }

    @Test func aKeyOnAFrameWithNoCropDoesNothing() {
        let (filmstrip, viewer) = cropViewer()
        press("a", keyCode: kVK_ANSI_A, on: viewer)
        #expect(filmstrip.strip.selection.cropCount == 0)
    }

    @Test func rKeyResets() {
        let (filmstrip, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        #expect(filmstrip.strip.selection.cropCount == 1)
        press("r", keyCode: kVK_ANSI_R, on: viewer)
        #expect(filmstrip.strip.selection.cropCount == 0)
        #expect(filmstrip.strip.selection.crop(for: 1) == nil)
        #expect(viewer.selectionRect == nil)
    }

    /// The key is read by its letter when the event has one, so A is A on any keyboard layout.
    @Test func theLetterCountsNotItsPlaceOnTheKeyboard() {
        let (filmstrip, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        press("q", keyCode: kVK_ANSI_A, on: viewer)        // AZERTY's Q, where QWERTY has A
        #expect(filmstrip.strip.selection.cropCount == 1)
        press("a", keyCode: kVK_ANSI_Q, on: viewer)        // AZERTY's A
        #expect(filmstrip.strip.selection.cropCount == 5)
        press("R", keyCode: kVK_ANSI_R, flags: .shift, on: viewer)
        #expect(filmstrip.strip.selection.cropCount == 4)
    }

    @Test func commandAIsNotACrop() {
        let (filmstrip, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        press("a", keyCode: kVK_ANSI_A, flags: .command, on: viewer)
        #expect(filmstrip.strip.selection.cropCount == 1)
        press("r", keyCode: kVK_ANSI_R, flags: .command, on: viewer)
        #expect(filmstrip.strip.selection.cropCount == 1)
    }

    @Test func buttonsAppearOnlyWithACrop() throws {
        let (filmstrip, viewer) = cropViewer()
        #expect(viewer.applyAllRect == nil)
        #expect(viewer.resetRect == nil)
        // Where the buttons would be, a click on the frame still does nothing.
        click(viewer, at: CGPoint(x: viewer.imageRect.midX, y: viewer.imageRect.minY + 430))
        #expect(filmstrip.strip.selection.cropCount == 0)

        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        let applyAll = try #require(viewer.applyAllRect)
        let reset = try #require(viewer.resetRect)
        #expect(!applyAll.intersects(reset))
        // Under the selection, not over it, and on the frame.
        let selection = try #require(viewer.selectionRect)
        #expect(applyAll.minY >= selection.maxY && reset.minY >= selection.maxY)
        #expect(viewer.imageRect.contains(applyAll) && viewer.imageRect.contains(reset))

        click(viewer, at: middle(applyAll))
        #expect(filmstrip.strip.selection.cropCount == 5)
        click(viewer, at: middle(try #require(viewer.resetRect)))
        #expect(filmstrip.strip.selection.cropCount == 4)
        #expect(filmstrip.strip.selection.crop(for: 1) == nil)
        #expect(viewer.applyAllRect == nil && viewer.resetRect == nil)

        // The next frame got the crop from Apply to all, so it has the buttons.
        press(kVK_RightArrow, on: viewer)
        #expect(viewer.applyAllRect != nil && viewer.resetRect != nil)
    }

    /// A selection that reaches the bottom of the frame leaves no room under it: the buttons go inside.
    @Test func buttonsGoInsideASelectionThatTouchesTheBottom() throws {
        let (_, viewer) = cropViewer()
        drag(viewer, from: onFrame(viewer, 100, 100), to: CGPoint(x: viewer.imageRect.minX + 700, y: 5000))
        let selection = try #require(viewer.selectionRect)
        let applyAll = try #require(viewer.applyAllRect)
        let reset = try #require(viewer.resetRect)
        #expect(selection.contains(applyAll) && selection.contains(reset))
        // Never on the caption strip.
        #expect(applyAll.maxY <= viewer.imageRect.minY + viewer.imageRect.height * 0.9 + 0.5)
    }

    @Test func removedFrameCannotBeCropped() {
        let (filmstrip, viewer) = cropViewer()
        press(kVK_Delete, on: viewer)
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        #expect(filmstrip.strip.selection.cropChanges.isEmpty)
        #expect(filmstrip.strip.selection.removed == [1])
        #expect(viewer.selectionRect == nil)
        press("a", keyCode: kVK_ANSI_A, on: viewer)
        press("r", keyCode: kVK_ANSI_R, on: viewer)
        #expect(filmstrip.strip.selection.cropChanges.isEmpty)

        // A crop made before the frame was removed: no buttons while it's removed, and the same after Restore.
        press(kVK_Delete, on: viewer)
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        press(kVK_Delete, on: viewer)
        #expect(viewer.applyAllRect == nil && viewer.resetRect == nil)
        press(kVK_Delete, on: viewer)
        #expect(viewer.applyAllRect != nil)
        #expect(filmstrip.strip.selection.cropCount == 1)
    }

    @Test func theCaptionLineCountsRemovalsAndCrops() {
        let (_, viewer) = cropViewer()
        #expect(viewer.status == "")
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        #expect(viewer.status == "1 to crop")
        press(kVK_RightArrow, on: viewer)
        press(kVK_Delete, on: viewer)
        #expect(viewer.status == "Removed · 1 to remove · 1 to crop")
        press(kVK_RightArrow, on: viewer)
        press(kVK_Delete, on: viewer)
        press(kVK_RightArrow, on: viewer)
        #expect(viewer.status == "2 to remove · 1 to crop")
    }

    /// A frame cropped earlier shows cropped. A drag crops further within what's shown, and Reset can't be
    /// previewed, since the viewer shows the rendered frame: the caption line says it resets on close.
    @Test func aFrameCroppedEarlierCropsFurtherAndResetsOnClose() throws {
        let saved = PixelRect(x: 300, y: 200, width: 900, height: 500)
        let (filmstrip, viewer) = cropViewer(savedCrops: [1: saved])
        #expect(viewer.status == "")
        // It has a crop, so it has the buttons, and nothing is dimmed: all that's shown is the crop.
        #expect(viewer.applyAllRect != nil && viewer.resetRect != nil)
        #expect(viewer.dimsOutsideSelection == false)

        // The left half of what's shown.
        let shown = viewer.imageRect
        let screenHeight = shown.height * 500 / 600
        drag(viewer, from: CGPoint(x: shown.minX, y: shown.minY), to: CGPoint(x: shown.midX, y: shown.minY + screenHeight))
        let further = try #require(filmstrip.strip.selection.crop(for: 1))
        #expect(further.x == 300 && further.y == 200 && abs(further.width - 450) <= 1 && further.height == 500)
        #expect(viewer.status == "1 to crop")
        #expect(viewer.dimsOutsideSelection)

        press("r", keyCode: kVK_ANSI_R, on: viewer)
        #expect(filmstrip.strip.selection.isResetPending(1))
        #expect(viewer.status == "1 to crop · crop resets on close")
        #expect(viewer.applyAllRect == nil && viewer.resetRect == nil)
        press(kVK_RightArrow, on: viewer)
        #expect(viewer.status == "1 to crop")
    }

    @Test func returnStillAppliesAfterACrop() {
        let (_, viewer) = cropViewer()
        var done = 0
        viewer.onDone = { done += 1 }
        drag(viewer, from: onFrame(viewer, 100, 100), to: onFrame(viewer, 600, 400))
        press(kVK_Return, on: viewer)
        #expect(done == 1)
    }

    /// A frame whose sizes aren't known can't be cropped, and its clicks work as before.
    @Test func aFrameWithoutSizesCannotBeCropped() {
        let (filmstrip, viewer) = viewer()
        var back = 0
        viewer.onBack = { back += 1 }
        drag(viewer, from: CGPoint(x: viewer.imageRect.minX + 100, y: viewer.imageRect.minY + 100),
             to: CGPoint(x: viewer.imageRect.minX + 600, y: viewer.imageRect.minY + 400))
        #expect(filmstrip.strip.selection.cropChanges.isEmpty)
        #expect(back == 0)
    }

    @Test func theHintListsTheCropKeys() {
        #expect(FrameViewerView.hint == "drag to crop · A crops every frame the same · R resets · ← → flip · "
                + "⌫ removes or restores · Return applies · Esc goes back")
        #expect(FrameViewerView.applyAllTitle == "Apply to all frames")
        #expect(FrameViewerView.resetTitle == "Reset")
        #expect(FrameViewerView.resetsOnClose == "crop resets on close")
    }

    /// A drag belongs to the frame it began on: flipping or removing the frame mid-drag drops it.
    @Test func flippingFramesMidDragDropsTheDrag() {
        let (filmstrip, viewer) = cropViewer()
        mouse(.leftMouseDown, viewer, at: onFrame(viewer, 100, 100))
        mouse(.leftMouseDragged, viewer, at: onFrame(viewer, 400, 300))
        #expect(viewer.selectionRect != nil)
        press(kVK_RightArrow, on: viewer)
        #expect(viewer.selectionRect == nil)
        mouse(.leftMouseDragged, viewer, at: onFrame(viewer, 500, 350))
        mouse(.leftMouseUp, viewer, at: onFrame(viewer, 600, 400))
        #expect(filmstrip.strip.selection.cropChanges.isEmpty)
        #expect(filmstrip.strip.selection.current == 1)

        mouse(.leftMouseDown, viewer, at: onFrame(viewer, 100, 100))
        mouse(.leftMouseDragged, viewer, at: onFrame(viewer, 400, 300))
        press(kVK_Delete, on: viewer)
        mouse(.leftMouseUp, viewer, at: onFrame(viewer, 600, 400))
        #expect(filmstrip.strip.selection.cropChanges.isEmpty)
        #expect(filmstrip.strip.selection.removed == [2])
    }
}
