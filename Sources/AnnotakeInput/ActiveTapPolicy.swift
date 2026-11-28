import Carbon.HIToolbox
import CoreGraphics
import AnnotakeCore

/// What the active (event-modifying) tap does to each event while recording (spec §3.1, §6.2).
public enum ActiveTapPolicy {
    public enum Decision: Equatable, Sendable {
        case pass
        /// Click cleanup: remove the trigger's modifier so a hold-and-click stays a plain click.
        case stripModifier(CGEventFlags)
        /// The Esc of trigger + Esc: swallowed, and turned into a cancel.
        case consumeAsCancel
        /// The save key with the trigger down, in a recording that shows: swallowed, and turned into a
        /// save. Its repeats are swallowed too.
        case consumeAsSave
    }

    static let escape = Int64(kVK_Escape)
    static let pointerEvents: Set<CGEventType> = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel,
    ]

    /// `revealed`: the hold's pill is showing. Before that the hold may be a shortcut, so the save key
    /// passes like any other key. A hands-free recording shows from its start.
    public static func decide(type: CGEventType, keycode: Int64, flags: CGEventFlags, mode: RecordingMode,
                              triggerDown: Bool, revealed: Bool, trigger: TriggerKey,
                              saveKey: SaveKey = .current) -> Decision {
        if type == .keyDown && keycode == escape && triggerDown {
            return .consumeAsCancel
        }
        if type == .keyDown && triggerDown && (revealed || mode == .handsFree) && saveKey.keycodes.contains(keycode) {
            return .consumeAsSave
        }
        let modifier = TriggerKeys.modifierFlag(for: trigger)
        if mode == .hold && pointerEvents.contains(type) && flags.contains(modifier) {
            return .stripModifier(modifier)
        }
        return .pass
    }

    /// Whether the listen tap leaves a key-down alone because the active tap swallows it as a save, so
    /// the key is never also classified as typing. Without the active tap nothing swallows the key:
    /// it reaches the app, and it is typing.
    /// - Parameter activeDecision: what the active tap decided for this very event, when it has seen it.
    ///   The listen tap then goes by that: its own reading comes a moment later, and a hold's reveal can
    ///   fall in between.
    public static func listenSkipsKeyDown(keycode: Int64, flags: CGEventFlags, activeTapExists: Bool,
                                          mode: RecordingMode?, triggerDown: Bool, revealed: Bool,
                                          trigger: TriggerKey, saveKey: SaveKey = .current,
                                          activeDecision: Decision? = nil) -> Bool {
        if let activeDecision { return activeDecision == .consumeAsSave }
        guard activeTapExists, let mode else { return false }
        return decide(type: .keyDown, keycode: keycode, flags: flags, mode: mode, triggerDown: triggerDown,
                      revealed: revealed, trigger: trigger, saveKey: saveKey) == .consumeAsSave
    }
}

/// When the gesture recognizer needs its 50 ms tick: every timed transition happens while the key is
/// down, while recording, or within a second of a release.
public enum GestureTicking {
    public static let interval: TimeInterval = 0.05
    public static let afterRelease: TimeInterval = 1

    public static func needsTicks(triggerDown: Bool, recording: Bool, lastRelease: TimeInterval?,
                                  now: TimeInterval) -> Bool {
        if triggerDown || recording { return true }
        guard let lastRelease else { return false }
        return now - lastRelease < afterRelease
    }
}
