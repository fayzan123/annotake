import AnnotakeCore
import Foundation

/// Whether rendered frames get the caption strip and click markers, and how those are sized. Stored with
/// the capture, so a re-render after a filmstrip trim matches the original.
public struct RenderOptions: Codable, Equatable, Sendable {
    public var captionStrip: Bool
    public var clickMarkers: Bool
    /// Every frame gets the crop's minimum caption and marker sizes (CropRules), cropped or not. Area
    /// recordings set it: their frames can be as narrow as a crop (area design §4.5). Written only when
    /// true, and missing from captures made before it, so a screen or window capture's manifest is what
    /// it always was.
    public var sizingFloors: Bool

    public init(captionStrip: Bool, clickMarkers: Bool, sizingFloors: Bool = false) {
        self.captionStrip = captionStrip
        self.clickMarkers = clickMarkers
        self.sizingFloors = sizingFloors
    }

    private enum CodingKeys: String, CodingKey {
        case captionStrip, clickMarkers, sizingFloors
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        captionStrip = try container.decode(Bool.self, forKey: .captionStrip)
        clickMarkers = try container.decode(Bool.self, forKey: .clickMarkers)
        sizingFloors = try container.decodeIfPresent(Bool.self, forKey: .sizingFloors) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(captionStrip, forKey: .captionStrip)
        try container.encode(clickMarkers, forKey: .clickMarkers)
        if sizingFloors { try container.encode(sizingFloors, forKey: .sizingFloors) }
    }
}

/// `.raw/capture.json`: what re-rendering needs, so the filmstrip and Recent Captures work after a
/// relaunch. Internal, not a public machine-readable format.
public struct CaptureManifest: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    /// e.g. "2026-09-23 at 14.05.12"
    public var name: String
    /// e.g. "Screen: Built-in Retina Display" or "Window: Google Chrome — Title"
    public var target: String
    public var created: Date
    public var render: RenderOptions
    /// The current frames, after trims.
    public var result: PickResult
    /// Frames removed in the filmstrip, in removal order.
    public var removed: [PickedFrame]
    /// Crops by frame index, in raw-frame pixels (spec §3.4). The raw frames stay whole; a re-render
    /// applies these. Written only when there are any, and missing from captures made before crops, so the
    /// version is unchanged and an older build can still open a cropped capture. (One with a frame saved by
    /// hand it can't: it doesn't know the keep reason `manual`.)
    public var crops: [Int: PixelRect]

    public init(name: String, target: String, created: Date, render: RenderOptions, result: PickResult,
                removed: [PickedFrame], crops: [Int: PixelRect] = [:]) {
        version = Self.currentVersion
        self.name = name
        self.target = target
        self.created = created
        self.render = render
        self.result = result
        self.removed = removed
        self.crops = crops
    }

    private enum CodingKeys: String, CodingKey {
        case version, name, target, created, render, result, removed, crops
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        name = try container.decode(String.self, forKey: .name)
        target = try container.decode(String.self, forKey: .target)
        created = try container.decode(Date.self, forKey: .created)
        render = try container.decode(RenderOptions.self, forKey: .render)
        result = try container.decode(PickResult.self, forKey: .result)
        removed = try container.decode([PickedFrame].self, forKey: .removed)
        crops = try container.decodeIfPresent([Int: PixelRect].self, forKey: .crops) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(name, forKey: .name)
        try container.encode(target, forKey: .target)
        try container.encode(created, forKey: .created)
        try container.encode(render, forKey: .render)
        try container.encode(result, forKey: .result)
        try container.encode(removed, forKey: .removed)
        if !crops.isEmpty { try container.encode(crops, forKey: .crops) }
    }
}
