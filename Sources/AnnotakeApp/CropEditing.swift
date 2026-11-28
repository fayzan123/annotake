import AnnotakeCore
import AnnotakeExport
import CoreGraphics

/// Maps a drag in the full-screen viewer to a crop in raw-frame pixels (spec §3.4).
///
/// The viewer shows the rendered PNG: the frame, or the part of it kept by a crop made earlier, with the
/// caption strip under it. A drag covers only the screen area above the strip, and a drag on a cropped
/// frame is offset by that crop's origin, so the result is always in the raw frame's pixels.
struct CropMapping: Equatable {
    /// Where the rendered PNG is drawn, in view points (top-left origin).
    let imageRect: CGRect
    /// The rendered PNG's size in pixels.
    let renderedSize: CGSize
    /// The caption strip's height in those pixels.
    let stripHeight: Int
    /// The crop the PNG was rendered with.
    let savedCrop: PixelRect?
    /// The raw frame's size in pixels.
    let frameSize: CGSize

    init(imageRect: CGRect, renderedSize: CGSize, stripHeight: Int, savedCrop: PixelRect?, frameSize: CGSize) {
        self.imageRect = imageRect
        self.renderedSize = renderedSize
        self.stripHeight = stripHeight
        self.savedCrop = savedCrop
        self.frameSize = frameSize
    }

    /// The part of the raw frame the PNG shows, in raw-frame pixels.
    private var shown: PixelRect {
        PixelRect(x: savedCrop?.x ?? 0, y: savedCrop?.y ?? 0, width: Int(renderedSize.width),
                  height: Int(renderedSize.height) - stripHeight)
    }

    private var isUsable: Bool {
        shown.width > 0 && shown.height > 0 && imageRect.width > 0 && imageRect.height > 0
            && frameSize.width > 0 && frameSize.height > 0
    }

    /// The screen area of the drawn image, without the caption strip.
    var screenRect: CGRect {
        guard isUsable else { return .zero }
        return CGRect(x: imageRect.minX, y: imageRect.minY, width: imageRect.width,
                      height: imageRect.height * CGFloat(shown.height) / renderedSize.height)
    }

    /// The crop a drag selects. The drag may run in any direction and may end anywhere: the rectangle is
    /// normalized and clamped to the screen area. Nil when the drag starts outside `screenRect` or the
    /// result is under the minimum (CropRules).
    func crop(from start: CGPoint, to end: CGPoint) -> PixelRect? {
        let area = screenRect
        guard isUsable, start.x >= area.minX, start.x <= area.maxX, start.y >= area.minY, start.y <= area.maxY else {
            return nil
        }
        let end = CGPoint(x: min(max(end.x, area.minX), area.maxX), y: min(max(end.y, area.minY), area.maxY))
        let shown = shown
        let scaleX = CGFloat(shown.width) / area.width, scaleY = CGFloat(shown.height) / area.height
        func pixels(_ value: CGFloat, from origin: CGFloat, scale: CGFloat, limit: Int) -> Int {
            min(max(Int(((value - origin) * scale).rounded()), 0), limit)
        }
        let left = pixels(min(start.x, end.x), from: area.minX, scale: scaleX, limit: shown.width)
        let right = pixels(max(start.x, end.x), from: area.minX, scale: scaleX, limit: shown.width)
        let top = pixels(min(start.y, end.y), from: area.minY, scale: scaleY, limit: shown.height)
        let bottom = pixels(max(start.y, end.y), from: area.minY, scale: scaleY, limit: shown.height)
        return CropRules.clamped(PixelRect(x: shown.x + left, y: shown.y + top, width: right - left, height: bottom - top),
                                 frameWidth: Int(frameSize.width), frameHeight: Int(frameSize.height))
    }

    /// Where a crop sits in the view, for the dimmed overlay: the part of it that is shown. Nil when it
    /// lies outside what's shown.
    func viewRect(for crop: PixelRect) -> CGRect? {
        guard isUsable else { return nil }
        let area = screenRect, shown = shown
        let left = max(crop.x, shown.x), top = max(crop.y, shown.y)
        let right = min(crop.x + crop.width, shown.x + shown.width)
        let bottom = min(crop.y + crop.height, shown.y + shown.height)
        guard right > left, bottom > top else { return nil }
        let scaleX = area.width / CGFloat(shown.width), scaleY = area.height / CGFloat(shown.height)
        return CGRect(x: area.minX + CGFloat(left - shown.x) * scaleX, y: area.minY + CGFloat(top - shown.y) * scaleY,
                      width: CGFloat(right - left) * scaleX, height: CGFloat(bottom - top) * scaleY)
    }
}
