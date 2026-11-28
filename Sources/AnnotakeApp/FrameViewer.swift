import AppKit
import AnnotakeCore
import Carbon.HIToolbox

/// The current frame full screen (spec §3.4), because the strip's frames are too small to read: as large as fits on
/// a dark backdrop, with its caption above it. It shows and edits the strip's selection, so ← and → move the strip's
/// ring and ⌫ removes from it. A drag across the frame crops it: A gives every frame that crop, and R resets the
/// frame. Esc, Space, ✕ or a click on the backdrop go back to the filmstrip; Return applies the removals and crops.
final class FrameViewerView: NSView {
    /// Room at each side, for ‹ and ›.
    static let sideRoom: CGFloat = 80
    /// Room above the frame, for its caption and ✕.
    static let topRoom: CGFloat = 64
    /// Room below it, for the hint.
    static let bottomRoom: CGFloat = 48
    static let buttonSize: CGFloat = 44
    static let closeSize: CGFloat = 28
    static let backdrop = NSColor(white: 0, alpha: 0.9)
    static let hint = "drag to crop · A crops every frame the same · R resets · ← → flip · ⌫ removes or restores · "
        + "Return applies · Esc goes back"
    static let applyAllTitle = "Apply to all frames"
    static let resetTitle = "Reset"
    /// The caption line's note on a frame cropped earlier whose reset is pending. The viewer shows the rendered
    /// frame, so the full frame can't be shown until the filmstrip closes.
    static let resetsOnClose = "crop resets on close"
    /// What lies outside the selection is dimmed this much.
    static let dim = NSColor(white: 0, alpha: 0.65)
    static let cropButtonHeight: CGFloat = 32
    static let cropButtonGap: CGFloat = 10
    /// How far the crop buttons sit from the selection's bottom edge, and from the frame's edges.
    static let cropButtonMargin: CGFloat = 10
    static let cropButtonFont = NSFont.systemFont(ofSize: 13, weight: .semibold)

    let strip: FilmstripStripView
    var onBack: () -> Void = {}
    var onDone: () -> Void = {}
    /// Full-size frames by position: the current one and its neighbours, so flipping never waits on the disk.
    private var images: [Int: NSImage] = [:]
    private var loading: Set<Int> = []
    private var downPoint: CGPoint?
    /// The pointer during a crop drag; nil while the press is still a click.
    private var dragPoint: CGPoint?

