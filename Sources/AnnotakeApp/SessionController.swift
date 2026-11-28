import AppKit
import AnnotakeCapture
import AnnotakeCore
import AnnotakeExport
import AnnotakeInput
@preconcurrency import ScreenCaptureKit

/// Runs SessionMachine's effects (design §7): starts and stops the recording engine, shows the pill,
/// plays the sounds, and hands finished captures to the cards. Main thread; InputMonitor's `recorded`
/// is the one entry point that runs on the input thread.
@MainActor
final class SessionController: InputMonitorDelegate {
    static let bundleID = "com.fayzanmalik.annotake"
    static let elapsedInterval: TimeInterval = 1
    /// A target fallback note replaces the recording text for this long.
    static let noteDuration: TimeInterval = 3
    /// The Accessibility "Pointer size" setting, which scales the cursor box.
    static let cursorSizeDomain = "com.apple.universalaccess"
    static let cursorSizeKey = "mouseDriverCursorSize"

    /// One recording, from its start to its finished capture.
    final class Recording {
        let mode: RecordingMode
        let startedAt: TimeInterval
        var captureID: Int?
        var pipeline: RecordingPipeline?
        var screen: NSScreen?
        /// The area a hands-free recording was started on, in global points with a top-left origin. Nil records
        /// what the Record setting resolves to.
        var area: CGRect?
        var candidates = 0
        /// When a frame was last saved by hand: the pill says so for a moment.
        var savedAt: TimeInterval?
        /// Stopped or discarded.
        var ended = false
        var discarded = false

        init(mode: RecordingMode, startedAt: TimeInterval) {
            self.mode = mode
            self.startedAt = startedAt
        }
    }

    let settingsStore: SettingsStore
    private let contentCache: ShareableContentCache
    private let pill: PillPanel
    /// The overlay a hands-free recording's area is dragged on, and the line around the area while it records.
    private let areaChooser = AreaChooserController()
    private let areaOutline = AreaOutlinePanel()
    /// The area just dragged, for the recording that starts next (global points, top-left origin).
    private var chosenArea: CGRect?
    private let ax = AXClient()
    private let flags: WebAccessibilityFlagSetter
    private let context: ContextTracker
    private var machine: SessionMachine
    var inputMonitor: InputMonitor?
    var statusMenu: StatusMenu?
    var cards: CardController?
    /// A recording was saved: its card is showing.
    var onRecordingSaved: (() -> Void)?

    private var current: Recording?
    /// Between stopEngine and showCard, which names its capture.
    private var stopped: Recording?
    private var captures: [Int: Recording] = [:]
    private var finishedCaptures: [Int: FinishedCapture] = [:]
    private var elapsedTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var noteUntil: TimeInterval = 0
    /// The current recording's input sink, read on the input thread.
    nonisolated let bridge = Locked<InputBridge?>(nil)

    init(settingsStore: SettingsStore, contentCache: ShareableContentCache, pill: PillPanel) {
        self.settingsStore = settingsStore
        self.contentCache = contentCache
        self.pill = pill
        flags = WebAccessibilityFlagSetter(ax: ax)
        context = ContextTracker(ax: ax, ownBundleID: Self.bundleID)
        machine = SessionMachine(sounds: settingsStore.settings.sounds)
    }

    /// The menu offers Stop Recording while this is true: a recording, or the choice of its area.
    var isBusy: Bool { machine.isBusy }

    /// The Sounds setting, live.
    func setSounds(_ sounds: Bool) {
        machine.sounds = sounds
    }

    // MARK: - InputMonitorDelegate

    nonisolated func gesture(_ event: GestureEvent, at time: TimeInterval) {
        MainActor.assumeIsolated {
            handle(.gesture(event), at: time)
        }
    }

    nonisolated func recorded(_ input: RecordedInput, at time: TimeInterval) {
        bridge.value?.recorded(input, at: time)
    }

    // MARK: - Inputs

    /// The menu's Start/Stop Recording: a hands-free recording. It goes by `isBusy`, as the menu's title does. While
    /// the area is being chosen the recognizer counts a hands-free recording as under way too, so a double-tap or
    /// trigger + Esc cancels the choice.
    func toggleFromMenu() {
        if isBusy {
            handle(.menuStop)
        } else {
            handle(.menuStart)
            if isBusy { inputMonitor?.handsFreeStartedElsewhere() }
        }
    }

