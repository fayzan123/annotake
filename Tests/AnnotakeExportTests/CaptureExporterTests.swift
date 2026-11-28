import AnnotakeCore
import AnnotakeExport
import Foundation
import Testing

struct CaptureExporterTests {
    let name = "2026-09-23 at 14.05.12"
    let target = "Screen: Test Display"
    let created = Date(timeIntervalSince1970: 1_790_000_000)

    /// Raw frames 0, 1, 2 and 5 written; 0, 2 and 5 picked.
    func finishThreeFrames(in store: CaptureStore, candidateCount: Int = 4) throws -> FinishedCapture {
        let pending = try store.begin()
        try ExportFixtures.writeRawFrames([0, 1, 2, 5], into: pending)
        return try CaptureExporter.finish(pending, in: store, result: ExportFixtures.result(frameIndices: [0, 2, 5], candidateCount: candidateCount),
                                          name: name, target: target, created: created, options: ExportFixtures.options)
    }

    @Test func finishWritesEverything() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CaptureStore(root: root)
        let pending = try store.begin()
        try ExportFixtures.writeRawFrames([0, 1, 2, 5], into: pending)
        let result = ExportFixtures.result(frameIndices: [0, 2, 5], candidateCount: 4)

        let finished = try CaptureExporter.finish(pending, in: store, result: result, name: name, target: target,
                                                  created: created, options: ExportFixtures.options)