    init(strip: FilmstripStripView) {
        self.strip = strip
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var position: Int { strip.selection.current }

    private var tile: FilmstripTile? {
        strip.tiles.indices.contains(position) ? strip.tiles[position] : nil
    }

    private var isRemoved: Bool {
        tile.map { strip.selection.removed.contains($0.frameIndex) } ?? false
    }

    // MARK: Layout

    /// The frame, as large as fits between the side buttons, the caption, and the hint.
    var imageRect: CGRect {
        let room = CGRect(x: Self.sideRoom, y: Self.topRoom, width: bounds.width - 2 * Self.sideRoom,
                          height: bounds.height - Self.topRoom - Self.bottomRoom)
        guard let aspect = tile?.aspect, aspect > 0, room.width > 0, room.height > 0 else { return room }
        let size = room.width / room.height > aspect
            ? CGSize(width: (room.height * aspect).rounded(), height: room.height)
            : CGSize(width: room.width, height: (room.width / aspect).rounded())
        return CGRect(x: (room.midX - size.width / 2).rounded(), y: (room.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }

    var previousRect: CGRect {
        CGRect(x: (Self.sideRoom - Self.buttonSize) / 2, y: bounds.midY - Self.buttonSize / 2,
               width: Self.buttonSize, height: Self.buttonSize)
    }

    var nextRect: CGRect {
        CGRect(x: bounds.maxX - (Self.sideRoom + Self.buttonSize) / 2, y: bounds.midY - Self.buttonSize / 2,
               width: Self.buttonSize, height: Self.buttonSize)
    }

    var closeRect: CGRect {
        CGRect(x: bounds.maxX - (Self.sideRoom + Self.closeSize) / 2, y: (Self.topRoom - Self.closeSize) / 2,
               width: Self.closeSize, height: Self.closeSize)
    }

    /// The Restore button on a removed frame.
    var restoreRect: CGRect {
        CGRect(x: imageRect.midX - 60, y: imageRect.midY - 18, width: 120, height: 36)
    }

    // MARK: Cropping

    /// From a drag on the current frame to raw-frame pixels. Nil when the frame's sizes aren't known.
    var cropMapping: CropMapping? {
        guard let tile, tile.renderedSize.width > 0, tile.renderedSize.height > 0, tile.frameSize.width > 0 else { return nil }
        return CropMapping(imageRect: imageRect, renderedSize: tile.renderedSize, stripHeight: tile.stripHeight,
                           savedCrop: tile.renderedCrop, frameSize: tile.frameSize)
    }

    /// The selection on the current frame, in view points: the drag under way, else the crop the frame will have.
    /// A frame cropped earlier shows only its crop, so its selection is all of what's shown. Nil with no crop, and
    /// on a removed frame.
    var selectionRect: CGRect? {
        guard let tile, !isRemoved, let mapping = cropMapping else { return nil }
        let area = mapping.screenRect
        if let downPoint, let dragPoint {
            let end = CGPoint(x: min(max(dragPoint.x, area.minX), area.maxX), y: min(max(dragPoint.y, area.minY), area.maxY))
            return CGRect(x: min(downPoint.x, end.x), y: min(downPoint.y, end.y),
                          width: abs(end.x - downPoint.x), height: abs(end.y - downPoint.y))
        }
        guard let crop = strip.selection.crop(for: tile.frameIndex) else { return nil }
        // The crop the capture already has is what the frame was rendered with.
        if strip.selection.cropChanges[tile.frameIndex] == nil { return area }
        // A crop from Apply to all can lie outside what a frame cropped earlier shows.
        return mapping.viewRect(for: crop) ?? area
    }

    /// Whether anything shows outside the selection, to dim.
    var dimsOutsideSelection: Bool {
        guard let selection = selectionRect, let area = cropMapping?.screenRect else { return false }
        return !selection.equalTo(area)
    }

    /// Apply to all frames and Reset: side by side, centred under the selection, and inside it when it reaches the
    /// bottom of the frame. Nil during a drag and on a frame with no crop.
    private var cropButtonRects: (applyAll: CGRect, reset: CGRect)? {
        guard dragPoint == nil, let selection = selectionRect, let area = cropMapping?.screenRect else { return nil }
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.cropButtonFont]
        let applyWidth = ((Self.applyAllTitle as NSString).size(withAttributes: attributes).width + 28).rounded(.up)
        let resetWidth = ((Self.resetTitle as NSString).size(withAttributes: attributes).width + 28).rounded(.up)
        let total = applyWidth + Self.cropButtonGap + resetWidth
        let margin = Self.cropButtonMargin
        let x = min(max(selection.midX - total / 2, area.minX + margin), max(area.maxX - margin - total, area.minX + margin))
        let below = selection.maxY + margin
        let y = below + Self.cropButtonHeight <= area.maxY - margin ? below : selection.maxY - margin - Self.cropButtonHeight
        return (CGRect(x: x.rounded(), y: y.rounded(), width: applyWidth, height: Self.cropButtonHeight),
                CGRect(x: (x + applyWidth + Self.cropButtonGap).rounded(), y: y.rounded(), width: resetWidth,
                       height: Self.cropButtonHeight))
    }

    var applyAllRect: CGRect? { cropButtonRects?.applyAll }

    var resetRect: CGRect? { cropButtonRects?.reset }

    /// A press that began on the frame's screen area and moved past the click distance is a crop drag, and stays one.
    private func isCropDrag(to point: CGPoint) -> Bool {
        guard let downPoint, !isRemoved, let mapping = cropMapping, mapping.screenRect.contains(downPoint) else { return false }
        return dragPoint != nil || !ClickOrDrag.isClick(from: downPoint, to: point)
    }

    private func applyCropToAll() {
        guard let tile, !isRemoved else { return }
        strip.selection.applyCropToAll(from: tile.frameIndex)
        needsDisplay = true
    }

    private func resetCrop() {
        guard let tile, !isRemoved else { return }
        strip.selection.resetCrop(tile.frameIndex)
        needsDisplay = true
    }

    /// A crops every frame like this one, and R resets this one; neither with ⌘ held. The key is read by its letter,
    /// so A is A on any Latin layout, and by its place on the keyboard when the layout has no such letter.
    private func handleCropKey(_ event: NSEvent) -> Bool {
        guard !event.modifierFlags.contains(.command) else { return false }
        let letter = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isLatin = letter.count == 1 && letter.unicodeScalars.allSatisfy { $0.isASCII && $0.properties.isAlphabetic }
        let isA = isLatin ? letter == "a" : Int(event.keyCode) == kVK_ANSI_A
        let isR = isLatin ? letter == "r" : Int(event.keyCode) == kVK_ANSI_R
        guard isA || isR else { return false }
        if isA { applyCropToAll() } else { resetCrop() }
        return true
    }

    // MARK: Input

    override func keyDown(with event: NSEvent) {
        if strip.handleFrameKey(event) {
            // A drag belongs to the frame it began on: flipping or removing the frame drops it.
            downPoint = nil
            dragPoint = nil
            frameChanged()
            return
        }
        if handleCropKey(event) { return }
        switch Int(event.keyCode) {
        case kVK_Escape, kVK_Space:
            onBack()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            onDone()
        default:
            super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
        dragPoint = nil
    }

    /// A drag that began on the frame draws the selection as it goes.
    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard isCropDrag(to: point) else { return }
        dragPoint = point
        needsDisplay = true
    }

    /// The end of a drag sets the frame's crop, or leaves things as they were when the selection is too small; a
    /// drag never presses anything. A click does what it always did, and never sets a crop.
    override func mouseUp(with event: NSEvent) {
        defer {
            downPoint = nil
            dragPoint = nil
        }
        guard let downPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        if isCropDrag(to: point) {
            if let tile, let crop = cropMapping?.crop(from: downPoint, to: point) {
                strip.selection.setCrop(crop, for: tile.frameIndex)
            }
            needsDisplay = true
            return
        }
        guard ClickOrDrag.isClick(from: downPoint, to: point) else { return }
        if closeRect.insetBy(dx: -6, dy: -6).contains(point) {
            onBack()
        } else if previousRect.contains(point) {
            strip.moveCurrent(by: -1)
            frameChanged()
        } else if nextRect.contains(point) {
            strip.moveCurrent(by: 1)
            frameChanged()
        } else if isRemoved && restoreRect.contains(point) {
            strip.selection.toggleCurrent()
            frameChanged()
        } else if let applyAllRect, applyAllRect.contains(point) {
            applyCropToAll()
        } else if let resetRect, resetRect.contains(point) {
            resetCrop()
        } else if !imageRect.contains(point) {
            onBack()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { loadImages() }
    }

    /// Redraws, and loads the full-size frames around the current one.
    private func frameChanged() {
        needsDisplay = true
        loadImages()
    }

    // MARK: Full-size frames

    /// Keeps the current frame and its neighbours at full size, loading any that are missing off the main thread.
    /// Until a frame is loaded, its strip thumbnail stands in.
    private func loadImages() {
        let wanted = Set((position - 1)...(position + 1)).filter { strip.tiles.indices.contains($0) }
        images = images.filter { wanted.contains($0.key) }
        let maxPixels = max(bounds.width, bounds.height) * (window?.backingScaleFactor ?? 2)
        for index in wanted where images[index] == nil && !loading.contains(index) {
            loading.insert(index)
            let url = strip.tiles[index].url
            Task { [weak self] in
                let image = await Task.detached { FrameViewerView.fullImage(url, maxPixels: maxPixels) }.value
                guard let self else { return }
                loading.remove(index)
                guard let image, abs(index - position) <= 1 else { return }
                images[index] = NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
                if index == position { needsDisplay = true }
            }
        }
    }

    /// A frame decoded now, at most `maxPixels` on its long side.
    nonisolated static func fullImage(_ url: URL, maxPixels: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        Self.backdrop.setFill()
        bounds.fill()
        guard let tile else { return }

        let rect = imageRect
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if let image = images[position] ?? tile.image {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                       hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)])
        } else {
            NSColor(white: 0.2, alpha: 1).setFill()
            rect.fill()
        }
        if isRemoved {
            NSColor(white: 0, alpha: 0.65).setFill()
            rect.fill()
        }
        drawSelection()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 1, alpha: 0.15).setStroke()
        path.stroke()
        if isRemoved { drawCapsule("Restore", in: restoreRect) }
        if let buttons = cropButtonRects {
            drawCropButton(Self.applyAllTitle, in: buttons.applyAll)
            drawCropButton(Self.resetTitle, in: buttons.reset)
        }

