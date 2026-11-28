import AnnotakeCapture
import AnnotakeExport
import CoreGraphics

/// The area chooser's arithmetic for one screen (area design §4.2, §4.5): a drag to the area, and the
/// area to the frames a recording of it gives. Pure; AreaChooserView draws what it says.
struct AreaSelection {
    /// The screen in global points, top-left origin.
    let screenFrame: CGRect
    /// The screen's backing scale: pixels per point.
    let scale: CGFloat
    let settings: Settings

    init(screenFrame: CGRect, scale: CGFloat, settings: Settings) {
        self.screenFrame = screenFrame
        self.scale = scale
        self.settings = settings
    }

    /// The rectangle between two points of a drag, whichever way it went: in whole points, and clamped to
    /// the screen. A side with an odd number of pixels gives one point up: the frame's sides are even, so
    /// an odd side would be resampled and its text softened. That only happens at 1×.
    func area(from start: CGPoint, to end: CGPoint) -> CGRect {
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max(value.rounded(), low), high) }
        let x1 = clamp(start.x, screenFrame.minX, screenFrame.maxX), x2 = clamp(end.x, screenFrame.minX, screenFrame.maxX)
        let y1 = clamp(start.y, screenFrame.minY, screenFrame.maxY), y2 = clamp(end.y, screenFrame.minY, screenFrame.maxY)
        return CGRect(x: min(x1, x2), y: min(y1, y2), width: evenInPixels(abs(x2 - x1)), height: evenInPixels(abs(y2 - y1)))
    }

    /// The frames a recording of this area has, in pixels: the area's own pixels, shrunk only to fit the
    /// Frame size setting and, with the caption strip on, the tallest floored strip. It is the call the
    /// recording makes.
    func frameSize(for area: CGRect) -> OutputSize {
        guard area.width > 0, area.height > 0 else { return OutputSize(width: 0, height: 0) }
        return RecordingPipeline.outputSize(
            sourcePixels: CGSize(width: area.width * scale, height: area.height * scale), settings: settings, floors: true)
    }

    /// Frames of at least 400 × 200 px, the crop's minimum. Anything less was a slip (area design §4.2).
    func isLargeEnough(_ area: CGRect) -> Bool {
        let size = frameSize(for: area)
        return size.width >= CropRules.minimumWidth && size.height >= CropRules.minimumHeight
    }

    /// "1920 × 960"
    static func label(_ size: OutputSize) -> String {
        "\(size.width) × \(size.height)"
    }

    /// "Area: 1920 × 960 on Built-in Retina Display", for steps.md and the card.
    static func targetDescription(_ size: OutputSize, displayName: String) -> String {
        "Area: \(label(size)) on \(displayName)"
    }

    private func evenInPixels(_ points: CGFloat) -> CGFloat {
        let pixels = points * scale
        guard pixels == pixels.rounded(), Int(pixels) % 2 == 1 else { return points }
        return points - 1
    }
}
