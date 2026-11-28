import AppKit

/// Soft start and stop sounds, and one for a frame saved by hand (spec §3.2). None plays on a discard or
/// cancel.
@MainActor
enum Sounds {
    static let volume: Float = 0.35
    static let startName = "Tink", stopName = "Pop"
    /// Eyes are on the tooltip being saved, so this is the confirmation: short, and unlike the other two.
    static let savedName = "Bottle"
    private static let start = sound(startName)
    private static let stop = sound(stopName)
    private static let saved = sound(savedName)

    static func playStart() { play(start) }
    static func playStop() { play(stop) }
    static func playSaved() { play(saved) }

    private static func sound(_ name: String) -> NSSound? {
        let sound = NSSound(named: NSSound.Name(name))
        sound?.volume = volume
        return sound
    }

    private static func play(_ sound: NSSound?) {
        sound?.stop()
        sound?.play()
    }
}
