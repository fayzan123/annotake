import AnnotakeCore
import AnnotakeInput
import Foundation
import Testing

struct SaveGestureTests {
    @Test func saveKeyCodesAndNames() {
        #expect(SaveKey.space.keycodes == [49])
        #expect(SaveKey.returnKey.keycodes == [36, 76])
        #expect(SaveKey.space.name == "Space")
        #expect(SaveKey.returnKey.name == "Return")
    }

    @Test func holdSavesOncePerPress() {
        var gesture = SaveGesture(mode: .hold)
        #expect(gesture.triggerDown() == nil)
        #expect(gesture.saveKeyDown(isRepeat: false) == .saveFrame)
        #expect(gesture.saveKeyDown(isRepeat: true) == nil)
        #expect(gesture.saveKeyDown(isRepeat: true) == nil)
        #expect(gesture.saveKeyDown(isRepeat: false) == .saveFrame)
        #expect(gesture.triggerUp() == nil)
    }

    @Test func handsFreeArmsOnTheTrigger() {
        var gesture = SaveGesture(mode: .handsFree)
        #expect(gesture.triggerDown() == .saveArmed)
        #expect(gesture.saveKeyDown(isRepeat: false) == .saveFrame)
        #expect(gesture.triggerUp() == nil)
    }

    @Test func handsFreeDisarmsWithoutASave() {
        var gesture = SaveGesture(mode: .handsFree)
        #expect(gesture.triggerDown() == .saveArmed)
        #expect(gesture.triggerUp() == .saveDisarmed)
        #expect(gesture.triggerUp() == nil)
    }

    /// A second press under the same trigger hold saves again; the picker pins the frame it just kept
    /// when the screen is the same.
    @Test func handsFreeSecondPressUnderOneHoldSavesAgain() {
        var gesture = SaveGesture(mode: .handsFree)
        #expect(gesture.triggerDown() == .saveArmed)
        #expect(gesture.saveKeyDown(isRepeat: false) == .saveFrame)
        #expect(gesture.saveKeyDown(isRepeat: true) == nil)
        #expect(gesture.saveKeyDown(isRepeat: false) == .saveFrame)
        #expect(gesture.triggerUp() == nil)
    }

    /// A repeat of a press that began before the trigger went down saves nothing and leaves the arm.
    @Test func aRepeatAloneNeitherSavesNorDisarms() {
        var gesture = SaveGesture(mode: .handsFree)
        #expect(gesture.triggerDown() == .saveArmed)
        #expect(gesture.saveKeyDown(isRepeat: true) == nil)
        #expect(gesture.triggerUp() == .saveDisarmed)
    }

    @Test func eachTriggerPressArmsAgain() {
        var gesture = SaveGesture(mode: .handsFree)
        #expect(gesture.triggerDown() == .saveArmed)
        #expect(gesture.triggerUp() == .saveDisarmed)
        #expect(gesture.triggerDown() == .saveArmed)
        #expect(gesture.saveKeyDown(isRepeat: false) == .saveFrame)
        #expect(gesture.triggerUp() == nil)
    }

    // MARK: - A save key held down

    /// The calls in order, with what each answered: #expect can't call a mutating method itself.
    func swallowed(_ latch: inout SaveKeyLatch, _ calls: [(keycode: Int64, isRepeat: Bool)]) -> [Bool] {
        calls.map { latch.swallows(keycode: $0.keycode, isRepeat: $0.isRepeat) }
    }

    /// The app never saw the swallowed key-down, so it must not see that press's repeats either, even once the
    /// trigger is up and the policy would pass a Space.
    @Test func repeatsOfASwallowedPressStaySwallowed() {
        var latch = SaveKeyLatch()
        #expect(swallowed(&latch, [(49, false)]) == [false])   // the press itself goes to the policy
        latch.saved(keycode: 49)
        #expect(latch.isRepeatOfSave(keycode: 49, isRepeat: true))
        // Another key's repeat is not this press.
        #expect(swallowed(&latch, [(49, true), (49, true), (0, true), (49, true)]) == [true, true, false, true])
    }

