import AppKit
import AnnotakeCapture
import Carbon.HIToolbox

/// The dimmed overlay over one screen, on which the area of a hands-free recording is dragged (area design
/// §4.2). Drawn by hand, like the pill, so snapshots match the screen. Nothing is recording while it shows.
///
/// The view covers its screen exactly and is flipped, so a point in it is the screen's top-left origin plus
/// that point in the global points the capture uses.
final class AreaChooserView: NSView {
    static let hint = "Drag the area to record · Esc cancels"
    /// Everything outside the area is dimmed this much; with no drag yet, the whole screen is.
    static let dim = NSColor(white: 0, alpha: 0.45)
    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    static let labelPadding = NSSize(width: 9, height: 5)
    /// Between the area's edge and its label, and between the label and the screen's edge.
    static let labelGap: CGFloat = 8
    /// The hint's and the label's capsules: dark and solid, with a light rim, so they read on any screen content.
    static let capsuleFill = NSColor(white: 0.1, alpha: 0.92)
    static let capsuleRim = NSColor(white: 1, alpha: 0.3)

    let selection: AreaSelection
    /// A drag was released on an area large enough: the area in global points, top-left origin.
    var onChosen: (CGRect) -> Void = { _ in }
    /// Esc.
    var onCancel: () -> Void = {}
    /// How far the hint's bottom edge is above the view's: the pill's inset, plus the Dock where there is one.
    var hintBottomInset: CGFloat = PillPanel.bottomInset {
        didSet { needsDisplay = true }
    }

    private var downPoint: CGPoint?
    private var dragPoint: CGPoint?
    /// An area was chosen or Esc was pressed: the overlay is on its way out and reports nothing more.
    private var done = false

