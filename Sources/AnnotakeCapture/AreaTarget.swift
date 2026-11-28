import CoreGraphics

/// An area of one display, in the three forms the capture needs (area design §5). All rects have a
/// top-left origin.
public struct AreaTarget: Sendable, Equatable {
    /// The area in global points: TargetMapping.screenRect.
    public let screenRect: CGRect
    /// The area in points relative to its display: SCStreamConfiguration.sourceRect.
    public let sourceRect: CGRect
    /// The area's size in the display's pixels.
    public let sourcePixels: CGSize

    /// The area is snapped to whole points, then clamped to the display. Nil when nothing is left.
    /// - Parameters:
    ///   - area: global points.
    ///   - displayFrame: the display in global points (DisplayInfo.frame).
    ///   - displayPixelSize: the display in pixels (DisplayInfo.pixelSize).
    public init?(area: CGRect, displayFrame: CGRect, displayPixelSize: CGSize) {
        guard displayFrame.width > 0, displayFrame.height > 0 else { return nil }
        let area = area.standardized
        let minX = max(area.minX.rounded(), displayFrame.minX), maxX = min(area.maxX.rounded(), displayFrame.maxX)
        let minY = max(area.minY.rounded(), displayFrame.minY), maxY = min(area.maxY.rounded(), displayFrame.maxY)
        guard maxX - minX >= 1, maxY - minY >= 1 else { return nil }
        screenRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        sourceRect = screenRect.offsetBy(dx: -displayFrame.minX, dy: -displayFrame.minY)
        sourcePixels = CGSize(width: screenRect.width * displayPixelSize.width / displayFrame.width,
                              height: screenRect.height * displayPixelSize.height / displayFrame.height)
    }
}