        drawCaption(tile.caption)
        drawSideButton(in: previousRect, pointingLeft: true, enabled: position > 0)
        drawSideButton(in: nextRect, pointingLeft: false, enabled: position < strip.tiles.count - 1)
        drawClose()
        // Centred, and cut short on a screen too narrow for it.
        let hintStyle = NSMutableParagraphStyle()
        hintStyle.lineBreakMode = .byTruncatingTail
        hintStyle.alignment = .center
        let hintAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12),
                                                             .foregroundColor: NSColor(white: 0.6, alpha: 1),
                                                             .paragraphStyle: hintStyle]
        let hintHeight = (Self.hint as NSString).size(withAttributes: hintAttributes).height
        (Self.hint as NSString).draw(in: CGRect(x: 16, y: bounds.maxY - (Self.bottomRoom + hintHeight) / 2,
                                                width: bounds.width - 32, height: hintHeight),
                                     withAttributes: hintAttributes)
    }

    /// The crop selection: everything outside it on the frame dims, and a 1 pt white edge marks it. The caption strip
    /// is no part of a crop, so it stays as it is. Called with the frame's shape as the clip.
    private func drawSelection() {
        guard let selection = selectionRect, let area = cropMapping?.screenRect, dimsOutsideSelection else { return }
        // On whole points, so the edge is one crisp line at any scale.
        let minX = selection.minX.rounded(), minY = selection.minY.rounded()
        let aligned = CGRect(x: minX, y: minY, width: selection.maxX.rounded() - minX, height: selection.maxY.rounded() - minY)
        let outside = NSBezierPath(rect: area)
        outside.append(NSBezierPath(rect: aligned))
        outside.windingRule = .evenOdd
        Self.dim.setFill()
        outside.fill()
        guard aligned.width >= 1, aligned.height >= 1 else { return }
        let edge = NSBezierPath(rect: aligned.insetBy(dx: 0.5, dy: 0.5))
        edge.lineWidth = 1
        NSColor.white.setStroke()
        edge.stroke()
    }

    /// The caption line's second part: whether the frame is removed, how many frames will be removed and cropped, and
    /// that a crop made earlier resets on close. e.g. `2 to remove · 1 to crop`.
    var status: String {
        let removed = strip.selection.removed.count, crops = strip.selection.cropCount
        let resets = tile.map { !isRemoved && strip.selection.isResetPending($0.frameIndex) } ?? false
        return [isRemoved ? "Removed" : nil, removed > 0 ? "\(removed) to remove" : nil,
                crops > 0 ? "\(crops) to crop" : nil, resets ? Self.resetsOnClose : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// e.g. `3/20 · 0:06 · Pressed Return`, then the status.
    private func drawCaption(_ caption: String) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let captionAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: style,
        ]
        let statusAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(white: 0.6, alpha: 1), .paragraphStyle: style,
        ]
        let status = status
        let available = closeRect.minX - 16 - Self.sideRoom
        let captionWidth = min((caption as NSString).size(withAttributes: captionAttributes).width.rounded(.up), available)
        let captionHeight = (caption as NSString).size(withAttributes: captionAttributes).height
        let y = (Self.topRoom - captionHeight) / 2
        (caption as NSString).draw(in: CGRect(x: Self.sideRoom, y: y, width: captionWidth, height: captionHeight),
                                   withAttributes: captionAttributes)
        guard !status.isEmpty else { return }
        let statusX = Self.sideRoom + captionWidth + 12
        let statusHeight = (status as NSString).size(withAttributes: statusAttributes).height
        (status as NSString).draw(in: CGRect(x: statusX, y: (Self.topRoom - statusHeight) / 2 + 1,
                                             width: max(closeRect.minX - 16 - statusX, 0), height: statusHeight),
                                  withAttributes: statusAttributes)
    }

    private func drawSideButton(in rect: CGRect, pointingLeft: Bool, enabled: Bool) {
        NSColor(white: 1, alpha: enabled ? 0.14 : 0.05).setFill()
        NSBezierPath(ovalIn: rect).fill()
        let chevron = NSBezierPath()
        let tip = pointingLeft ? rect.midX - 5 : rect.midX + 5
        let back = pointingLeft ? rect.midX + 3 : rect.midX - 3
        chevron.move(to: CGPoint(x: back, y: rect.midY - 9))
        chevron.line(to: CGPoint(x: tip, y: rect.midY))
        chevron.line(to: CGPoint(x: back, y: rect.midY + 9))
        chevron.lineWidth = 2.2
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        NSColor(white: 1, alpha: enabled ? 0.9 : 0.25).setStroke()
        chevron.stroke()
    }

    private func drawClose() {
        let rect = closeRect
        NSColor(white: 1, alpha: 0.14).setFill()
        NSBezierPath(ovalIn: rect).fill()
        let inset = rect.insetBy(dx: 9, dy: 9)
        let cross = NSBezierPath()
        cross.move(to: CGPoint(x: inset.minX, y: inset.minY))
        cross.line(to: CGPoint(x: inset.maxX, y: inset.maxY))
        cross.move(to: CGPoint(x: inset.maxX, y: inset.minY))
        cross.line(to: CGPoint(x: inset.minX, y: inset.maxY))
        cross.lineWidth = 1.8
        cross.lineCapStyle = .round
        NSColor.white.setStroke()
        cross.stroke()
    }

    /// A crop button. It can sit on the frame itself, so it's dark and solid enough to read on any screen content.
    private func drawCropButton(_ title: String, in rect: CGRect) {
        let capsule = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor(white: 0.1, alpha: 0.92).setFill()
        capsule.fill()
        NSColor(white: 1, alpha: 0.35).setStroke()
        capsule.lineWidth = 1
        capsule.stroke()
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.cropButtonFont, .foregroundColor: NSColor.white]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                                 withAttributes: attributes)
    }

    private func drawCapsule(_ title: String, in rect: CGRect) {
        NSColor(white: 1, alpha: 0.25).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                                 withAttributes: attributes)
    }
}

/// Full screen's panel: it takes the keys without activating the app, over the filmstrip and the cards.
final class FrameViewerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