    func handle(_ input: SessionMachine.Input, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // Taken only while idle: a change applies to what starts next, never a hold or a recording.
        let settings = settingsStore.settings
        machine.prepare(sounds: settings.sounds, asksForArea: settings.recordTarget == .area)
        for effect in machine.handle(input, at: time) {
            run(effect, at: time)
        }
        statusMenu?.setRecording(isVisiblyRecording)
    }

    /// A hold is silent until its reveal, so a Right ⌘ shortcut never flashes the icon.
    private var isVisiblyRecording: Bool {
        if case .recording(_, revealed: true, _) = machine.state { return true }
        return false
    }

    private func run(_ effect: SessionMachine.Effect, at time: TimeInterval) {
        switch effect {
        case .startEngine(let mode):
            startEngine(mode, at: time)
        case .stopEngine:
            stopEngine()
        case .discardEngine:
            discardEngine()
        case .showPill:
            noteUntil = 0
            pill.place(on: current?.screen)
            pill.showRecording(pillText(at: time))
        case .hidePill:
            pill.hide()
        case .showMessage(let message):
            showMessage(message, at: time)
        case .playStart:
            Sounds.playStart()
        case .playStop:
            Sounds.playStop()
        case .showCard(let id):
            guard let recording = stopped else { return }
            stopped = nil
            recording.captureID = id
            captures[id] = recording
            log("capture \(id) saving")
            // The card appears at once, on the screen the cursor is on.
            cards?.showSaving(id: id, duration: time - recording.startedAt,
                              on: Self.screen(containing: Self.cursorLocation()))
            onRecordingSaved?()
        case .completeCard(let id):
            log("capture \(id) ready")
            if let capture = finishedCaptures.removeValue(forKey: id) {
                cards?.show(capture, id: id)
            }
            captures[id] = nil
        case .failCard(let id):
            log("capture \(id) failed")
            cards?.fail(id: id, folder: settingsStore.settings.saveLocation)
            captures[id] = nil
        case .resetGestures:
            inputMonitor?.recordingEnded()
        case .chooseArea:
            chooseArea(at: time)
        case .dismissAreaChooser:
            areaChooser.dismiss()
        }
    }

    // MARK: - The area

    /// The overlay on the cursor's screen (area design §4.2). Nothing records until an area is dragged on it.
    private func chooseArea(at time: TimeInterval) {
        // Without Screen Recording, the usual message shows instead of the overlay.
        guard Permissions.status().screenRecording else {
            handle(.engineFailed(.screenRecordingPermission), at: time)
            return
        }
        guard let screen = Self.screen(containing: Self.cursorLocation()) else {
            handle(.engineFailed(.contentUnavailable), at: time)
            return
        }
        // The lookup runs while the area is dragged, so the release goes straight to the stream.
        Task { _ = try? await contentCache.current() }
        log("choosing the area")
        areaChooser.show(on: screen, settings: settingsStore.settings,
                         onChosen: { [weak self] area in self?.areaChosen(area) },
                         onCancel: { [weak self] in self?.areaCancelled() })
    }

    /// The area is kept for the recording the machine starts in answer.
    private func areaChosen(_ area: CGRect) {
        guard machine.state == .choosingArea else { return }
        chosenArea = area
        handle(.areaChosen)
    }

    /// Esc in the overlay, sleep, a lock, or a display change.
    private func areaCancelled() {
        log("the area wasn't chosen")
        handle(.areaCancelled)
    }

    /// The area the next recording takes: one use, and only by a hands-free recording, which is what asked for it.
    private func takeChosenArea(for mode: RecordingMode) -> CGRect? {
        Self.take(&chosenArea, for: mode)
    }

    nonisolated static func take(_ chosen: inout CGRect?, for mode: RecordingMode) -> CGRect? {
        defer { chosen = nil }
        return mode == .handsFree ? chosen : nil
    }

    // MARK: - The engine

    private func startEngine(_ mode: RecordingMode, at time: TimeInterval) {
        let recording = Recording(mode: mode, startedAt: time)
        recording.area = takeChosenArea(for: mode)
        // The pill goes on the area's screen; the pointer may have left it since the drag.
        let anchor = recording.area.map { CGPoint(x: $0.midX, y: $0.midY) } ?? Self.cursorLocation()
        recording.screen = Self.screen(containing: anchor)
        current = recording
        pill.place(on: recording.screen)
        if let area = recording.area { areaOutline.show(around: area) }
        startElapsedTimer()
        log("recording starting (\(mode == .hold ? "hold" : "hands-free")\(recording.area == nil ? "" : ", area"))")
        Task { await startCapture(recording) }
    }

