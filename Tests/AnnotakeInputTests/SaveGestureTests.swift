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

    /// No save without the active tap: the gesture exists only while the tap does.
    @Test func theSaveGestureExistsOnlyWithTheActiveTap() throws {
        let lines = try Self.monitorLines()
        #expect(lines.contains("saveGesture = activeTap != nil ? SaveGesture(mode: mode) : nil"))
    }
}
