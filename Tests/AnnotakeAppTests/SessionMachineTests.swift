@testable import AnnotakeApp
import AnnotakeCore
import Foundation
import Testing

struct SessionMachineTests {
    typealias Effect = SessionMachine.Effect

    func save(_ id: Int) -> [Effect] {
        [.stopEngine, .playStop, .hidePill, .showCard(captureID: id)]
    }

    /// A hold started at 0.25 and revealed at 0.8.
    func revealedHold(sounds: Bool = true) -> SessionMachine {
        var machine = SessionMachine(sounds: sounds)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        _ = machine.handle(.gesture(.revealHold), at: 0.8)
        return machine
    }

    func handsFree(at time: TimeInterval = 0) -> SessionMachine {
        var machine = SessionMachine(sounds: true)
        _ = machine.handle(.gesture(.startHandsFree), at: time)
        return machine
    }

    @Test func holdStartsSilently() {
        var machine = SessionMachine(sounds: true)
        #expect(machine.handle(.gesture(.startHold), at: 0.25) == [.startEngine(.hold)])
        #expect(machine.state == .recording(.hold, revealed: false, startedAt: 0.25))
    }

    @Test func revealShowsPill() {
        var machine = SessionMachine(sounds: true)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        #expect(machine.handle(.gesture(.revealHold), at: 0.8) == [.showPill(.hold), .playStart])
        #expect(machine.state == .recording(.hold, revealed: true, startedAt: 0.25))
    }

    @Test func releaseBeforeRevealDiscards() {
        var machine = SessionMachine(sounds: true)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        #expect(machine.handle(.gesture(.stopHold), at: 0.7) == [.discardEngine])
        #expect(machine.state == .idle)
    }

    @Test func releaseAfterRevealSaves() {
        var machine = revealedHold()
        #expect(machine.handle(.gesture(.stopHold), at: 3.0) == save(1))
        #expect(machine.state == .idle)
    }

    @Test func shortcutDiscards() {
        var machine = SessionMachine(sounds: true)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        #expect(machine.handle(.gesture(.discardHold), at: 0.5) == [.discardEngine])
        #expect(machine.state == .idle)
    }

    @Test func cancelDiscards() {
        var hold = revealedHold()
        #expect(hold.handle(.gesture(.cancel), at: 2) == [.discardEngine, .hidePill])
        #expect(hold.state == .idle)
        var free = handsFree()
        #expect(free.handle(.gesture(.cancel), at: 2) == [.discardEngine, .hidePill])
        #expect(free.state == .idle)
    }

    @Test func handsFreeShowsPillAtOnce() {
        var machine = SessionMachine(sounds: true)
        #expect(machine.handle(.gesture(.startHandsFree), at: 0) == [.startEngine(.handsFree), .showPill(.handsFree), .playStart])
        #expect(machine.state == .recording(.handsFree, revealed: true, startedAt: 0))
    }

    @Test func shortHandsFreeDiscarded() {
        var short = handsFree()
        #expect(short.handle(.gesture(.stopHandsFree), at: 0.4) == [.discardEngine, .hidePill])
        #expect(short.state == .idle)
        var long = handsFree()
        #expect(long.handle(.gesture(.stopHandsFree), at: 0.6) == save(1))
        #expect(long.state == .idle)
    }

    @Test func menuStartIsHandsFree() {
        var machine = SessionMachine(sounds: true)
        #expect(machine.handle(.menuStart, at: 0) == [.startEngine(.handsFree), .showPill(.handsFree), .playStart])
        #expect(machine.handle(.menuStop, at: 5) == save(1) + [.resetGestures])
        #expect(machine.state == .idle)
    }

    @Test func handsFreeAutoStopsWithoutFrames() {
        var machine = handsFree()
        #expect(machine.handle(.elapsed, at: 299) == [])
        #expect(machine.handle(.elapsed, at: 300) == save(1) + [.resetGestures])
        #expect(machine.state == .idle)
    }