        let folder = finished.folder
        #expect(folder.path == root.appending(path: name).path)
        let pngs = result.frames.enumerated().map { Captions.fileName(number: $0 + 1, time: $1.time) }
        #expect(pngs == ["01_0m00s.png", "02_0m02s.png", "03_0m05s.png"])
        #expect(ExportFixtures.visibleFiles(folder) == pngs + ["steps.md"])
        #expect(finished.frameURLs.map(\.lastPathComponent) == pngs)
        #expect(try String(contentsOf: folder.appending(path: "steps.md"), encoding: .utf8)
                == StepsDocument.render(result, captureName: name, target: target))
        let manifest = try JSONDecoder().decode(CaptureManifest.self,
                                                from: Data(contentsOf: folder.appending(path: ".raw/capture.json")))
        #expect(manifest == finished.manifest)
        #expect(manifest == CaptureManifest(name: name, target: target, created: created, render: ExportFixtures.options,
                                            result: result, removed: []))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: ".annotake").path))
        let raw = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: ".raw").path)
        #expect(raw.filter { $0.hasPrefix("frame-") }.sorted()
                == ["frame-000000.png", "frame-000002.png", "frame-000005.png"])
        #expect(!FileManager.default.fileExists(atPath: pending.directory.path))
    }

    @Test func finishRendersCaptions() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishThreeFrames(in: CaptureStore(root: root))

        let first = try PNGFile.read(try #require(finished.frameURLs.first))
        #expect(first.width == ExportFixtures.width)
        #expect(first.height == ExportFixtures.height + CaptionLayout.stripHeight(lineCount1: 1, width: ExportFixtures.width))
    }

    @Test func finishFailureLeavesNothing() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CaptureStore(root: root)
        let pending = try store.begin()
        try ExportFixtures.writeRawFrames([0, 5], into: pending)

        #expect(throws: CaptureStoreError.missingRawFrame(frameIndex: 2)) {
            try CaptureExporter.finish(pending, in: store, result: ExportFixtures.result(frameIndices: [0, 2, 5], candidateCount: 3),
                                       name: name, target: target, created: created, options: ExportFixtures.options)
        }
        #expect(store.captures().isEmpty)
        #expect(ExportFixtures.visibleFiles(root).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: pending.directory.path))
    }

    @Test func removeRenumbers() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishThreeFrames(in: CaptureStore(root: root), candidateCount: 5)
        let oldThird = try #require(finished.frameURLs.last)

        let trimmed = try CaptureExporter.remove(frameIndices: [2], from: finished.folder)

        #expect(trimmed.manifest.result.frames.map(\.frameIndex) == [0, 5])
        let pngs = ExportFixtures.visibleFiles(finished.folder).filter { $0.hasSuffix(".png") }
        #expect(pngs == ["01_0m00s.png", "02_0m05s.png"])
        #expect(trimmed.frameURLs.map(\.lastPathComponent) == pngs)
        #expect(!FileManager.default.fileExists(atPath: oldThird.path))
        let steps = try String(contentsOf: finished.folder.appending(path: "steps.md"), encoding: .utf8)
        #expect(steps.contains("2 frames (from 5 candidates)"))
        #expect(steps == StepsDocument.render(trimmed.manifest.result, captureName: name, target: target))
        #expect(trimmed.manifest.result.frames[0].actions.last == ExportFixtures.click(2))
        #expect(trimmed.manifest.result.candidateCount == 5)
        #expect(trimmed.manifest.result.duration == finished.manifest.result.duration)
        #expect(trimmed.manifest.removed.map(\.frameIndex) == [2])
        #expect(FileManager.default.fileExists(atPath: finished.folder.appending(path: ".raw/removed/frame-000002.png").path))
        #expect(!FileManager.default.fileExists(atPath: finished.folder.appending(path: ".raw/frame-000002.png").path))
        #expect(try CaptureExporter.load(finished.folder) == trimmed)
    }

    @Test func removeAllThrows() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishThreeFrames(in: CaptureStore(root: root))
        let before = ExportFixtures.tree(finished.folder)
        let stepsBefore = try Data(contentsOf: finished.folder.appending(path: "steps.md"))

        #expect(throws: CaptureStoreError.cannotRemoveAllFrames) {
            try CaptureExporter.remove(frameIndices: [0, 2, 5], from: finished.folder)
        }
        #expect(ExportFixtures.tree(finished.folder) == before)
        #expect(try Data(contentsOf: finished.folder.appending(path: "steps.md")) == stepsBefore)
    }

    @Test func loadMatchesFinish() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishThreeFrames(in: CaptureStore(root: root))
        #expect(try CaptureExporter.load(finished.folder) == finished)
    }

    // MARK: - Crops (spec §3.4)

    /// Four 1000 × 600 raw frames, all picked: indices 0, 1, 2 and 5.
    func finishLargeFrames(in store: CaptureStore) throws -> FinishedCapture {
        let pending = try store.begin()
        try ExportFixtures.writeLargeRawFrames([0, 1, 2, 5], into: pending)
        return try CaptureExporter.finish(pending, in: store,
                                          result: ExportFixtures.result(frameIndices: [0, 1, 2, 5], candidateCount: 4),
                                          name: name, target: target, created: created, options: ExportFixtures.options)
    }

    let rect = PixelRect(x: 400, y: 200, width: 500, height: 300)

    func width(of url: URL) throws -> Int { try PNGFile.read(url).width }

    @Test func editCropsAndRemovesInOnePass() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))

        let edited = try CaptureExporter.edit(removing: [1], crops: [2: rect], in: finished.folder)

        #expect(edited.manifest.result.frames.map(\.frameIndex) == [0, 2, 5])
        let pngs = ExportFixtures.visibleFiles(finished.folder).filter { $0.hasSuffix(".png") }
        #expect(pngs == ["01_0m00s.png", "02_0m02s.png", "03_0m05s.png"])
        #expect(edited.frameURLs.map(\.lastPathComponent) == pngs)
        #expect(try edited.frameURLs.map(width(of:)) == [1000, 500, 1000])
        #expect(edited.manifest.crops == [2: rect])
        #expect(edited.manifest.removed.map(\.frameIndex) == [1])
        #expect(edited.manifest.result.frames[0].actions.last == ExportFixtures.click(1))   // merged as a removal does
        #expect(FileManager.default.fileExists(atPath: finished.folder.appending(path: ".raw/removed/frame-000001.png").path))
        #expect(!FileManager.default.fileExists(atPath: finished.folder.appending(path: ".raw/frame-000001.png").path))
        // The raw frame is whole: a crop never touches the original pixels.
        #expect(try width(of: finished.folder.appending(path: ".raw/frame-000002.png")) == 1000)
        #expect(!FileManager.default.fileExists(atPath: finished.folder.appending(path: ".raw/staging").path))
        #expect(try CaptureExporter.load(finished.folder) == edited)

        // The cropped PNG shows the crop: the raw frame's white block now starts at its top-left corner.
        let cropped = try PNGFile.read(edited.frameURLs[1])
        #expect(cropped.height == 300 + FrameRenderer.stripHeight(
            line1: Captions.line1(for: edited.manifest.result.frames[1], number: 2, total: 3), width: 500,
            options: ExportFixtures.options, cropped: true))
    }

    @Test func editResetRestoresTheFullFrame() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        let before = try Data(contentsOf: finished.frameURLs[2])
        _ = try CaptureExporter.edit(removing: [], crops: [2: rect], in: finished.folder)
        #expect(try width(of: finished.frameURLs[2]) == 500)

        let reset = try CaptureExporter.edit(removing: [], crops: [2: nil], in: finished.folder)

        #expect(reset.manifest.crops.isEmpty)
        #expect(try width(of: reset.frameURLs[2]) == 1000)
        #expect(try PNGFile.read(reset.frameURLs[2]).height == PNGFile.read(finished.frameURLs[0]).height)
        // Back to what it was before the crop, and so is the manifest.
        #expect(try Data(contentsOf: reset.frameURLs[2]) == before)
        #expect(reset.manifest == finished.manifest)
    }

    /// Captures made before crops existed have no `crops` key, and a capture with no crop is still written
    /// without one.
    @Test func manifestWithoutCropsLoads() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        let json = try String(contentsOf: finished.folder.appending(path: ".raw/capture.json"), encoding: .utf8)
        #expect(!json.contains("crops"))
        #expect(!json.contains("pinned"))
        #expect(json.contains(#""version" : 1"#))

        let loaded = try CaptureExporter.load(finished.folder)
        #expect(loaded.manifest.crops == [:])

        let edited = try CaptureExporter.edit(removing: [], crops: [5: rect], in: finished.folder)
        #expect(edited.manifest.crops == [5: rect])
        #expect(try width(of: edited.frameURLs[3]) == 500)
        let written = try String(contentsOf: finished.folder.appending(path: ".raw/capture.json"), encoding: .utf8)
        #expect(written.contains(#""crops""#))
        #expect(try CaptureExporter.load(finished.folder).manifest.crops == [5: rect])
    }

    @Test func failedEditLeavesTheCaptureAsItWas() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        try FileManager.default.removeItem(at: finished.folder.appending(path: ".raw/frame-000005.png"))
        let before = ExportFixtures.contents(finished.folder)
        let treeBefore = ExportFixtures.tree(finished.folder)
        #expect(before.count > 8)

        #expect(throws: CaptureStoreError.missingRawFrame(frameIndex: 5)) {
            try CaptureExporter.edit(removing: [1], crops: [2: rect], in: finished.folder)
        }
        #expect(ExportFixtures.contents(finished.folder) == before)
        #expect(ExportFixtures.tree(finished.folder) == treeBefore)   // no staging folder left behind
    }

    @Test func editWithNothingToDoLeavesTheCaptureUntouched() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        _ = try CaptureExporter.edit(removing: [], crops: [2: rect], in: finished.folder)
        let dates = try finished.frameURLs.map {
            try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date
        }
        let before = ExportFixtures.contents(finished.folder)

        // No removal, a reset of a frame that has no crop, and the crop a frame already has.
        let same = try CaptureExporter.edit(removing: [], crops: [0: nil, 2: rect], in: finished.folder)
        #expect(same == (try CaptureExporter.load(finished.folder)))
        #expect(ExportFixtures.contents(finished.folder) == before)
        let after = try finished.frameURLs.map {
            try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date
        }
        #expect(after == dates)
        #expect(try CaptureExporter.edit(removing: [], crops: [:], in: finished.folder).manifest.crops == [2: rect])
    }

    @Test func editDropsTheCropOfARemovedFrame() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        _ = try CaptureExporter.edit(removing: [], crops: [2: rect, 5: rect], in: finished.folder)

        let removed = try CaptureExporter.edit(removing: [2], crops: [:], in: finished.folder)
        #expect(removed.manifest.crops == [5: rect])
        #expect(try removed.frameURLs.map(width(of:)) == [1000, 1000, 500])

        // Cropped and removed in the same pass: the crop goes with the frame.
        let both = try CaptureExporter.edit(removing: [5], crops: [5: PixelRect(x: 0, y: 0, width: 600, height: 400)],
                                            in: finished.folder)
        #expect(both.manifest.crops.isEmpty)
    }

    @Test func aCropForAFrameThatIsNotThereIsIgnored() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        let edited = try CaptureExporter.edit(removing: [], crops: [99: rect], in: finished.folder)
        #expect(edited == finished)
    }

    @Test func aCropSurvivesALaterRemovalAndRecrop() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        _ = try CaptureExporter.edit(removing: [], crops: [2: rect], in: finished.folder)

        let trimmed = try CaptureExporter.remove(frameIndices: [1], from: finished.folder)
        #expect(trimmed.manifest.crops == [2: rect])
        #expect(try trimmed.frameURLs.map(width(of:)) == [1000, 500, 1000])

        let narrower = PixelRect(x: 450, y: 220, width: 420, height: 250)
        let recropped = try CaptureExporter.edit(removing: [], crops: [2: narrower], in: finished.folder)
        #expect(recropped.manifest.crops == [2: narrower])
        #expect(try width(of: recropped.frameURLs[1]) == 420)
    }

    @Test func editRemovingEveryFrameThrows() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        let before = ExportFixtures.contents(finished.folder)
        #expect(throws: CaptureStoreError.cannotRemoveAllFrames) {
            try CaptureExporter.edit(removing: [0, 1, 2, 5], crops: [2: rect], in: finished.folder)
        }
        #expect(ExportFixtures.contents(finished.folder) == before)
    }

    /// A pinned frame keeps its pin and its caption through an edit.
    @Test func editKeepsPinnedFrames() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CaptureStore(root: root)
        let pending = try store.begin()
        try ExportFixtures.writeLargeRawFrames([0, 1, 2], into: pending)
        let frames = [
            PickedFrame(frameIndex: 0, time: 0, context: ExportFixtures.context, actions: [], reason: .start),
            PickedFrame(frameIndex: 1, time: 1, context: ExportFixtures.context, actions: [], reason: .manual, pinned: true),
            PickedFrame(frameIndex: 2, time: 2, context: ExportFixtures.context, actions: [], reason: .stop),
        ]
        let finished = try CaptureExporter.finish(pending, in: store,
                                                  result: PickResult(frames: frames, candidateCount: 3, duration: 3),
                                                  name: name, target: target, created: created, options: ExportFixtures.options)
        #expect(try String(contentsOf: finished.folder.appending(path: "steps.md"), encoding: .utf8).contains("Saved manually"))

        let edited = try CaptureExporter.edit(removing: [], crops: [1: rect], in: finished.folder)
        #expect(edited.manifest.result.frames.map(\.pinned) == [false, true, false])
        #expect(try CaptureExporter.load(finished.folder).manifest.result.frames[1].pinned)
    }
    // MARK: - Sizing floors (area design §4.5)

    static let floored = RenderOptions(captionStrip: true, clickMarkers: true, sizingFloors: true)

    /// Captures made before area recording have no `sizingFloors` key, and a screen or window capture is still
    /// written without one, so its manifest is what the build before wrote.
    @Test func manifestWithoutSizingFloorsLoads() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = try finishLargeFrames(in: CaptureStore(root: root))
        let json = try String(contentsOf: finished.folder.appending(path: ".raw/capture.json"), encoding: .utf8)
        #expect(!json.contains("sizingFloors"))
        #expect(try CaptureExporter.load(finished.folder).manifest.render
            == RenderOptions(captionStrip: true, clickMarkers: true, sizingFloors: false))

        let stored = Data(#"{"captionStrip":true,"clickMarkers":false}"#.utf8)
        let options = try JSONDecoder().decode(RenderOptions.self, from: stored)
        #expect(options == RenderOptions(captionStrip: true, clickMarkers: false))
        #expect(!options.sizingFloors)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try encoder.encode(options) == stored)
        #expect(try encoder.encode(RenderOptions(captionStrip: true, clickMarkers: false, sizingFloors: true))
            == Data(#"{"captionStrip":true,"clickMarkers":false,"sizingFloors":true}"#.utf8))
        #expect(try JSONDecoder().decode(RenderOptions.self, from: encoder.encode(Self.floored)) == Self.floored)
    }

    /// An area capture's manifest keeps the flag, so a re-render after a filmstrip removal has the floors still on.
    @Test func sizingFloorsSurviveARemoval() throws {
        let root = ExportFixtures.temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CaptureStore(root: root)
        let pending = try store.begin()
        try ExportFixtures.writeLargeRawFrames([0, 1, 2, 5], into: pending)
        let finished = try CaptureExporter.finish(
            pending, in: store, result: ExportFixtures.result(frameIndices: [0, 1, 2, 5], candidateCount: 4),
            name: name, target: "Area: 1000 × 600 on Test Display", created: created, options: Self.floored)
        // 1000 px wide, under the caption's floor: the strip is sized for 1024 px, not for the frame.
        let flooredStrip = CaptionLayout.stripHeight(lineCount1: 1, width: 1000, sizingWidth: 1024)
        #expect(flooredStrip == 70)
        #expect(flooredStrip > CaptionLayout.stripHeight(lineCount1: 1, width: 1000))
        #expect(try finished.frameURLs.map { try PNGFile.read($0).height } == [670, 670, 670, 670])
        #expect(finished.manifest.render == Self.floored)
        let json = try String(contentsOf: finished.folder.appending(path: ".raw/capture.json"), encoding: .utf8)
        #expect(json.contains(#""sizingFloors" : true"#))

        let trimmed = try CaptureExporter.remove(frameIndices: [1], from: finished.folder)

        #expect(trimmed.manifest.render == Self.floored)
        #expect(try trimmed.frameURLs.map { try PNGFile.read($0).height } == [670, 670, 670])
        #expect(try CaptureExporter.load(finished.folder) == trimmed)
        #expect(try CaptureExporter.load(finished.folder).manifest.render.sizingFloors)

        // A crop and its reset keep them too.
        let cropped = try CaptureExporter.edit(removing: [], crops: [2: rect], in: finished.folder)
        #expect(cropped.manifest.render == Self.floored)
        let reset = try CaptureExporter.edit(removing: [], crops: [2: nil], in: finished.folder)
        #expect(try reset.frameURLs.map { try PNGFile.read($0).height } == [670, 670, 670])
    }
}
