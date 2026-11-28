import CoreGraphics
import AnnotakeCore
import AnnotakeInput
import Testing

struct ActiveTapPolicyTests {
    func decide(_ type: CGEventType, keycode: Int64 = 0, flags: CGEventFlags = [], mode: RecordingMode = .hold,
                triggerDown: Bool = true, revealed: Bool = true, trigger: TriggerKey = .rightCommand,
                saveKey: SaveKey = .space) -> ActiveTapPolicy.Decision {
        ActiveTapPolicy.decide(type: type, keycode: keycode, flags: flags, mode: mode, triggerDown: triggerDown,
                               revealed: revealed, trigger: trigger, saveKey: saveKey)
    }

    @Test func holdClickStripsCommand() {
        #expect(decide(.leftMouseDown, flags: .maskCommand) == .stripModifier(.maskCommand))
    }

    @Test func holdScrollStripsCommand() {
        #expect(decide(.scrollWheel, flags: .maskCommand) == .stripModifier(.maskCommand))
    }

    @Test func rightOptionTriggerStripsOption() {
        #expect(decide(.leftMouseDown, flags: .maskAlternate, trigger: .rightOption) == .stripModifier(.maskAlternate))
    }

    @Test func handsFreeLeavesClicks() {
        #expect(decide(.leftMouseDown, flags: .maskCommand, mode: .handsFree) == .pass)
    }

    @Test func triggerEscCancels() {
        #expect(decide(.keyDown, keycode: 53, flags: .maskCommand, mode: .hold) == .consumeAsCancel)
        #expect(decide(.keyDown, keycode: 53, flags: .maskCommand, mode: .handsFree) == .consumeAsCancel)
    }

    @Test func plainEscPasses() {
        #expect(decide(.keyDown, keycode: 53, triggerDown: false) == .pass)
    }

    @Test func keysAreNeverStripped() {
        #expect(decide(.keyDown, keycode: 8, flags: .maskCommand) == .pass)
    }

    @Test func plainClickPasses() {
        #expect(decide(.leftMouseDown) == .pass)
    }

    @Test func ticksWhileNeeded() {
        #expect(GestureTicking.needsTicks(triggerDown: true, recording: false, lastRelease: nil, now: 10))
        #expect(GestureTicking.needsTicks(triggerDown: false, recording: true, lastRelease: nil, now: 10))
        #expect(GestureTicking.needsTicks(triggerDown: false, recording: false, lastRelease: 9.5, now: 10))
        #expect(!GestureTicking.needsTicks(triggerDown: false, recording: false, lastRelease: 9.0, now: 10))
        #expect(!GestureTicking.needsTicks(triggerDown: false, recording: false, lastRelease: nil, now: 10))
    }

    // MARK: - The save key (spec §3.1)

    static let space: Int64 = 49, returnKey: Int64 = 36, keypadEnter: Int64 = 76

    @Test func triggerSpaceInARevealedHoldSaves() {
        #expect(decide(.keyDown, keycode: Self.space, flags: .maskCommand) == .consumeAsSave)
    }

    /// Before the reveal the hold may still be a shortcut: Space passes, and the hold is discarded.
    @Test func spaceBeforeTheRevealPasses() {
        #expect(decide(.keyDown, keycode: Self.space, flags: .maskCommand, revealed: false) == .pass)
    }

    @Test func spaceWithoutTheTriggerPasses() {
        #expect(decide(.keyDown, keycode: Self.space, triggerDown: false) == .pass)
        #expect(decide(.keyDown, keycode: Self.space, mode: .handsFree, triggerDown: false) == .pass)
    }

    /// A hands-free recording is visible from its start, whatever the hold's reveal says.
    @Test func triggerSpaceInHandsFreeSaves() {
        #expect(decide(.keyDown, keycode: Self.space, flags: .maskCommand, mode: .handsFree) == .consumeAsSave)
        #expect(decide(.keyDown, keycode: Self.space, mode: .handsFree, revealed: false) == .consumeAsSave)
    }

