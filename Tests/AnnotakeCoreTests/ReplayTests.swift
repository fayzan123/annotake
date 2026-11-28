import AnnotakeCore
import Foundation
import Testing

struct ReplayTests {
    @Test func clickFlowPicksExpectedFrames() {
        let result = SessionReplayer.run(Scenes.clickFlow()).result
        #expect(result.frames.map(\.frameIndex) == [0, 1, 2, 5, 6])
        #expect(result.summaries == [
            #"Clicked button "Open""#,
            #"Clicked checkbox "Remember me""#,
            #"Typed in field "Email""#,
            "Pressed Return",
            "End",
        ])
        #expect(result.candidateCount == 5)
    }

    @Test func replayMatchesHarness() {
        let session = Scenes.clickFlow()
        var harness = PickerHarness(geometry: session.geometry, context: session.initialContext)
        // Both lists are in time order; frames go before events at equal times.
        var frames = session.frames[...]
        for event in session.events {
            while let frame = frames.first, frame.time <= event.time {
                harness.frame(frame)
                frames = frames.dropFirst()
            }
            harness.event(event)
        }
        for frame in frames {
            harness.frame(frame)
        }
        harness.stop(at: session.stopTime)

        #expect(harness.picker.result() == SessionReplayer.run(session).result)
    }

    /// A window recording replays with its line 2 naming the recorded window.
    @Test func windowRecordingReplaysRecordedWindowContext() {
        let result = SessionReplayer.run(Scenes.windowRecording()).result
        #expect(result.frames.map(\.context) == [Scenes.downloads, Scenes.downloads,
                                                 FrameContext(app: "Finder", window: "Documents")])
        #expect(result.summaries == ["Switched to Code — main.swift — annotake", "Screen changed", "End"])
    }

    @Test func reportListsKeepsAndPicks() {
        let session = Scenes.clickFlow()
        let report = ReplayReport.render(SessionReplayer.run(session), session: session)
        #expect(report.contains("keep     #1  click"))
        #expect(report.contains("picked 5 of 5 candidates"))
        #expect(report.contains("5/5 · 0:06 · End"))
    }

    // MARK: - Frames saved by hand

    @Test func sessionWithASaveReplaysTheSame() throws {
        let session = Scenes.savedTooltip()
        let outcome = SessionReplayer.run(session)
        #expect(SessionReplayer.run(session) == outcome)

        #expect(outcome.result.frames.map(\.frameIndex) == [0, 1, 3])
        #expect(outcome.result.frames.map(\.pinned) == [false, true, false])
        #expect(outcome.result.frames[1].reason == .manual)
        #expect(outcome.result.summaries == ["Start", "Saved manually", "End"])
        #expect(outcome.result.candidateCount == 3)

        // Through the files annotake-replay reads.
        let directory = FileManager.default.temporaryDirectory.appending(path: "annotake-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try RawSessionIO.write(session, to: directory)
        #expect(SessionReplayer.run(try RawSessionIO.read(from: directory)) == outcome)
    }

    @Test func reportListsSaves() {
        let session = Scenes.savedTooltip()
        let report = ReplayReport.render(SessionReplayer.run(session), session: session)
        #expect(report.contains("0:01.50  keep     #1  manual"))
        #expect(report.contains("0:01.70  saved    #1"))
        #expect(report.contains("0:03.20  discard  #3"))
        #expect(report.contains("keep     #3  visual"))
        #expect(report.contains("2/3 · 0:01 · Saved manually"))
    }

    /// A save in the click flow lands on a frame the picker would have kept anyway: the same frames,
    /// one of them pinned.
    @Test func saveOnAFrameThePickerKeepsChangesOnlyThePin() {
        var session = Scenes.clickFlow()
        session.events.insert(InputEvent(time: 5.0, kind: .saveFrame), at: 9)
        let result = SessionReplayer.run(session).result
        #expect(result.frames.map(\.frameIndex) == [0, 1, 2, 5, 6])
        #expect(result.frames.map(\.pinned) == [false, false, false, true, false])
        #expect(result.summaries == SessionReplayer.run(Scenes.clickFlow()).result.summaries)
    }
}
