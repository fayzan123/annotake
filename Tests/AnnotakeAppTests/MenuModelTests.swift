@testable import AnnotakeApp
import Testing

struct MenuModelTests {
    @Test func fixPermissionsOnlyWhenMissing() {
        #expect(MenuModel.items(missingPermission: true, recording: false, recentTitles: []).first == .fixPermissions)
        #expect(!MenuModel.items(missingPermission: false, recording: false, recentTitles: []).contains(.fixPermissions))
    }

    @Test func startOrStopByState() {
        let idle = MenuModel.items(missingPermission: false, recording: false, recentTitles: [])
        #expect(idle.contains(.startRecording) && !idle.contains(.stopRecording))
        let recording = MenuModel.items(missingPermission: false, recording: true, recentTitles: [])
        #expect(recording.contains(.stopRecording) && !recording.contains(.startRecording))
    }

    /// While the area is being chosen the menu reads Stop Recording, and choosing it cancels (area build, change 1).
    @Test func menuReadsStopWhileChoosing() throws {
        var machine = SessionMachine(sounds: true)
        machine.prepare(sounds: true, asksForArea: true)
        _ = machine.handle(.menuStart, at: 0)
        #expect(machine.state == .choosingArea)
        let items = MenuModel.items(missingPermission: false, recording: machine.isBusy, recentTitles: [])
        #expect(items.contains(.stopRecording) && !items.contains(.startRecording))
        #expect(machine.handle(.menuStop, at: 1) == [.dismissAreaChooser, .resetGestures])
        let after = MenuModel.items(missingPermission: false, recording: machine.isBusy, recentTitles: [])
        #expect(after.contains(.startRecording) && !after.contains(.stopRecording))

        // The menu's title and its action both go by the machine's `isBusy`.
        let controller = try PillTextTests.sourceLines("Sources/AnnotakeApp/SessionController.swift")
        #expect(controller.contains("var isBusy: Bool { machine.isBusy }"))
        let app = try PillTextTests.sourceLines("Sources/AnnotakeApp/AppMain.swift")
        #expect(app.contains("isBusy: { [weak controller] in controller?.isBusy ?? false },"))
        let menu = try PillTextTests.sourceLines("Sources/AnnotakeApp/StatusMenu.swift")
        #expect(menu.contains("recording: actions.isBusy(), recentTitles: recent.map(\\.title))"))
    }

    @Test func orderIsFixed() {
        let titles = ["2026-09-24 at 16.46.58 · 10 frames", "2026-09-24 at 16.46.03 · 4 frames"]
        #expect(MenuModel.items(missingPermission: true, recording: false, recentTitles: titles) == [
            .fixPermissions, .startRecording, .recent(titles), .openFolder, .settings, .sendFeedback,
            .checkForUpdates, .quit,
        ])
    }

    @Test func checkForUpdatesAlwaysListed() {
        for recording in [false, true] {
            let items = MenuModel.items(missingPermission: false, recording: recording, recentTitles: [])
            #expect(items.suffix(2) == [.checkForUpdates, .quit])
        }
    }
}
