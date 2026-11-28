import Carbon.HIToolbox
import AnnotakeCore

/// The key that, pressed with the trigger down, saves the frame on screen (spec §3.1).
public enum SaveKey: Sendable {
    case space, returnKey

    /// The key every tap decision and every piece of copy reads. Space is Spotlight's key with Right ⌘, so
    /// if the active tap can't keep it from Spotlight, this becomes `.returnKey` (Checkpoint 6).
    public static let current: SaveKey = .space

    /// Return includes keypad Enter, which fn + Return sends.
    public var keycodes: Set<Int64> {
        switch self {
        case .space: [Int64(kVK_Space)]
        case .returnKey: [Int64(kVK_Return), Int64(kVK_ANSI_KeypadEnter)]
        }
    }

    /// The key's name, for copy.
    public var name: String {
        switch self {
        case .space: "Space"
        case .returnKey: "Return"
        }
    }
}

/// Remembers the save key while it is held down. The recorded app never saw the swallowed key-down, so it
/// must not get that press's repeats either, even after the trigger comes up, when the policy would pass a
/// plain Space. Pure; InputMonitor keeps one for as long as the active tap exists.
public struct SaveKeyLatch: Sendable {
    private var keycode: Int64?

    public init() {}

    /// A fresh press of this key was swallowed as a save.
    public mutating func saved(keycode: Int64) {
        self.keycode = keycode
    }

    /// Whether this key-down is a repeat of the swallowed press.
    public func isRepeatOfSave(keycode: Int64, isRepeat: Bool) -> Bool {
        isRepeat && keycode == self.keycode
    }

    /// Whether to swallow this key-down as a repeat of the swallowed press. Any fresh key-down ends that
    /// press's repeats, so it lets go.
    public mutating func swallows(keycode: Int64, isRepeat: Bool) -> Bool {
        if !isRepeat {
            self.keycode = nil
            return false
        }
        return keycode == self.keycode
    }

    public mutating func reset() {
        keycode = nil
    }
}

/// Which save events a recording's key presses produce. Pure; InputMonitor owns one per recording, and
/// only while the active tap exists, since a save key that can't be swallowed saves nothing.
public struct SaveGesture: Sendable {
    private let mode: RecordingMode
    /// Hands-free: the trigger is down and no save has followed yet.
    private var armed = false

    public init(mode: RecordingMode) {
        self.mode = mode
    }

    /// Hands-free: pressing the trigger can hide a tooltip, so the picker holds the frame on screen now.
    /// In a hold the trigger went down long ago, and the frame saved is the one on screen at the save key.
    public mutating func triggerDown() -> InputEventKind? {
        guard mode == .handsFree else { return nil }
        armed = true
        return .saveArmed
    }

    /// One save per press: a held key's repeats save nothing more.
    public mutating func saveKeyDown(isRepeat: Bool) -> InputEventKind? {
        guard !isRepeat else { return nil }
        armed = false
        return .saveFrame
    }

    /// The trigger came up with no save: the held frame is let go.
    public mutating func triggerUp() -> InputEventKind? {
        guard armed else { return nil }
        armed = false
        return .saveDisarmed
    }
}