    private func startCapture(_ recording: Recording) async {
        let settings = settingsStore.settings
        do {
            let (snapshot, content) = try await contentCache.current()
            guard !recording.discarded else { return }
            let plan = FilterPlan.make(ownBundleID: Self.bundleID, snapshot: snapshot,
                                       statusItemWindowNumber: statusMenu?.windowNumber,
                                       statusItemFrame: statusMenu?.globalFrame)
            log("status item in frames: \(plan.statusItem); excluding \(plan.excludedBundleIDs.count) app(s), "
                + "\(plan.exceptingWindowIDs.count) window exception(s)")
            let target: EngineTarget
            var note: String?
            if let area = recording.area {
                // The recording's own area, never the Record setting: a change made while the chooser was open
                // applies to the next recording. No fallback either: a whole screen is more than was chosen.
                let (display, areaTarget) = try Self.areaTarget(area, in: snapshot)
                target = try Self.engineTarget(areaTarget, on: display, plan: plan, content: content)
            } else {
                guard let resolved = TargetResolver.resolve(Self.setting(settings.recordTarget),
                                                            cursor: Self.cursorLocation(), in: snapshot) else {
                    throw CaptureError.contentUnavailable
                }
                target = try Self.engineTarget(resolved.target, plan: plan, content: content)
                note = resolved.note
            }
            let output = RecordingPipeline.outputSize(sourcePixels: target.sourcePixels, settings: settings,
                                                      floors: target.area != nil)
            // An area is named by the size of its frames, as the chooser's label was.
            let description = target.area.map {
                AreaSelection.targetDescription(output, displayName: $0.displayName)
            } ?? target.description
            let mapping = TargetMapping(screenRect: target.screenRect, output: output)
            let cursorScale = max(1, UserDefaults(suiteName: Self.cursorSizeDomain)?.double(forKey: Self.cursorSizeKey) ?? 1)
            let pipeline = RecordingPipeline(
                configuration: .init(
                    settings: settings, mapping: mapping,
                    geometry: CaptureGeometry(outputWidth: output.width, outputHeight: output.height,
                                              pixelsPerPoint: mapping.pixelsPerPoint),
                    store: CaptureStore(root: settings.saveLocation),
                    initialContext: target.window?.context ?? context.initialContext(),
                    recordedWindowID: target.window?.id,
                    targetDescription: description, showsCursor: true,
                    cursorHotspot: { CGEvent(source: nil)?.location }, cursorScale: cursorScale,
                    sourceRect: target.area?.sourceRect, trustsDirtyRects: target.area == nil,
                    sizingFloors: target.area != nil),
                filter: target.filter)
            pipeline.onCandidateCount = { [weak self] count in self?.candidatesChanged(count, for: recording) }
            pipeline.onSaved = { [weak self] in self?.frameSaved(for: recording) }
            pipeline.onFinished = { [weak self] result in self?.finished(recording, result) }
            pipeline.onStreamEnded = { [weak self] _ in self?.streamEnded(recording) }
            recording.pipeline = pipeline
            recording.screen = Self.screen(containing: CGPoint(x: target.screenRect.midX, y: target.screenRect.midY))
                ?? recording.screen
            if !recording.ended {
                pill.place(on: recording.screen)
                connectInputs(to: pipeline, contextSource: target.window == nil ? .focus : .recordedWindow)
            }
            try await pipeline.start()
            log("recording started: \(output.width)×\(output.height), \(target.kind)"
                + (target.area.map { " \(Self.areaLogNote($0.target))" } ?? ""))
            if recording.discarded {
                pipeline.discard()
            } else if recording.ended {
                pipeline.stop()
            } else if recording === current {
                handle(.engineStarted(note: note))
            }
        } catch {
            log("recording couldn't start: \(error)")
            if recording === current { disconnectInputs() }
            if recording === current { areaOutline.hide() }
            if let id = recording.captureID {
                handle(.exported(captureID: id, success: false))
            } else if recording === current {
                handle(.engineFailed(Self.failure(error)))
                current = nil
                stopElapsedTimer()
            }
        }
    }

    private func stopEngine() {
        guard let recording = current else { return }
        current = nil
        stopped = recording
        recording.ended = true
        recording.pipeline?.stop()
        areaOutline.hide()
        disconnectInputs()
        stopElapsedTimer()
    }

