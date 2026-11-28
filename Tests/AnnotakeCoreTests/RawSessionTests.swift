import AnnotakeCore
import Foundation
import Testing

struct RawSessionTests {
    /// A fresh directory under the temp folder, removed by the caller.
    func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "annotake-tests-\(UUID().uuidString)")
    }

    @Test func roundTripPreservesSession() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = Scenes.clickFlow()

        try RawSessionIO.write(session, to: directory)
        #expect(try RawSessionIO.read(from: directory) == session)
    }

    @Test func roundTripPreservesContextSource() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = Scenes.windowRecording()

        try RawSessionIO.write(session, to: directory)
        let json = try String(contentsOf: directory.appending(path: "session.json"), encoding: .utf8)
        #expect(json.contains(#""contextSource" : "recordedWindow""#))
        #expect(try RawSessionIO.read(from: directory) == session)
    }

    /// Sessions saved before window recordings named their window follow focus, and focus sessions are
    /// still written the same way.
    @Test func olderSessionsFollowFocus() throws {
        let fixture = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appending(path: "synthetic-click-flow")
        #expect(try RawSessionIO.read(from: fixture).contextSource == .focus)

        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try RawSessionIO.write(Scenes.clickFlow(), to: directory)
        let json = try String(contentsOf: directory.appending(path: "session.json"), encoding: .utf8)
        #expect(!json.contains("contextSource"))
    }

    @Test func corruptTilesThrows() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try RawSessionIO.write(Scenes.clickFlow(), to: directory)

        let tiles = directory.appending(path: "tiles.bin")
        try Data(contentsOf: tiles).dropLast().write(to: tiles)
        let bytes = 7 * 240 * FrameSignature.valuesPerTile
        #expect(throws: RawSessionError.corruptTiles(expectedBytes: bytes, actualBytes: bytes - 1)) {
            try RawSessionIO.read(from: directory)
        }
    }

    @Test func unsupportedVersionThrows() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try RawSessionIO.write(Scenes.clickFlow(), to: directory)

        let sessionFile = directory.appending(path: "session.json")
        let json = try String(contentsOf: sessionFile, encoding: .utf8)
        #expect(json.contains(#""version" : 1"#))
        try json.replacingOccurrences(of: #""version" : 1"#, with: #""version" : 99"#)
            .write(to: sessionFile, atomically: true, encoding: .utf8)
        #expect(throws: RawSessionError.unsupportedVersion(99)) {
            try RawSessionIO.read(from: directory)
        }
    }

    // MARK: - Frames saved by hand

    /// Manifests written before frames could be saved by hand have no `pinned` key.
    @Test func pickedFrameWithoutPinnedDecodes() throws {
        let json = #"""
        {"frameIndex": 7, "time": 1.5, "context": {"app": "Finder", "window": "Downloads"},
         "actions": [{"pressedReturn": {}}], "reason": "commit"}
        """#
        let frame = try JSONDecoder().decode(PickedFrame.self, from: Data(json.utf8))
        #expect(frame.pinned == false)
        #expect(frame == PickedFrame(frameIndex: 7, time: 1.5, context: FrameContext(app: "Finder", window: "Downloads"),
                                     actions: [.pressedReturn], reason: .commit))

        let pinned = PickedFrame(frameIndex: 7, time: 1.5, context: FrameContext(app: "Finder", window: nil),
                                 actions: [], reason: .manual, pinned: true)
        let data = try JSONEncoder().encode(pinned)
        let decoded = try JSONDecoder().decode(PickedFrame.self, from: data)
        #expect(decoded == pinned)
        #expect(decoded.pinned)
    }

    /// A frame that isn't pinned is written as it was before, so a capture without a save is unchanged.
    @Test func unpinnedFrameIsWrittenWithoutTheKey() throws {
        let frame = PickedFrame(frameIndex: 1, time: 0, context: FrameContext(app: "Finder", window: nil),
                                actions: [], reason: .start)
        let json = try #require(String(data: JSONEncoder().encode(frame), encoding: .utf8))
        #expect(!json.contains("pinned"))
    }

    @Test func pickedFrameCopiesPinnedFromKept() {
        var kept = SceneBuilder.keptStub(index: 3, time: 1)
        #expect(PickedFrame(kept).pinned == false)
        kept.pinned = true
        #expect(PickedFrame(kept).pinned)
    }

    @Test(arguments: [InputEventKind.saveArmed, .saveFrame, .saveDisarmed])
    func saveEventsRoundTrip(kind: InputEventKind) throws {
        let event = InputEvent(time: 1, kind: kind)
        let data = try JSONEncoder().encode(event)
        #expect(try JSONDecoder().decode(InputEvent.self, from: data) == event)
    }

    @Test func sessionWithSaveEventsRoundTrips() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var session = Scenes.clickFlow()
        session.events += [InputEvent(time: 6.5, kind: .saveArmed), InputEvent(time: 6.6, kind: .saveFrame),
                           InputEvent(time: 6.7, kind: .saveArmed), InputEvent(time: 6.8, kind: .saveDisarmed)]
        try RawSessionIO.write(session, to: directory)
        #expect(try RawSessionIO.read(from: directory) == session)
    }

    /// A build from before saves can't read the reason `manual`, so it can't open a capture that holds a saved
    /// frame: its Recent Captures skips it. Every other capture this build writes still opens there, which is why
    /// `pinned` is written only when true and the reasons older builds know keep their names.
    @Test func onlyASavedFrameCarriesAReasonOlderBuildsDoNotKnow() throws {
        let known = ["start", "beforeAction", "click", "commit", "switchApp", "typing", "scroll", "visual", "stop"]
        for reason in known {
            #expect(KeepReason(rawValue: reason) != nil)
        }
        #expect(KeepReason.manual.rawValue == "manual")
        let result = SessionReplayer.run(Scenes.clickFlow()).result
        let json = try #require(String(data: JSONEncoder().encode(result), encoding: .utf8))
        #expect(!json.contains("manual") && !json.contains("pinned"))
    }
}