    @Test func soundsOff() {
        var machine = SessionMachine(sounds: false)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        #expect(machine.handle(.gesture(.revealHold), at: 0.8) == [.showPill(.hold)])
        #expect(machine.handle(.gesture(.stopHold), at: 3) == [.stopEngine, .hidePill, .showCard(captureID: 1)])
    }

    @Test func permissionFailureShowsMessage() {
        var machine = SessionMachine(sounds: true)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        #expect(machine.handle(.engineFailed(.screenRecordingPermission), at: 0.3)
                == [.hidePill, .showMessage(.screenRecordingNeeded), .resetGestures])
        #expect(machine.state == .idle)
    }

    @Test func saveLocationFailureShowsMessage() {
        var machine = handsFree()
        #expect(machine.handle(.engineFailed(.saveLocationUnavailable), at: 0.1)
                == [.hidePill, .showMessage(.cannotSave), .resetGestures])
        #expect(machine.state == .idle)
    }

    @Test func fallbackNoteShownWithPill() {
        let note = "Window not found — recording your screen"
        var free = handsFree()
        #expect(free.handle(.engineStarted(note: note), at: 0.1) == [.showMessage(.note(note))])

        var hold = SessionMachine(sounds: true)
        _ = hold.handle(.gesture(.startHold), at: 0.25)
        #expect(hold.handle(.engineStarted(note: note), at: 0.3) == [])
        #expect(hold.handle(.gesture(.revealHold), at: 0.8) == [.showPill(.hold), .playStart, .showMessage(.note(note))])
    }

    @Test func streamEndSavesWhatWasCaptured() {
        var revealed = revealedHold()
        #expect(revealed.handle(.streamEnded, at: 2) == save(1) + [.resetGestures])
        #expect(revealed.state == .idle)

        var unrevealed = SessionMachine(sounds: true)
        _ = unrevealed.handle(.gesture(.startHold), at: 0.25)
        #expect(unrevealed.handle(.streamEnded, at: 0.5) == [.discardEngine, .resetGestures])
        #expect(unrevealed.state == .idle)
    }

    @Test func newRecordingWhileSaving() {
        var machine = revealedHold()
        #expect(machine.handle(.gesture(.stopHold), at: 3) == save(1))
        #expect(machine.handle(.gesture(.startHold), at: 3.3) == [.startEngine(.hold)])
        _ = machine.handle(.gesture(.revealHold), at: 3.9)
        #expect(machine.handle(.gesture(.stopHold), at: 5) == save(2))
        #expect(machine.handle(.exported(captureID: 1, success: true), at: 5.1) == [.completeCard(captureID: 1)])
        #expect(machine.handle(.exported(captureID: 2, success: false), at: 5.2) == [.failCard(captureID: 2)])
    }

    @Test func idleIgnoresStops() {
        var machine = SessionMachine(sounds: true)
        #expect(machine.handle(.gesture(.stopHold), at: 1) == [])
        #expect(machine.state == .idle)
    }

    /// A recording is one from its start, before a hold's reveal too, as the menu's Stop Recording has always shown.
    @Test func recordingIsRecordingFromItsStart() {
        var hold = SessionMachine(sounds: true)
        _ = hold.handle(.gesture(.startHold), at: 0.25)
        #expect(hold.state.isRecording)
        _ = hold.handle(.gesture(.revealHold), at: 0.8)
        #expect(hold.state.isRecording)
        #expect(handsFree().state.isRecording)
        _ = hold.handle(.gesture(.stopHold), at: 3)
        #expect(!hold.state.isRecording)
    }

    // MARK: - Before each input

    /// SessionController prepares the machine before every input with the Sounds setting.
    @Test func preparedWithSoundsOffNothingPlays() {
        var machine = SessionMachine(sounds: true)
        machine.prepare(sounds: false, asksForArea: false)
        _ = machine.handle(.gesture(.startHold), at: 0.25)
        #expect(machine.handle(.gesture(.revealHold), at: 0.8) == [.showPill(.hold)])
        #expect(machine.handle(.gesture(.stopHold), at: 3) == [.stopEngine, .hidePill, .showCard(captureID: 1)])
    }

    /// Nothing under way changes: a recording keeps the sounds it started with.
    @Test func preparingChangesNoRecordingUnderWay() {
        var hold = revealedHold()
        hold.prepare(sounds: false, asksForArea: false)
        #expect(hold.handle(.gesture(.stopHold), at: 3) == save(1))
        var free = handsFree()
        free.prepare(sounds: false, asksForArea: false)
        #expect(free.handle(.menuStop, at: 5) == save(1) + [.resetGestures])
    }

    // MARK: - Choosing the area (area design §4.2, §5)

    /// Idle, prepared with Area chosen in Settings → Record.
    func askingForArea(sounds: Bool = true) -> SessionMachine {
        var machine = SessionMachine(sounds: true)
        machine.prepare(sounds: sounds, asksForArea: true)
        return machine
    }

    /// Choosing the area since `time`.
    func choosing(since time: TimeInterval = 0, sounds: Bool = true) -> SessionMachine {
        var machine = askingForArea(sounds: sounds)
        _ = machine.handle(.gesture(.startHandsFree), at: time)
        return machine
    }

    @Test func aHandsFreeStartAsksForTheArea() {
        var machine = askingForArea()
        #expect(machine.handle(.gesture(.startHandsFree), at: 0) == [.chooseArea])
        #expect(machine.state == .choosingArea)
    }

    @Test func aMenuStartAsksForTheArea() {
        var machine = askingForArea()
        #expect(machine.handle(.menuStart, at: 0) == [.chooseArea])
        #expect(machine.state == .choosingArea)
    }

    /// A hold records the cursor's whole screen, as it always has (area design §4.3).
    @Test func aHoldNeverAsksForTheArea() {
        var machine = askingForArea()
        #expect(machine.handle(.gesture(.startHold), at: 0.25) == [.startEngine(.hold)])
        #expect(machine.state == .recording(.hold, revealed: false, startedAt: 0.25))
        #expect(machine.handle(.gesture(.revealHold), at: 0.8) == [.showPill(.hold), .playStart])
        #expect(machine.handle(.gesture(.stopHold), at: 3) == save(1))
    }

    @Test func aChosenAreaStartsTheRecording() {
        var machine = choosing()
        #expect(machine.handle(.areaChosen, at: 4) == [.dismissAreaChooser, .startEngine(.handsFree),
                                                       .showPill(.handsFree), .playStart])
        #expect(machine.state == .recording(.handsFree, revealed: true, startedAt: 4))
        // From here it is any hands-free recording.
        #expect(machine.handle(.gesture(.stopHandsFree), at: 9) == save(1))
        #expect(machine.state == .idle)
    }

    @Test func aChosenAreaStartsSilentlyWithSoundsOff() {
        var machine = choosing(sounds: false)
        #expect(machine.handle(.areaChosen, at: 4) == [.dismissAreaChooser, .startEngine(.handsFree),
                                                       .showPill(.handsFree)])
    }

    /// A double-tap or trigger + Esc while choosing: the recognizer has already ended its own hands-free state, so
    /// nothing resets it. Nothing was recording, so there is no engine to discard and no pill to hide.
    @Test func aDoubleTapWhileChoosingCancels() {
        var machine = choosing()
        #expect(machine.handle(.gesture(.stopHandsFree), at: 2) == [.dismissAreaChooser])
        #expect(machine.state == .idle)
    }

    @Test func triggerEscWhileChoosingCancels() {
        var machine = choosing()
        #expect(machine.handle(.gesture(.cancel), at: 2) == [.dismissAreaChooser])
        #expect(machine.state == .idle)
    }

    /// Esc in the overlay, sleep, a lock, or a display change: the recognizer still believes a hands-free recording is
    /// under way, so it is reset.
    @Test func theChoosersOwnCancelResetsTheGestures() {
        var machine = choosing()
        #expect(machine.handle(.areaCancelled, at: 2) == [.dismissAreaChooser, .resetGestures])
        #expect(machine.state == .idle)
    }

    @Test func stopRecordingInTheMenuCancelsTheChoice() {
        var machine = choosing()
        #expect(machine.handle(.menuStop, at: 2) == [.dismissAreaChooser, .resetGestures])
        #expect(machine.state == .idle)
    }

    /// Without Screen Recording, the message shows instead of the overlay (area design §4.2). No pill was up to hide.
    @Test func aFailureWhileChoosingShowsItsMessage() {
        let messages: [(SessionMachine.StartFailure, SessionMachine.PillMessage)] = [
            (.screenRecordingPermission, .screenRecordingNeeded), (.contentUnavailable, .couldNotStart),
            (.saveLocationUnavailable, .cannotSave),
        ]
        for (failure, message) in messages {
            var machine = choosing()
            #expect(machine.handle(.engineFailed(failure), at: 0) == [.dismissAreaChooser, .showMessage(message),
                                                                      .resetGestures])
            #expect(machine.state == .idle)
        }
    }

    @Test func nothingElseEndsTheChoice() {
        let others: [SessionMachine.Input] = [
            .gesture(.startHandsFree), .gesture(.startHold), .gesture(.revealHold), .gesture(.stopHold),
            .gesture(.discardHold), .menuStart, .elapsed, .engineStarted(note: nil), .engineStarted(note: "note"),
            .streamEnded,
        ]
        for input in others {
            var machine = choosing()
            #expect(machine.handle(input, at: 1) == [], "\(input)")
            #expect(machine.state == .choosingArea, "\(input)")
        }
        // A capture saved earlier still finishes its card while the next area is chosen.
        var machine = choosing()
        #expect(machine.handle(.exported(captureID: 3, success: true), at: 1) == [.completeCard(captureID: 3)])
        #expect(machine.state == .choosingArea)
    }

    @Test func withoutAreaAHandsFreeStartIsUnchanged() {
        var machine = SessionMachine(sounds: true)
        machine.prepare(sounds: true, asksForArea: false)
        #expect(machine.handle(.gesture(.startHandsFree), at: 0)
                == [.startEngine(.handsFree), .showPill(.handsFree), .playStart])
        #expect(machine.state == .recording(.handsFree, revealed: true, startedAt: 0))
        var menu = SessionMachine(sounds: true)
        menu.prepare(sounds: true, asksForArea: false)
        #expect(menu.handle(.menuStart, at: 0) == [.startEngine(.handsFree), .showPill(.handsFree), .playStart])
        // A machine nobody prepared doesn't ask either.
        var unprepared = SessionMachine(sounds: true)
        #expect(unprepared.handle(.gesture(.startHandsFree), at: 0)
                == [.startEngine(.handsFree), .showPill(.handsFree), .playStart])
    }

    /// The 5-minute limit runs from the release of the drag, however long the choice took (area design §4.2).
    @Test func theLimitCountsFromRelease() {
        var machine = choosing(since: 0)
        #expect(machine.handle(.areaChosen, at: 100).first == .dismissAreaChooser)
        #expect(machine.handle(.elapsed, at: 399) == [])
        #expect(machine.handle(.elapsed, at: 400) == save(1) + [.resetGestures])
        #expect(machine.state == .idle)
    }

    @Test func aShortRecordingAfterALongChoiceIsStillDiscarded() {
        var machine = choosing(since: 0)
        _ = machine.handle(.areaChosen, at: 100)
        #expect(machine.handle(.gesture(.stopHandsFree), at: 100.3) == [.discardEngine, .hidePill])
        #expect(machine.state == .idle)
    }

    @Test func cancelThenStartAgain() {
        var machine = choosing()
        #expect(machine.handle(.gesture(.stopHandsFree), at: 1) == [.dismissAreaChooser])
        #expect(machine.state == .idle)
        machine.prepare(sounds: true, asksForArea: true)
        #expect(machine.handle(.gesture(.startHandsFree), at: 2) == [.chooseArea])
        #expect(machine.state == .choosingArea)
    }

    /// Switching Record away from Area while the overlay is up changes nothing about the choice under way.
    @Test func prepareIsIgnoredWhileChoosing() {
        var machine = choosing()
        machine.prepare(sounds: false, asksForArea: false)
        #expect(machine.state == .choosingArea)
        #expect(machine.handle(.areaChosen, at: 3) == [.dismissAreaChooser, .startEngine(.handsFree),
                                                       .showPill(.handsFree), .playStart])
        // Nor about the recording: it ends as it began, and the next start follows the new setting.
        machine.prepare(sounds: false, asksForArea: false)
        #expect(machine.handle(.gesture(.stopHandsFree), at: 9) == save(1))
        machine.prepare(sounds: true, asksForArea: false)
        #expect(machine.handle(.gesture(.startHandsFree), at: 10)
                == [.startEngine(.handsFree), .showPill(.handsFree), .playStart])
    }

    /// An area arriving when nothing asked for one starts nothing.
    @Test func anAreaOutOfTurnIsIgnored() {
        var idle = askingForArea()
        #expect(idle.handle(.areaChosen, at: 1) == [])
        #expect(idle.handle(.areaCancelled, at: 1) == [])
        #expect(idle.state == .idle)
        var recording = handsFree()
        #expect(recording.handle(.areaChosen, at: 1) == [])
        #expect(recording.handle(.areaCancelled, at: 1) == [])
        #expect(recording.state == .recording(.handsFree, revealed: true, startedAt: 0))
    }

    /// Busy covers the choice and the recording: the menu reads Stop Recording for both. Choosing isn't recording.
    @Test func busyWhileChoosingOrRecording() {
        var machine = askingForArea()
        #expect(!machine.isBusy)
        _ = machine.handle(.gesture(.startHandsFree), at: 0)
        #expect(machine.isBusy)
        #expect(!machine.state.isRecording)
        _ = machine.handle(.areaChosen, at: 1)
        #expect(machine.isBusy)
        #expect(machine.state.isRecording)
        _ = machine.handle(.gesture(.stopHandsFree), at: 5)
        #expect(!machine.isBusy)
    }

    /// The email is optional: with or without an address, a hold records (email list design §13).
    @Test func aHoldRecordsWithoutAnAddress() {
        var machine = SessionMachine(sounds: true)
        #expect(machine.handle(.gesture(.startHold), at: 0.25) == [.startEngine(.hold)])
        #expect(machine.handle(.gesture(.revealHold), at: 0.8) == [.showPill(.hold), .playStart])
    }

    /// Only SessionController's line prepares the machine, and no test builds the controller: a hold there would start
    /// the screen recording engine. Without the line, a Sounds change made while idle would never reach the machine.
    @Test func theControllerPreparesEachInput() throws {
        let lines = try PillTextTests.sourceLines("Sources/AnnotakeApp/SessionController.swift")
        let handle = lines.firstIndex { $0.hasPrefix("func handle(_ input: SessionMachine.Input") }
        let start = try #require(handle, "SessionController declares handle(_:at:)")
        let call = "machine.prepare(sounds: settings.sounds, asksForArea: settings.recordTarget == .area)"
        let prepare = lines[start...].firstIndex(of: call)
        let effects = lines[start...].firstIndex(of: "for effect in machine.handle(input, at: time) {")
        let prepared = try #require(prepare, "handle(_:at:) prepares the machine")
        let handled = try #require(effects, "handle(_:at:) hands the input to the machine")
        #expect(prepared < handled, "the machine is prepared before it handles the input")
    }
}