    init(selection: AreaSelection) {
        self.selection = selection
        super.init(frame: CGRect(origin: .zero, size: selection.screenFrame.size))
        // The hint and the label are always dark capsules.
        appearance = NSAppearance(named: .darkAqua)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Geometry

    private func global(_ point: CGPoint) -> CGPoint {
        CGPoint(x: selection.screenFrame.minX + point.x, y: selection.screenFrame.minY + point.y)
    }

    /// The area a drag from `start` to `end` selects, in global points.
    private func area(from start: CGPoint, to end: CGPoint) -> CGRect {
        selection.area(from: global(start), to: global(end))
    }

    /// The area under the drag, in global points. Nil until the pointer moves with the button down.
    private var draggedArea: CGRect? {
        guard let downPoint, let dragPoint else { return nil }
        return area(from: downPoint, to: dragPoint)
    }

    /// The area under the drag in the view's own points: what shows clear through the dim.
    var selectionRect: CGRect? {
        draggedArea?.offsetBy(dx: -selection.screenFrame.minX, dy: -selection.screenFrame.minY)
    }

    /// The size label for the drag under way: the frames a recording of it would have, e.g. "1920 × 960".
    var label: String? {
        draggedArea.map { AreaSelection.label(selection.frameSize(for: $0)) }
    }

    /// Whether releasing now would start a recording. A smaller selection is drawn muted.
    var selectionIsLargeEnough: Bool {
        draggedArea.map(selection.isLargeEnough) ?? false
    }

    /// Where the label goes: under the area's left corner; above it where there's no room below; inside it,
    /// at the bottom left, where there's none above either. Then moved in from the screen's edges.
    static func labelRect(beside area: CGRect, size: CGSize, in bounds: CGRect) -> CGRect {
        var origin = CGPoint(x: area.minX, y: area.maxY + labelGap)
        if origin.y + size.height > bounds.maxY - labelGap {
            origin.y = area.minY - labelGap - size.height
            if origin.y < bounds.minY + labelGap {
                origin = CGPoint(x: area.minX + labelGap, y: area.maxY - labelGap - size.height)
            }
        }
        origin.x = min(max(origin.x, bounds.minX), bounds.maxX - size.width)
        origin.y = min(max(origin.y, bounds.minY), bounds.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }

    /// The hint's capsule: the pill's size and place, at the bottom centre.
    var hintRect: CGRect {
        let width = ceil((Self.hint as NSString).size(withAttributes: [.font: PillView.font]).width
                         + 2 * PillView.horizontalPadding)
        return CGRect(x: (bounds.midX - width / 2).rounded(), y: bounds.maxY - hintBottomInset - PillView.height,
                      width: width, height: PillView.height)
    }

    /// The hint shows until the drag reaches it: it never covers what's being chosen.
    var showsHint: Bool {
        selectionRect.map { !$0.intersects(hintRect) } ?? true
    }

    // MARK: Events

    override func mouseDown(with event: NSEvent) {
        guard !done else { return }
        downPoint = convert(event.locationInWindow, from: nil)
        dragPoint = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard !done, downPoint != nil else { return }
        dragPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    /// A release on an area large enough chooses it. A click or a sliver was a slip: the selection clears and
    /// the overlay stays for another go.
    override func mouseUp(with event: NSEvent) {
        defer {
            downPoint = nil
            dragPoint = nil
            needsDisplay = true
        }
        guard !done, let downPoint else { return }
        let chosen = area(from: downPoint, to: convert(event.locationInWindow, from: nil))
        guard selection.isLargeEnough(chosen) else { return }
        done = true
        onChosen(chosen)
    }

    /// Esc cancels. Every other key is swallowed: nothing is recording yet, and the overlay has nothing to type into.
    override func keyDown(with event: NSEvent) {
        guard !done, Int(event.keyCode) == kVK_Escape else { return }
        done = true
        onCancel()
    }

    // MARK: The cursor

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        // Always active: the panel takes the mouse without Annotake becoming the active app.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let selected = selectionRect.flatMap { $0.width >= 1 && $0.height >= 1 ? $0 : nil }
        let dimmed = NSBezierPath(rect: bounds)
        if let selected {
            dimmed.append(NSBezierPath(rect: selected))
            dimmed.windingRule = .evenOdd
        }
        Self.dim.setFill()
        dimmed.fill()

        if showsHint { drawCapsule(Self.hint, in: hintRect, font: PillView.font, color: .white) }
        guard let selected, let label else { return }
        // The area is in whole points, so the edge is one crisp line at any scale. Muted until it's large enough.
        let enough = selectionIsLargeEnough
        let edge = NSBezierPath(rect: selected.insetBy(dx: 0.5, dy: 0.5))
        edge.lineWidth = 1
        NSColor(white: 1, alpha: enough ? 1 : 0.5).setStroke()
        edge.stroke()

        let text = (label as NSString).size(withAttributes: [.font: Self.labelFont])
        let size = CGSize(width: ceil(text.width + 2 * Self.labelPadding.width),
                          height: ceil(text.height + 2 * Self.labelPadding.height))
        drawCapsule(label, in: Self.labelRect(beside: selected, size: size, in: bounds), font: Self.labelFont,
                    color: NSColor(white: 1, alpha: enough ? 1 : 0.55))
    }

    /// A dark capsule with centred text, the pill's shape.
    private func drawCapsule(_ text: String, in rect: CGRect, font: NSFont, color: NSColor) {
        Self.capsuleFill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        let rim = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2 - 0.5,
                               yRadius: rect.height / 2 - 0.5)
        rim.lineWidth = 1
        Self.capsuleRim.setStroke()
        rim.stroke()
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                                withAttributes: attributes)
    }
}

/// The chooser's panel: it takes the mouse and Esc without activating Annotake, as full screen's panel does.
final class AreaChooserPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Shows the chooser over a screen and reports one outcome: an area, or a cancel. Besides Esc, a display change,
/// sleep, and a locked or switched-away session cancel. There is no timeout: the overlay stays until one of those.
@MainActor
final class AreaChooserController {
    /// The lock screen coming up. macOS has no AppKit notification for it: loginwindow announces it between
    /// processes under this name.
    nonisolated static let screenLocked = Notification.Name("com.apple.screenIsLocked")