    private func discardEngine() {
        guard let recording = current else { return }
        current = nil
        recording.ended = true
        recording.discarded = true
        recording.pipeline?.discard()
        areaOutline.hide()
        disconnectInputs()
        stopElapsedTimer()
        log("recording discarded")
    }

    /// Input, context and the Chrome/Electron flags follow the recording while it runs.
    private func connectInputs(to pipeline: RecordingPipeline, contextSource: ContextSource) {
        bridge.value = InputBridge(mapping: { pipeline.mapping }, pipeline: pipeline, labels: ax)
        context.begin(ContextTracker.Hooks(
            reserve: { pipeline.reserve($0) },
            fill: { pipeline.fill($0, with: $1) },
            submit: { pipeline.submit($0) }), source: contextSource)
        flags.enableForRunningApps()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                MainActor.assumeIsolated { self?.flags.enable(for: app) }
            })
        }
    }

    private func disconnectInputs() {
        guard bridge.value != nil || !workspaceObservers.isEmpty else { return }
        bridge.value = nil
        context.end()
        flags.clearAll()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers = []
    }

    private func finished(_ recording: Recording, _ result: Result<FinishedCapture, Error>) {
        guard let id = recording.captureID else { return }
        switch result {
        case .success(let capture):
            finishedCaptures[id] = capture
            handle(.exported(captureID: id, success: true))
        case .failure(let error):
            log("capture \(id) couldn't be saved: \(error)")
            handle(.exported(captureID: id, success: false))
        }
    }

    private func streamEnded(_ recording: Recording) {
        guard recording === current else { return }
        handle(.streamEnded)
    }

    private func candidatesChanged(_ count: Int, for recording: Recording) {
        recording.candidates = count
        guard recording === current else { return }
        refreshPill()
    }

    /// A frame was saved by hand: the pill confirms it at once, and so does a sound, since eyes are on the
    /// thing being saved (spec §3.2).
    private func frameSaved(for recording: Recording) {
        guard recording === current else { return }
        recording.savedAt = ProcessInfo.processInfo.systemUptime
        refreshPill()
        if machine.sounds { Sounds.playSaved() }
        // The 1 s timer isn't in step with the save, so the stop hint comes back by its own refresh.
        _ = Timer.onMainRunLoop(interval: PillText.savedDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPill() }
        }
    }

    // MARK: - The pill

    private func startElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = Timer.onMainRunLoop(interval: Self.elapsedInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handle(.elapsed)
                self?.refreshPill()
            }
        }
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }

    private func pillText(at time: TimeInterval) -> String {
        guard let recording = current else { return "" }
        let settings = settingsStore.settings
        return PillText.recording(mode: recording.mode, elapsed: time - recording.startedAt,
                                  frames: recording.candidates, maxFrames: settings.maxFrames,
                                  trigger: settings.triggerKey,
                                  justSaved: PillText.justSaved(savedAt: recording.savedAt, now: time))
    }

    private func refreshPill() {
        guard case .recording(_, revealed: true, _) = machine.state else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= noteUntil else { return }
        if noteUntil > 0 {
            noteUntil = 0
            pill.showRecording(pillText(at: now))
        } else {
            pill.update(pillText(at: now))
        }
    }

    private func showMessage(_ message: SessionMachine.PillMessage, at time: TimeInterval) {
        let text = PillText.message(message)
        if case .note = message, machine.state.isRecording {
            noteUntil = time + Self.noteDuration
            pill.place(on: current?.screen)
            pill.showMessage(text, button: nil, hideAfter: nil)
        } else {
            pill.place(on: current?.screen ?? Self.screen(containing: Self.cursorLocation()))
            pill.showMessage(text, button: PillButton(for: message))
        }
    }

    // MARK: - Targets

    private struct EngineTarget {
        var filter: SCContentFilter
        var sourcePixels: CGSize
        var screenRect: CGRect
        var description: String
        var kind: String
        /// A recorded window, which line 2 names (spec §4.2); nil for screens.
        var window: (id: CGWindowID, context: FrameContext)?
        /// An area recording: the part of the display that's captured. Nil for a whole screen or a window.
        var area: EngineArea?
    }

    private struct EngineArea {
        var target: AreaTarget
        var displayName: String
        var sourceRect: CGRect { target.sourceRect }
    }

    /// The display an area is on, the one holding its centre, and the area as the capture needs it. A display
    /// that's gone, or an area with nothing left on it, is `targetGone`.
    nonisolated static func areaTarget(_ area: CGRect, in snapshot: ContentSnapshot) throws
        -> (display: DisplayInfo, target: AreaTarget) {
        let centre = CGPoint(x: area.midX, y: area.midY)
        guard let display = snapshot.displays.first(where: { $0.frame.contains(centre) }),
              let target = AreaTarget(area: area, displayFrame: display.frame, displayPixelSize: display.pixelSize)
        else { throw CaptureError.targetGone }
        return (display, target)
    }

    /// "800×400 pt at (560, 300) of its display, 800×400 px", for the log.
    nonisolated static func areaLogNote(_ target: AreaTarget) -> String {
        let rect = target.sourceRect
        return "\(Int(rect.width))×\(Int(rect.height)) pt at (\(Int(rect.minX)), \(Int(rect.minY))) of its display, "
            + "\(Int(target.sourcePixels.width))×\(Int(target.sourcePixels.height)) px"
    }

    /// The filter a screen recording uses: the display without Annotake, the banners, and the menu-bar icon.
    private static func displayFilter(_ display: DisplayInfo, plan: FilterPlan,
                                      content: SCShareableContent) throws -> SCContentFilter {
        guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else {
            throw CaptureError.targetGone
        }
        let excluded = content.applications.filter { plan.excludedBundleIDs.contains($0.bundleIdentifier) }
        let excepting = content.windows.filter { plan.exceptingWindowIDs.contains($0.windowID) }
        return SCContentFilter(display: scDisplay, excludingApplications: excluded, exceptingWindows: excepting)
    }

    /// An area of a display: the screen's own filter, with the stream cut to the area's source rect. Its
    /// description is written once the output size is known.
    private static func engineTarget(_ area: AreaTarget, on display: DisplayInfo, plan: FilterPlan,
                                     content: SCShareableContent) throws -> EngineTarget {
        EngineTarget(filter: try displayFilter(display, plan: plan, content: content),
                     sourcePixels: area.sourcePixels, screenRect: area.screenRect,
                     description: "Area on \(display.name)", kind: "area", window: nil,
                     area: EngineArea(target: area, displayName: display.name))
    }

    private static func engineTarget(_ target: ResolvedTarget, plan: FilterPlan,
                                     content: SCShareableContent) throws -> EngineTarget {
        switch target {
        case .display(let display):
            return EngineTarget(
                filter: try displayFilter(display, plan: plan, content: content),
                sourcePixels: display.pixelSize, screenRect: display.frame,
                description: "Screen: \(display.name)", kind: "screen", window: nil)
        case .window(let window):
            guard let scWindow = content.windows.first(where: { $0.windowID == window.id }) else {
                throw CaptureError.targetGone
            }
            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let scale = CGFloat(filter.pointPixelScale)
            let title = LabelResolver.normalize(window.title ?? "")
            return EngineTarget(
                filter: filter,
                sourcePixels: CGSize(width: filter.contentRect.width * scale, height: filter.contentRect.height * scale),
                screenRect: window.frame,
                description: title.isEmpty ? "Window: \(window.ownerName)" : "Window: \(window.ownerName) — \(title)",
                kind: "window",
                window: (window.id, FrameContext(app: window.ownerName, window: title.isEmpty ? nil : title)))
        }
    }

    /// What the resolver looks for. Area isn't resolved here: a recording with an area carries its rectangle,
    /// and one without, a hold, records the cursor's whole screen (area design §4.3).
    static func setting(_ target: Settings.RecordTarget) -> TargetResolver.Setting {
        switch target {
        case .cursorScreen, .area: .cursorScreen
        case .screen(let uuid): .screen(uuid: uuid)
        case .window(let id, _): .window(id: CGWindowID(id))
        }
    }

    nonisolated static func failure(_ error: Error) -> SessionMachine.StartFailure {
        switch error {
        case CaptureError.permissionDenied: .screenRecordingPermission
        case CaptureStoreError.saveLocationUnavailable: .saveLocationUnavailable
        default: .contentUnavailable
        }
    }

    /// The pointer in global points, top-left origin.
    static func cursorLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// The screen containing a global point (top-left origin).
    static func screen(containing point: CGPoint) -> NSScreen? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let cocoa = CGPoint(x: point.x, y: primaryHeight - point.y)
        return NSScreen.screens.first { NSMouseInRect(cocoa, $0.frame, false) } ?? NSScreen.main
    }
}
