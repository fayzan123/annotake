@testable import AnnotakeApp
import AnnotakeCore
import Foundation
import Testing

struct PillTextTests {
    @Test func holdText() {
        #expect(PillText.recording(mode: .hold, elapsed: 4, frames: 3, maxFrames: 20, trigger: .rightCommand)
                == "● 0:04 · 3 frames · release ⌘ to stop")
    }

    @Test func handsFreeText() {
        #expect(PillText.recording(mode: .handsFree, elapsed: 12, frames: 5, maxFrames: 20, trigger: .rightCommand)
                == "● 0:12 · 5 frames · double-tap ⌘ to stop · ⌘Esc cancels")
    }

    @Test func pastTheCapItKeepsTheBest() {
        #expect(PillText.recording(mode: .hold, elapsed: 34, frames: 27, maxFrames: 20, trigger: .rightCommand)
                == "● 0:34 · best 20 of 27 · release ⌘ to stop")
    }

    @Test func atTheCapItCountsNormally() {
        #expect(PillText.recording(mode: .hold, elapsed: 4, frames: 20, maxFrames: 20, trigger: .rightCommand)
                == "● 0:04 · 20 frames · release ⌘ to stop")
    }

    @Test func singularFrame() {
        #expect(PillText.recording(mode: .hold, elapsed: 1, frames: 1, maxFrames: 20, trigger: .rightCommand)
                == "● 0:01 · 1 frame · release ⌘ to stop")
    }

    @Test func optionAndFnTriggers() {
        #expect(PillText.recording(mode: .hold, elapsed: 4, frames: 3, maxFrames: 20, trigger: .rightOption)
                == "● 0:04 · 3 frames · release ⌥ to stop")
        #expect(PillText.recording(mode: .handsFree, elapsed: 12, frames: 5, maxFrames: 20, trigger: .rightOption)
                == "● 0:12 · 5 frames · double-tap ⌥ to stop · ⌥Esc cancels")
        #expect(PillText.recording(mode: .hold, elapsed: 4, frames: 3, maxFrames: 20, trigger: .fn)
                == "● 0:04 · 3 frames · release fn to stop")
        #expect(PillText.recording(mode: .handsFree, elapsed: 12, frames: 5, maxFrames: 20, trigger: .fn)
                == "● 0:12 · 5 frames · double-tap fn to stop · fn+Esc cancels")
    }

    // MARK: - A frame saved by hand (spec §3.2)

    /// For a second after a save, the last part reads `frame saved` in place of the stop hint, so the timer and
    /// the count stay where they are.
    @Test func justSavedReplacesTheHint() {
        #expect(PillText.recording(mode: .hold, elapsed: 4, frames: 4, maxFrames: 20, trigger: .rightCommand,
                                   justSaved: true)
                == "● 0:04 · 4 frames · frame saved")
        #expect(PillText.recording(mode: .handsFree, elapsed: 12, frames: 5, maxFrames: 20, trigger: .rightCommand,
                                   justSaved: true)
                == "● 0:12 · 5 frames · frame saved")
        #expect(PillText.recording(mode: .hold, elapsed: 34, frames: 27, maxFrames: 20, trigger: .fn, justSaved: true)
                == "● 0:34 · best 20 of 27 · frame saved")
        #expect(PillText.recording(mode: .hold, elapsed: 4, frames: 4, maxFrames: 20, trigger: .rightCommand,
                                   justSaved: false)
                == "● 0:04 · 4 frames · release ⌘ to stop")
        #expect(PillText.frameSaved == "frame saved")
    }

    @Test func theConfirmationLastsOneSecond() {
        #expect(PillText.savedDuration == 1)
        #expect(!PillText.justSaved(savedAt: nil, now: 10))
        #expect(PillText.justSaved(savedAt: 10, now: 10))
        #expect(PillText.justSaved(savedAt: 10, now: 10.99))
        #expect(!PillText.justSaved(savedAt: 10, now: 11))
    }

    /// No test builds SessionController or RecordingPipeline: either would start the screen recording engine. These
    /// lines carry a save from the picker to the pill and the sound.
    @Test func aSaveReachesThePillAndTheSound() throws {
        let pipeline = try Self.sourceLines("Sources/AnnotakeApp/RecordingPipeline.swift")
        #expect(pipeline.contains("var onSaved: (@MainActor @Sendable () -> Void)?"))
        let saved = try #require(pipeline.firstIndex(of: "case .saved:"), "the pipeline handles a save")
        #expect(pipeline[saved + 1] == "saved = true")
        let count = try #require(pipeline.firstIndex(of: "if count != reportedCandidates {"))
        let report = try #require(pipeline.firstIndex(of: "if saved, let callback = onSaved {"), "the pipeline reports it")
        #expect(count < report, "after the count, so the pill shows the new count with the confirmation")

        let controller = try Self.sourceLines("Sources/AnnotakeApp/SessionController.swift")
        #expect(controller.contains("pipeline.onSaved = { [weak self] in self?.frameSaved(for: recording) }"))
        let handler = try #require(controller.firstIndex { $0.hasPrefix("private func frameSaved(for recording: Recording)") })
        let end = try #require(controller[handler...].firstIndex(of: "}"))
        let body = controller[handler..<end]
        #expect(body.contains("guard recording === current else { return }"))
        #expect(body.contains("refreshPill()"), "the pill is refreshed at once")
        #expect(body.contains("if machine.sounds { Sounds.playSaved() }"), "the sound follows the Sounds setting")
        #expect(controller.contains("justSaved: PillText.justSaved(savedAt: recording.savedAt, now: time))"))
    }

    @Test func messages() {
        #expect(PillText.message(.screenRecordingNeeded) == "Screen Recording permission needed")
        #expect(PillText.message(.couldNotStart) == "Couldn't start recording — try again")
        #expect(PillText.message(.cannotSave) == "Can't save to the captures folder — check the save location")
        #expect(PillText.message(.note("Window not found — recording your screen"))
                == "Window not found — recording your screen")
    }

    /// The button each message offers: Open Settings opens System Settings, and only for Screen Recording.
    @Test func buttons() {
        #expect(PillButton(for: .screenRecordingNeeded) == .openSettings)
        #expect(PillButton(for: .couldNotStart) == nil)
        #expect(PillButton(for: .cannotSave) == nil)
        #expect(PillButton(for: .note("Window not found — recording your screen")) == nil)
        #expect(PillButton.openSettings.title == "Open Settings")
    }

    /// A source file's lines, whole and trimmed, so that a line commented out doesn't count. A test looks its lines
    /// up before #expect or #require sees them, so that a failure names what's missing instead of printing the file.
    static func sourceLines(_ path: String) throws -> [String] {
        let url = try EmailConsentTests.repositoryRoot().appending(path: path)
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