    @Test func escStillCancelsWithTheTriggerDown() {
        #expect(decide(.keyDown, keycode: 53, flags: .maskCommand) == .consumeAsCancel)
        #expect(decide(.keyDown, keycode: 53, saveKey: .returnKey) == .consumeAsCancel)
    }

    @Test func returnAsTheSaveKey() {
        #expect(decide(.keyDown, keycode: Self.returnKey, saveKey: .returnKey) == .consumeAsSave)
        #expect(decide(.keyDown, keycode: Self.keypadEnter, saveKey: .returnKey) == .consumeAsSave)
        #expect(decide(.keyDown, keycode: Self.space, saveKey: .returnKey) == .pass)
        #expect(decide(.keyDown, keycode: Self.returnKey) == .pass)
    }

    @Test func aSpaceKeyUpPasses() {
        #expect(decide(.keyUp, keycode: Self.space, flags: .maskCommand) == .pass)
    }

    @Test func otherModifiersDoNotStopTheSave() {
        #expect(decide(.keyDown, keycode: Self.space, flags: [.maskCommand, .maskShift]) == .consumeAsSave)
    }

    @Test(arguments: TriggerKey.allCases)
    func everyTriggerSaves(trigger: TriggerKey) {
        #expect(decide(.keyDown, keycode: Self.space, trigger: trigger) == .consumeAsSave)
    }

    @Test func theDefaultSaveKeyIsTheCurrentOne() {
        let decision = ActiveTapPolicy.decide(type: .keyDown, keycode: SaveKey.current.keycodes.first ?? -1, flags: [],
                                              mode: .hold, triggerDown: true, revealed: true, trigger: .rightCommand)
        #expect(decision == .consumeAsSave)
    }

    /// When the active tap has already judged this very event, the listen tap goes by that, not by its own
    /// reading a moment later: a reveal that falls between the two callbacks can't make them disagree.
    @Test func listenTapFollowsWhatTheActiveTapDecided() {
        func skips(revealed: Bool, activeDecision: ActiveTapPolicy.Decision?) -> Bool {
            ActiveTapPolicy.listenSkipsKeyDown(keycode: Self.space, flags: [], activeTapExists: true, mode: .hold,
                                               triggerDown: true, revealed: revealed, trigger: .rightCommand,
                                               saveKey: .space, activeDecision: activeDecision)
        }
        // The active tap passed the key just before the reveal: it reached the app, so it is typing.
        #expect(!skips(revealed: true, activeDecision: .pass))
        #expect(skips(revealed: false, activeDecision: .consumeAsSave))
        // Not judged by the active tap: the listen tap's own reading.
        #expect(skips(revealed: true, activeDecision: nil))
        #expect(!skips(revealed: false, activeDecision: nil))
    }

    /// The listen tap leaves a save key-down alone: the active tap handles it, and it is never typing.
    @Test func listenTapSkipsOnlyWhatTheActiveTapSwallowsAsASave() {
        func skips(keycode: Int64, activeTapExists: Bool = true, mode: RecordingMode? = .hold, triggerDown: Bool = true,
                   revealed: Bool = true) -> Bool {
            ActiveTapPolicy.listenSkipsKeyDown(keycode: keycode, flags: [], activeTapExists: activeTapExists, mode: mode,
                                               triggerDown: triggerDown, revealed: revealed, trigger: .rightCommand,
                                               saveKey: .space)
        }
        #expect(skips(keycode: Self.space))
        #expect(!skips(keycode: Self.space, activeTapExists: false))   // no Accessibility: the key is typing
        #expect(!skips(keycode: Self.space, mode: nil))
        #expect(!skips(keycode: Self.space, triggerDown: false))
        #expect(!skips(keycode: Self.space, revealed: false))
        #expect(!skips(keycode: 53))   // Esc is fed to the recognizer as a cancel
        #expect(!skips(keycode: 0))
    }
}