    /// What ends the choice without an area, and the center each is posted on: the displays changing, the Mac or
    /// its displays going to sleep, a switch to another user, and the lock screen.
    static let cancelNotifications: [(center: NotificationCenter, name: Notification.Name)] = [
        (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
        (NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification),
        (NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidResignActiveNotification),
        (NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidSleepNotification),
        (DistributedNotificationCenter.default(), screenLocked),
    ]

    private var panel: AreaChooserPanel?
    private var view: AreaChooserView?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    /// The outcome was reported, or the chooser was dismissed: nothing more is.
    private var finished = true

    /// The overlay is up and no outcome has been reported.
    var isChoosing: Bool { !finished }

    /// Dims `screen` and waits for a drag. `onChosen` gets the area in global points, top-left origin.
    func show(on screen: NSScreen, settings: Settings, onChosen: @escaping (CGRect) -> Void,
              onCancel: @escaping () -> Void) {
        dismiss()
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let view = AreaChooserView(selection: AreaSelection(
            screenFrame: Self.topLeftFrame(screen.frame, primaryHeight: primaryHeight),
            scale: screen.backingScaleFactor, settings: settings))
        view.hintBottomInset = screen.visibleFrame.minY - screen.frame.minY + PillPanel.bottomInset
        let panel = Self.makePanel(view, frame: screen.frame)
        attach(view, onChosen: onChosen, onCancel: onCancel)
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.set()
    }

    /// Takes the overlay away. Nothing is reported afterwards.
    func dismiss() {
        finished = true
        for observer in observers {
            observer.center.removeObserver(observer.token)
        }
        observers = []
        view?.onChosen = { _ in }
        view?.onCancel = {}
        view = nil
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
        // The crosshair was set from outside the active app, which may not reset it until the pointer moves, and
        // the pointer is in the frames.
        NSCursor.arrow.set()
    }

    /// Joins a view's outcome and the cancelling notifications to the two callbacks, each at most once and only
    /// one of them. `show` calls it; it's separate so tests can drive a view that's never on screen.
    func attach(_ view: AreaChooserView, onChosen: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        self.view = view
        finished = false
        let cancel = { [weak self] in
            guard let self, !finished else { return }
            finished = true
            onCancel()
        }
        view.onChosen = { [weak self] area in
            guard let self, !finished else { return }
            finished = true
            onChosen(area)
        }
        view.onCancel = cancel
        for (center, name) in Self.cancelNotifications {
            // On the posting thread, which for these is the main one: the choice ends before anything else runs.
            let token = center.addObserver(forName: name, object: nil, queue: nil) { _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated { cancel() }
                } else {
                    DispatchQueue.main.async { cancel() }
                }
            }
            observers.append((center, token))
        }
    }

    /// The panel over a screen, above the menu bar and the Dock, with the view taking the keys. `frame` is the
    /// screen's, in AppKit's bottom-left coordinates.
    static func makePanel(_ view: AreaChooserView, frame: CGRect) -> AreaChooserPanel {
        let panel = AreaChooserPanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless],
                                     backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.contentView = view
        panel.initialFirstResponder = view
        panel.makeFirstResponder(view)
        return panel
    }

    /// An AppKit frame (bottom-left origin, y up from the main screen's bottom) in the global points the
    /// capture uses (top-left origin, y down from the main screen's top).
    nonisolated static func topLeftFrame(_ cocoa: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: cocoa.minX, y: primaryHeight - cocoa.maxY, width: cocoa.width, height: cocoa.height)
    }

    /// The other way: a rect in global top-left points as an AppKit frame.
    nonisolated static func cocoaFrame(_ topLeft: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: topLeft.minX, y: primaryHeight - topLeft.maxY, width: topLeft.width, height: topLeft.height)
    }
}

/// The outline's drawing: a frame as wide as the line, with nothing inside it.
final class AreaOutlineView: NSView {
    /// The recording color, as the pill's dot.
    static let color = NSColor.systemRed

    /// The recorded area, in the view's points: everything inside the line.
    var hole: CGRect {
        bounds.insetBy(dx: AreaOutlinePanel.lineWidth, dy: AreaOutlinePanel.lineWidth)
    }

    override func draw(_ dirtyRect: NSRect) {
        let line = NSBezierPath(rect: bounds)
        line.append(NSBezierPath(rect: hole))
        line.windingRule = .evenOdd
        Self.color.setFill()
        line.fill()
    }
}

/// A 2 pt line just outside the recorded area, for the whole recording (area design §4.4). It ignores the mouse,
/// and lies outside the area, so it's in no frame; as one of Annotake's windows it's left out of frames anyway.
@MainActor
final class AreaOutlinePanel {
    nonisolated static let lineWidth: CGFloat = 2

    private var panel: NSPanel?

    /// The outline's window around an area, in the area's own coordinates: the area grown by the line's width.
    nonisolated static func frame(around area: CGRect) -> CGRect {
        area.insetBy(dx: -lineWidth, dy: -lineWidth)
    }

    /// `area` in global points, top-left origin.
    func show(around area: CGRect) {
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        panel.setFrame(AreaChooserController.cocoaFrame(Self.frame(around: area), primaryHeight: primaryHeight),
                       display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
                            defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.contentView = AreaOutlineView(frame: .zero)
        return panel
    }
}