    /// Any fresh key-down ends the held key's repeats, so the next plain Space is typed as usual.
    @Test func aFreshKeyDownEndsTheLatch() {
        var latch = SaveKeyLatch()
        latch.saved(keycode: 49)
        #expect(swallowed(&latch, [(49, false), (49, true)]) == [false, false])

        latch.saved(keycode: 49)
        #expect(swallowed(&latch, [(0, false), (49, true)]) == [false, false])   // another key pressed
        #expect(!latch.isRepeatOfSave(keycode: 49, isRepeat: true))
    }

    @Test func aRepeatWithNoSaveBeforeItPasses() {
        var latch = SaveKeyLatch()
        #expect(swallowed(&latch, [(49, true)]) == [false])
        latch.saved(keycode: 49)
        latch.reset()
        #expect(swallowed(&latch, [(49, true)]) == [false])
    }

    // MARK: - InputMonitor's wiring, which no test can run: it needs real event taps.

    static func monitorLines() throws -> [String] {
        let folders = sequence(first: URL(fileURLWithPath: #filePath).deletingLastPathComponent()) { folder in
            folder.pathComponents.count > 1 ? folder.deletingLastPathComponent() : nil
        }
        let root = try #require(folders.first {
            FileManager.default.fileExists(atPath: $0.appending(path: "Package.swift").path)
        })
        return try String(contentsOf: root.appending(path: "Sources/AnnotakeInput/InputMonitor.swift"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The save key never reaches the recorded app: the active tap's branch for it returns nil.
    @Test func theActiveTapSwallowsTheSaveKey() throws {
        let lines = try Self.monitorLines()
        let branch = try #require(lines.firstIndex(of: "case .consumeAsSave:"), "the active tap handles .consumeAsSave")
        let end = try #require(lines[(branch + 1)...].firstIndex { $0.hasPrefix("case ") || $0 == "}" })
        let body = lines[branch..<end]
        #expect(body.last == "return nil", "the branch ends by swallowing the event")
        #expect(!body.contains("return Unmanaged.passUnretained(event)"))
        #expect(body.contains { $0.contains("saveGesture?.saveKeyDown(isRepeat:") })
    }

    /// The listen tap asks the policy before it classifies a key-down, so a save is never logged as typing.
    @Test func theListenTapSkipsTheSaveKeyBeforeClassifying() throws {
        let lines = try Self.monitorLines()
        let skip = try #require(lines.firstIndex { $0.contains("ActiveTapPolicy.listenSkipsKeyDown(") })
        let classify = try #require(lines.firstIndex { $0.contains("KeyClassifier.classify(") })
        #expect(skip < classify)
    }

    /// A held save key's repeats are swallowed before anything else is asked: before the recording check, since
    /// the trigger can come up, and a hold recording end, while the key is still down.
    @Test func theActiveTapSwallowsAHeldSaveKeysRepeatsFirst() throws {
        let lines = try Self.monitorLines()
        let start = try #require(lines.firstIndex { $0.hasPrefix("private func active(_ type: CGEventType") })
        let latch = try #require(lines[start...].firstIndex { $0.contains("saveLatch.swallows(keycode:") })
        let recording = try #require(lines[start...].firstIndex { $0.hasPrefix("guard let mode = recording") })
        #expect(latch < recording)
        #expect(lines[latch + 1] == "return nil")
        let branch = try #require(lines.firstIndex(of: "case .consumeAsSave:"))
        let end = try #require(lines[(branch + 1)...].firstIndex { $0.hasPrefix("case ") || $0 == "}" })
        #expect(lines[branch..<end].contains("if !isRepeat { saveLatch.saved(keycode: keycode) }"))
    }

    /// No save without the active tap: the gesture exists only while the tap does.
    @Test func theSaveGestureExistsOnlyWithTheActiveTap() throws {
        let lines = try Self.monitorLines()
        #expect(lines.contains("saveGesture = activeTap != nil ? SaveGesture(mode: mode) : nil"))
    }
}
