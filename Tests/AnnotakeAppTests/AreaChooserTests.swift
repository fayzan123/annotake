import AppKit
@testable import AnnotakeApp
import AnnotakeCapture
import Carbon.HIToolbox
import Testing

/// The overlay an area is dragged on, and the outline that marks it while recording (area design §4.2, §4.4).
/// Nothing here is put on screen: the views get synthetic events, as FrameViewerTests does.
@MainActor
struct AreaChooserTests {
    static let retina = AreaSelection(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2,
                                      settings: Settings())
    /// An ultrawide at 1×, left of the main display and a little above it.
    static let ultrawide = AreaSelection(screenFrame: CGRect(x: -2560, y: -200, width: 2560, height: 1080), scale: 1,
                                         settings: Settings())

    /// The overlay over a screen, with what it reported.
    final class Chooser {
        let view: AreaChooserView
        var chosen: [CGRect] = []
        var cancels = 0

        init(_ selection: AreaSelection) {
            view = AreaChooserView(selection: selection)
            view.frame = CGRect(origin: .zero, size: selection.screenFrame.size)
            view.onChosen = { [unowned self] in chosen.append($0) }
            view.onCancel = { [unowned self] in cancels += 1 }
        }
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

    private func press(_ keyCode: Int, flags: NSEvent.ModifierFlags = [], on responder: NSResponder) {
        responder.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                                 windowNumber: 0, context: nil, characters: "",
                                                 charactersIgnoringModifiers: "", isARepeat: false,
                                                 keyCode: UInt16(keyCode))!)
    }

    // MARK: - The drag

    @Test func dragChoosesTheArea() {
        let chooser = Chooser(Self.retina)
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        #expect(chooser.chosen == [CGRect(x: 100, y: 90, width: 700, height: 400)])
        #expect(chooser.chosen == [Self.retina.area(from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))])
        #expect(chooser.cancels == 0)
    }

    /// The area is in global points: on a screen left of and above the main one, the view's points are offset by
    /// the screen's origin.
    @Test func theAreaIsInGlobalPoints() {
        let chooser = Chooser(Self.ultrawide)
        drag(chooser.view, from: CGPoint(x: 560, y: 300), to: CGPoint(x: 1360, y: 700))
        #expect(chooser.chosen == [CGRect(x: -2000, y: 100, width: 800, height: 400)])
    }

    @Test func reverseDragGivesTheSameArea() {
        let forward = Chooser(Self.retina), backward = Chooser(Self.retina), across = Chooser(Self.retina)
        drag(forward.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        drag(backward.view, from: CGPoint(x: 800, y: 490), to: CGPoint(x: 100, y: 90))
        drag(across.view, from: CGPoint(x: 100, y: 490), to: CGPoint(x: 800, y: 90))
        #expect(backward.chosen == forward.chosen)
        #expect(across.chosen == forward.chosen)
        #expect(forward.chosen.count == 1)
    }

    /// A drag that leaves the screen is clamped to it.
    @Test func aDragPastTheEdgeStopsAtTheScreen() {
        let chooser = Chooser(Self.retina)
        drag(chooser.view, from: CGPoint(x: 700, y: 400), to: CGPoint(x: 3000, y: 2000))
        #expect(chooser.chosen == [CGRect(x: 700, y: 400, width: 812, height: 582)])
    }

    @Test func clickDoesNothing() {
        let chooser = Chooser(Self.retina)
        mouse(.leftMouseDown, chooser.view, at: CGPoint(x: 300, y: 300))
        mouse(.leftMouseUp, chooser.view, at: CGPoint(x: 300, y: 300))
        #expect(chooser.chosen.isEmpty)
        #expect(chooser.cancels == 0)
        #expect(chooser.view.selectionRect == nil)
        // The overlay is still up: a proper drag chooses.
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        #expect(chooser.chosen == [CGRect(x: 100, y: 90, width: 700, height: 400)])
    }

    /// 150 × 80 points on a Retina screen is 300 × 160 px: under the 400 × 200 minimum.
    @Test func tinyDragDoesNothing() {
        let chooser = Chooser(Self.retina)
        drag(chooser.view, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 450, y: 380))
        #expect(chooser.chosen.isEmpty)
        #expect(chooser.cancels == 0)
        #expect(chooser.view.selectionRect == nil, "the sliver is gone")
        // A sliver, too: wide enough, not tall enough.
        drag(chooser.view, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 900, y: 340))
        #expect(chooser.chosen.isEmpty)
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        #expect(chooser.chosen == [CGRect(x: 100, y: 90, width: 700, height: 400)])
    }

    /// The smallest drag that counts: 200 × 100 points at 2×, 400 × 200 at 1×.
    @Test func theMinimumIsTheFramesSize() {
        let retina = Chooser(Self.retina)
        drag(retina.view, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 499, y: 400))
        #expect(retina.chosen.isEmpty)
        drag(retina.view, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 500, y: 400))
        #expect(retina.chosen == [CGRect(x: 300, y: 300, width: 200, height: 100)])

        let oneX = Chooser(Self.ultrawide)
        drag(oneX.view, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 600, y: 450))
        #expect(oneX.chosen.isEmpty)
        drag(oneX.view, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 700, y: 500))
        #expect(oneX.chosen == [CGRect(x: -2260, y: 100, width: 400, height: 200)])
    }

    /// One recording, one area: after a choice the overlay reports nothing more.
    @Test func afterAChoiceTheOverlayIsDone() {
        let chooser = Chooser(Self.retina)
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        drag(chooser.view, from: CGPoint(x: 200, y: 190), to: CGPoint(x: 900, y: 590))
        press(kVK_Escape, on: chooser.view)
        #expect(chooser.chosen.count == 1)
        #expect(chooser.cancels == 0)
    }

    // MARK: - Keys

    @Test func escCancels() {
        let chooser = Chooser(Self.retina)
        press(kVK_Escape, on: chooser.view)
        #expect(chooser.cancels == 1)
        #expect(chooser.chosen.isEmpty)
        // Once: a second Esc before the overlay is gone doesn't cancel again.
        press(kVK_Escape, on: chooser.view)
        #expect(chooser.cancels == 1)
    }

    @Test func escMidDragCancels() {
        let chooser = Chooser(Self.retina)
        mouse(.leftMouseDown, chooser.view, at: CGPoint(x: 100, y: 90))
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 800, y: 490))
        press(kVK_Escape, on: chooser.view)
        mouse(.leftMouseUp, chooser.view, at: CGPoint(x: 800, y: 490))
        #expect(chooser.cancels == 1)
        #expect(chooser.chosen.isEmpty, "the release after Esc chooses nothing")
    }

    @Test func otherKeysDoNothing() {
        let chooser = Chooser(Self.retina)
        for key in [kVK_Return, kVK_Space, kVK_ANSI_A, kVK_Delete] {
            press(key, on: chooser.view)
        }
        #expect(chooser.cancels == 0)
        #expect(chooser.chosen.isEmpty)
        #expect(chooser.view.acceptsFirstResponder)
        #expect(chooser.view.acceptsFirstMouse(for: nil))
    }

    // MARK: - What it shows

    @Test func theHintIsExact() {
        #expect(AreaChooserView.hint == "Drag the area to record · Esc cancels")
        #expect(AreaChooserView.dim.alphaComponent == 0.45)
    }

    @Test func midDragTheSelectionAndItsLabelFollow() throws {
        let chooser = Chooser(Self.retina)
        #expect(chooser.view.selectionRect == nil)
        #expect(chooser.view.label == nil)
        mouse(.leftMouseDown, chooser.view, at: CGPoint(x: 100, y: 90))
        #expect(chooser.view.selectionRect == nil, "a press is no selection yet")
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 720, y: 400))
        #expect(chooser.view.selectionRect == CGRect(x: 100, y: 90, width: 620, height: 310))
        // The label is the size of the frames, not of the drag: 620 × 310 points here are 1240 × 620 px.
        #expect(chooser.view.label == "1240 × 620")
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 1340, y: 710))
        #expect(chooser.view.label == "1920 × 960")
        #expect(chooser.view.selectionIsLargeEnough)
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 180, y: 130))
        #expect(chooser.view.label == "160 × 80")
        #expect(!chooser.view.selectionIsLargeEnough)
    }

    /// On a screen whose origin isn't zero, the selection is drawn in the view's own points.
    @Test func theSelectionIsDrawnInViewPoints() {
        let chooser = Chooser(Self.ultrawide)
        mouse(.leftMouseDown, chooser.view, at: CGPoint(x: 560, y: 300))
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 1360, y: 700))
        #expect(chooser.view.selectionRect == CGRect(x: 560, y: 300, width: 800, height: 400))
        #expect(chooser.view.label == "800 × 400")
    }

    /// The label sits under the area's left corner; where there's no room it goes above, and where there's none
    /// there either, inside. It never leaves the screen.
    @Test func theLabelNeverLeavesTheScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let size = CGSize(width: 96, height: 26)
        let gap = AreaChooserView.labelGap
        let middle = CGRect(x: 400, y: 300, width: 600, height: 300)
        #expect(AreaChooserView.labelRect(beside: middle, size: size, in: bounds)
            == CGRect(x: 400, y: 600 + gap, width: 96, height: 26))
        // At the bottom of the screen it goes above the area.
        let low = CGRect(x: 400, y: 600, width: 600, height: 382)
        #expect(AreaChooserView.labelRect(beside: low, size: size, in: bounds)
            == CGRect(x: 400, y: 600 - gap - 26, width: 96, height: 26))
        // The whole height: inside, at the bottom left.
        let full = CGRect(x: 400, y: 0, width: 600, height: 982)
        #expect(AreaChooserView.labelRect(beside: full, size: size, in: bounds)
            == CGRect(x: 400 + gap, y: 982 - gap - 26, width: 96, height: 26))

        let areas = [middle, low, full, bounds, CGRect(x: 1480, y: 300, width: 32, height: 300),
                     CGRect(x: 1500, y: 960, width: 12, height: 22), CGRect(x: 0, y: 0, width: 10, height: 10),
                     CGRect(x: 0, y: 970, width: 1512, height: 12), CGRect(x: 1450, y: 0, width: 62, height: 982)]
        for area in areas {
            let rect = AreaChooserView.labelRect(beside: area, size: size, in: bounds)
            #expect(bounds.contains(rect), "\(area) → \(rect)")
            #expect(rect.size == size)
        }
    }

    /// The hint sits where the pill does: bottom centre, above the Dock.
    @Test func theHintSitsWhereThePillGoes() {
        let chooser = Chooser(Self.retina)
        chooser.view.hintBottomInset = 70 + PillPanel.bottomInset
        let rect = chooser.view.hintRect
        #expect(rect.height == PillView.height)
        #expect(rect.maxY == 982 - 70 - PillPanel.bottomInset)
        #expect(abs(rect.midX - 756) <= 0.5)
        #expect(chooser.view.bounds.contains(rect))
    }

    /// A drag that reaches the hint hides it, so the hint never covers what's being chosen.
    @Test func theHintGivesWayToTheDrag() {
        let chooser = Chooser(Self.retina)
        #expect(chooser.view.showsHint)
        mouse(.leftMouseDown, chooser.view, at: CGPoint(x: 100, y: 90))
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 720, y: 400))
        #expect(chooser.view.showsHint, "the drag is nowhere near it")
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 800, y: 960))
        #expect(chooser.view.selectionRect?.intersects(chooser.view.hintRect) == true)
        #expect(!chooser.view.showsHint)
        // A slip that clears the selection brings it back.
        mouse(.leftMouseDragged, chooser.view, at: CGPoint(x: 110, y: 95))
        mouse(.leftMouseUp, chooser.view, at: CGPoint(x: 110, y: 95))
        #expect(chooser.view.showsHint)
    }

    // MARK: - The panel

    @Test func thePanelTakesTheMouseAndEscWithoutActivating() {
        let chooser = Chooser(Self.retina)
        let panel = AreaChooserController.makePanel(chooser.view, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.canBecomeKey)
        #expect(!panel.ignoresMouseEvents)
        #expect(panel.firstResponder === chooser.view)
        #expect(!panel.hidesOnDeactivate)
        #expect(!panel.isOpaque)
        #expect(!panel.hasShadow)
        // Above the Dock and the menu bar, on every Space and over full-screen apps.
        #expect(panel.level.rawValue > NSWindow.Level.mainMenu.rawValue)
        #expect(panel.level.rawValue > NSWindow.Level.dock.rawValue)
        #expect(panel.level.rawValue > NSWindow.Level.statusBar.rawValue)
        #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(!panel.isVisible)
    }

    /// A screen's frame in the global points the capture uses: top-left origin, y down from the main screen's top.
    @Test func screenFramesFlipToATopLeftOrigin() {
        let primary: CGFloat = 982
        #expect(AreaChooserController.topLeftFrame(CGRect(x: 0, y: 0, width: 1512, height: 982), primaryHeight: primary)
            == CGRect(x: 0, y: 0, width: 1512, height: 982))
        // An ultrawide left of the main screen whose top is 200 pt above the main one's.
        #expect(AreaChooserController.topLeftFrame(CGRect(x: -2560, y: 102, width: 2560, height: 1080), primaryHeight: primary)
            == CGRect(x: -2560, y: -200, width: 2560, height: 1080))
        // A screen above the main one.
        #expect(AreaChooserController.topLeftFrame(CGRect(x: 0, y: 982, width: 1920, height: 1080), primaryHeight: primary)
            == CGRect(x: 0, y: -1080, width: 1920, height: 1080))
        // And back, for the outline's window.
        let area = CGRect(x: -2000, y: 100, width: 800, height: 400)
        let cocoa = AreaChooserController.cocoaFrame(area, primaryHeight: primary)
        #expect(cocoa == CGRect(x: -2000, y: 482, width: 800, height: 400))
        #expect(AreaChooserController.topLeftFrame(cocoa, primaryHeight: primary) == area)
    }

    /// Sleep, a lock, and a display change end the choice. Each is observed where macOS posts it. A lock is two:
    /// switching to another user resigns the session, and the lock screen is announced only between processes
    /// (found in review; the plan named the first alone).
    @Test func sleepALockAndADisplayChangeCancel() {
        let names = AreaChooserController.cancelNotifications.map(\.name)
        #expect(names == [NSApplication.didChangeScreenParametersNotification, NSWorkspace.willSleepNotification,
                          NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification,
                          Notification.Name("com.apple.screenIsLocked")])
        let centers = AreaChooserController.cancelNotifications.map(\.center)
        #expect(centers[0] === NotificationCenter.default)
        for index in 1...3 {
            #expect(centers[index] === NSWorkspace.shared.notificationCenter)
        }
        #expect(centers[4] === DistributedNotificationCenter.default())
        #expect(AreaChooserController.screenLocked == Notification.Name("com.apple.screenIsLocked"))
    }

    /// The controller's own bookkeeping, with nothing on screen: a choice or a cancel is reported once, and nothing
    /// after a dismissal.
    @Test func theControllerReportsOnce() {
        let controller = AreaChooserController()
        let chooser = Chooser(Self.retina)
        var chosen: [CGRect] = [], cancels = 0
        controller.attach(chooser.view, onChosen: { chosen.append($0) }, onCancel: { cancels += 1 })
        #expect(controller.isChoosing)
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        #expect(chosen == [CGRect(x: 100, y: 90, width: 700, height: 400)])
        // A display change right after the release changes nothing: the choice is made.
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #expect(cancels == 0)
        controller.dismiss()
        #expect(!controller.isChoosing)
    }

    /// The four that are posted inside this process. The lock screen's would go to every app on the Mac, so no test
    /// posts it.
    @Test(arguments: 0..<4)
    func eachNotificationCancelsOnce(index: Int) {
        let controller = AreaChooserController()
        let chooser = Chooser(Self.retina)
        var chosen: [CGRect] = [], cancels = 0
        controller.attach(chooser.view, onChosen: { chosen.append($0) }, onCancel: { cancels += 1 })
        let (center, name) = AreaChooserController.cancelNotifications[index]
        center.post(name: name, object: nil)
        #expect(cancels == 1)
        center.post(name: name, object: nil)
        #expect(cancels == 1, "once")
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        #expect(chosen.isEmpty, "a drag after the cancel chooses nothing")
        controller.dismiss()
        center.post(name: name, object: nil)
        #expect(cancels == 1, "nothing is observed after the dismissal")
    }

    @Test func dismissedBeforeAnythingNothingIsReported() {
        let controller = AreaChooserController()
        let chooser = Chooser(Self.retina)
        var chosen: [CGRect] = [], cancels = 0
        controller.attach(chooser.view, onChosen: { chosen.append($0) }, onCancel: { cancels += 1 })
        controller.dismiss()
        drag(chooser.view, from: CGPoint(x: 100, y: 90), to: CGPoint(x: 800, y: 490))
        press(kVK_Escape, on: chooser.view)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #expect(chosen.isEmpty)
        #expect(cancels == 0)
        // Dismissing twice is harmless.
        controller.dismiss()
    }

    // MARK: - The outline

    /// The line is just outside the area: its inner edge is the area's edge, so no outline pixel lies inside it.
    @Test func outlineSitsOutsideTheArea() throws {
        let area = CGRect(x: -2000, y: 100, width: 800, height: 400)
        #expect(AreaOutlinePanel.lineWidth == 2)
        let frame = AreaOutlinePanel.frame(around: area)
        #expect(frame == CGRect(x: -2002, y: 98, width: 804, height: 404))
        let view = AreaOutlineView(frame: CGRect(origin: .zero, size: frame.size))
        #expect(view.hole == CGRect(x: 2, y: 2, width: 800, height: 400))
        // The hole, moved to where the window sits, is the area itself.
        #expect(view.hole.offsetBy(dx: frame.minX, dy: frame.minY) == area)

        // Drawn at 1×: the line's two pixels are opaque, and everything from the area's first pixel in is clear.
        let small = AreaOutlineView(frame: CGRect(x: 0, y: 0, width: 44, height: 34))
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 44, pixelsHigh: 34, bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        small.cacheDisplay(in: small.bounds, to: rep)
        func alpha(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? -1 }
        for (x, y) in [(0, 0), (1, 1), (0, 17), (1, 17), (43, 17), (42, 17), (22, 0), (22, 1), (22, 33), (22, 32), (43, 33)] {
            #expect(alpha(x, y) > 0.9, "(\(x), \(y)) is on the line")
        }
        for (x, y) in [(2, 2), (2, 17), (41, 17), (22, 2), (22, 31), (41, 31), (22, 17)] {
            #expect(alpha(x, y) == 0, "(\(x), \(y)) is inside the area")
        }
    }

    @Test func theOutlineIgnoresTheMouse() {
        let panel = AreaOutlinePanel.makePanel()
        #expect(panel.ignoresMouseEvents)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.canBecomeKey)
        #expect(!panel.hasShadow)
        #expect(!panel.isOpaque)
        #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(panel.contentView is AreaOutlineView)
        #expect(!panel.isVisible)
    }

    // MARK: - How the session uses them

    /// No test builds SessionController: it would start the screen recording engine. These lines join the machine's
    /// two effects to the overlay, and the chosen area to the recording and its outline.
    @Test func theControllerRunsTheChooser() throws {
        let lines = try PillTextTests.sourceLines("Sources/AnnotakeApp/SessionController.swift")
        #expect(lines.contains("machine.prepare(sounds: settings.sounds, asksForArea: settings.recordTarget == .area)"))
        let choose = try #require(lines.firstIndex(of: "case .chooseArea:"))
        #expect(lines[choose + 1] == "chooseArea(at: time)")
        let dismiss = try #require(lines.firstIndex(of: "case .dismissAreaChooser:"))
        #expect(lines[dismiss + 1] == "areaChooser.dismiss()")

        let body = try Self.body(of: "private func chooseArea(at time: TimeInterval)", in: lines)
        // Without Screen Recording the message shows instead of the overlay.
        let permission = try #require(body.firstIndex(of: "guard Permissions.status().screenRecording else {"))
        #expect(lines[permission + 1] == "handle(.engineFailed(.screenRecordingPermission), at: time)")
        let show = try #require(body.firstIndex { $0.hasPrefix("areaChooser.show(on: screen, settings: settingsStore.settings,") })
        #expect(permission < show)
        // The lookup runs while the area is dragged, so the release goes straight to the stream.
        #expect(body.contains("Task { _ = try? await contentCache.current() }"))
        #expect(body.contains("onChosen: { [weak self] area in self?.areaChosen(area) },"))
        #expect(body.contains("onCancel: { [weak self] in self?.areaCancelled() })"))
        // The area is stored before the machine hears of it, and only while the machine is waiting for one.
        let chosen = try Self.body(of: "private func areaChosen(_ area: CGRect)", in: lines)
        let guarded = try #require(chosen.firstIndex(of: "guard machine.state == .choosingArea else { return }"))
        let stored = try #require(chosen.firstIndex(of: "chosenArea = area"))
        let handled = try #require(chosen.firstIndex(of: "handle(.areaChosen)"))
        #expect(guarded < stored && stored < handled)
        #expect(try Self.body(of: "private func areaCancelled()", in: lines).contains("handle(.areaCancelled)"))
    }

    /// The lines of a function in a source file: from its declaration to the next one.
    static func body(of declaration: String, in lines: [String]) throws -> ArraySlice<String> {
        let start = try #require(lines.firstIndex { $0.hasPrefix(declaration) }, "\(declaration) is declared")
        let next = lines[(start + 1)...].firstIndex {
            $0.hasPrefix("private func ") || $0.hasPrefix("func ") || $0.hasPrefix("nonisolated ") || $0.hasPrefix("// MARK")
                || $0.hasPrefix("///")
        }
        return lines[start..<(next ?? lines.endIndex)]
    }

    @Test func theChosenAreaGoesOnTheRecordingAndGetsItsOutline() throws {
        let lines = try PillTextTests.sourceLines("Sources/AnnotakeApp/SessionController.swift")
        let body = try Self.body(of: "private func startEngine(_ mode: RecordingMode", in: lines)
        #expect(body.contains("recording.area = takeChosenArea(for: mode)"))
        #expect(body.contains("if let area = recording.area { areaOutline.show(around: area) }"))
        // Stopping, discarding, and failing each take the outline away.
        for function in ["private func stopEngine()", "private func discardEngine()"] {
            #expect(try Self.body(of: function, in: lines).contains("areaOutline.hide()"), "\(function)")
        }
        #expect(lines.contains("if recording === current { areaOutline.hide() }"))
    }

    /// A hold never takes an area, and one is used once.
    @Test func anAreaIsUsedOnceAndOnlyHandsFree() {
        var chosen: CGRect? = CGRect(x: 100, y: 90, width: 700, height: 400)
        #expect(SessionController.take(&chosen, for: .hold) == nil)
        #expect(chosen == nil, "a hold clears it without using it")
        chosen = CGRect(x: 100, y: 90, width: 700, height: 400)
        #expect(SessionController.take(&chosen, for: .handsFree) == CGRect(x: 100, y: 90, width: 700, height: 400))
        #expect(chosen == nil)
        #expect(SessionController.take(&chosen, for: .handsFree) == nil)
    }
}
