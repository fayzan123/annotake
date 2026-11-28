import AnnotakeCore

/// The limits on a frame's crop (spec §3.4, §4.2). A crop is a rectangle in raw-frame pixels.
public enum CropRules {
    /// A crop under 400 × 200 is ignored: 400 px is the narrowest width a caption is laid out for.
    public static let minimumWidth = 400, minimumHeight = 200
    /// A cropped frame's caption is laid out as if the frame were at least this wide (16 px line 1), and
    /// its click markers as if at least this wide (12 px radius). Width ÷ 64 would be 6 px text on a
    /// 400 px crop.
    public static let captionSizingFloor = 1024, markerSizingFloor = 960
    /// No finished image is larger than this on either side (OutputSizing.maxSide).
    public static let maxSide = 2000

    /// The tallest caption strip a cropped frame of this width can get.
    public static func stripReserve(forWidth width: Int) -> Int {
        CaptionLayout.maxStripHeight(forWidth: max(width, captionSizingFloor))
    }

    /// The crop clamped to the frame, or nil when what's left is under the minimum. With `stripReserve`
    /// (the tallest floored caption strip, or 0 with the strip off), the height is also cut from the
    /// bottom so crop + strip never exceeds `maxSide`.
    public static func clamped(_ crop: PixelRect, frameWidth: Int, frameHeight: Int, stripReserve: Int = 0) -> PixelRect? {
        let minX = max(crop.x, 0), minY = max(crop.y, 0)
        let maxX = min(crop.x + crop.width, frameWidth)
        let maxY = min(crop.y + crop.height, frameHeight, minY + maxSide - stripReserve)
        let width = maxX - minX, height = maxY - minY
        guard width >= minimumWidth, height >= minimumHeight else { return nil }
        return PixelRect(x: minX, y: minY, width: width, height: height)
    }
}
