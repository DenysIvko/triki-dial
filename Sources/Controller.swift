import AppKit
import SwiftUI
import simd

private var now: Double { ProcessInfo.processInfo.systemUptime }

final class Meter: ObservableObject {
    @Published var held = 0.0
    @Published var turn = 0.0
    @Published var impact = 0.0
    @Published var hz = 0
}

final class Controller: ObservableObject {
    let radio = Radio()
    let hud = HUD()
    let meter = Meter()
    @Published var prefs = Preferences.load() {
        didSet {
            prefs.save()
            if input.showing { dismiss() }
        }
    }
    @Published var status = "Bluetooth not started"
    @Published var battery = ""
    @Published var firmware = ""
    @Published var connected = false
    @Published var paused = true
    let options = AppOptions()
    private var volume: (motion: VolumeMotion, output: Media.Output)?
    private let volumeWriter = VolumeWriter()
    @Published var recent = "Ready"
    @Published var focus = 0
    @Published var editing: Action? {
        didSet { dismiss() }
    }
    weak var settingsWindow: NSWindow?
    var statusChanged: (() -> Void)?
    private var input = Gestures()
    private var lastMeter = 0.0
    private var lastActive = now
    private var measureFrom = now
    private var count = 0
    private var targetPID: pid_t?
    private var suspended = Set<Notification.Name>()

    @Published private(set) var setup: Practice?
    @Published private(set) var setupPaused = false
    private var releaseSamples = 0

    private func resetInput() {
        dismiss()
        input = Gestures()
        // Ignore a held button (even a partially debounced press) across mode
        // changes and interrupted streams until we see a stable release.
        releaseSamples = 2
    }

    func beginSetup() {
        resetInput()
        setupPaused = false
        setup = Practice()
    }

    func pauseSetup(_ value: Bool) {
        guard setup != nil, value != setupPaused else { return }
        resetInput()
        if setup?.stage != .selected { setup = Practice() }
        setupPaused = value
    }

    func endSetup() {
        guard setup != nil else { return }
        resetInput()
        setup = nil
        setupPaused = false
    }

    func connectionChanged(_ message: String, _ live: Bool) {
        status = message
        if connected != live { ProductAnalytics.shared.capture(live ? .connected : .disconnected) }
        connected = live
        if live { paused = false }
        lastActive = now
        measureFrom = now
        count = 0
        if !live {
            resetInput()
            if setup != nil { setup = Practice() }
            battery = ""
            firmware = ""
            meter.hz = 0
            meter.held = 0
            meter.turn = 0
        }
        statusChanged?()
    }

    func start(connect: Bool = true) {
        radio.onState = { [weak self] message, live in self?.connectionChanged(message, live) }
        radio.onDetails = { [weak self] name, value in
            trace("\(name) \(value)")
            if name == "Battery" { self?.battery = value }
            if name == "Firmware" { self?.firmware = value }
            self?.statusChanged?()
        }
        radio.onSamples = { [weak self] frames in self?.receive(frames) }
        if connect { reconnect() }
        for (center, off, on) in [
            (
                NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidSleepNotification,
                NSWorkspace.screensDidWakeNotification
            ),
            (
                DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"),
                Notification.Name("com.apple.screenIsUnlocked")
            ),
        ] {
            center.addObserver(forName: off, object: nil, queue: .main) { [weak self] _ in
                self?.suspend(true, reason: off)
            }
            center.addObserver(forName: on, object: nil, queue: .main) { [weak self] _ in
                self?.suspend(false, reason: off)
            }
        }
    }

    private func suspend(_ value: Bool, reason: Notification.Name) {
        let wasActive = suspended.isEmpty
        if value { suspended.insert(reason) } else { suspended.remove(reason) }
        if !paused && wasActive != suspended.isEmpty { radio.pause(!suspended.isEmpty) }
    }

    func togglePause() {
        paused.toggle()
        radio.pause(paused)
        statusChanged?()
    }

    var connectionHint: String {
        if paused { return "Disconnected · Choose Connect" }
        if status.hasPrefix("Resting") { return "Resting · Choose Reconnect now" }
        if status == "Waiting for your Triki" || status == "Looking for Triki" {
            return "\(status) · Press Triki once"
        }
        return status
    }

    func reconnect() {
        paused = false
        if suspended.isEmpty { radio.pause(false) }
    }

    func dismiss() {
        volume = nil
        input.close(at: now)
        hud.hide()
    }

    func receive(_ frames: [Sample], at clock: Double = now) {
        var tuning = prefs.tuning
        count += frames.count
        if clock - measureFrom > 2 {
            let rate = Int((Double(count) / (clock - measureFrom)).rounded())
            if meter.hz != rate { meter.hz = rate }
            count = 0
            measureFrom = clock
        }
        guard suspended.isEmpty, editing == nil, let latest = frames.last else { return }
        for f in frames {
            if f.down || simd_length(f.gyro) > 30 { lastActive = clock }
            if setup != nil && (!connected || setupPaused || setup?.stage == .selected) { continue }
            if releaseSamples > 0 {
                releaseSamples = f.down ? 2 : releaseSamples - 1
                if f.down && setup?.needsRelease == false { setup?.needsRelease = true }
                if releaseSamples == 0 && setup?.needsRelease == true { setup?.needsRelease = false }
                continue
            }
            tuning.timeout = volume == nil ? 18 : Double(prefs.volumeTimeout ?? 4)
            let wasPressed = input.pressed
            let event = input.feed(f, at: clock, tuning: tuning)
            if wasPressed != input.pressed {
                if setup != nil {
                    if !input.pressed { setup?.release = false }
                    setup?.holding = input.pressed && !input.showing
                }
                trace(
                    "button \(input.pressed ? "down" : "up"), impact \(String(format:"%.2f",input.lastImpact)) g")
            }
            if volume != nil && input.travel != 0 {
                adjust(input.travel)
            } else if let event {
                handle(event)
            }
        }
        if setup == nil { updateOverlay(tuning) }
        else if setup?.fraction != input.fraction { setup?.fraction = input.fraction }

        if clock - lastMeter > 0.10, settingsWindow?.isVisible == true {
            lastMeter = clock
            if meter.held != input.held { meter.held = input.held }
            let turn = abs(latest.gyro.z) < 3 ? 0 : latest.gyro.z * (latest.accel.z > 0 ? -1 : 1)
            if meter.turn != turn { meter.turn = turn }
            if meter.impact != input.lastImpact { meter.impact = input.lastImpact }
        }
        if prefs.sleepMinutes > 0 && clock - lastActive > Double(prefs.sleepMinutes * 60) {
            radio.sleepUntilWake()
        }
    }

    private func updateOverlay(_ tuning: Tuning) {
        if input.showing && volume == nil {
            if hud.state.held != input.pressed { hud.state.held = input.pressed }
            if hud.state.fraction != input.fraction { hud.state.fraction = input.fraction }
        } else if !input.showing && input.pressed && !input.consumed && input.held > 0.32 {
            hud.show(.hold(min(1, input.held / tuning.hold)))
        } else if case .hold = hud.state.display {
            hud.hide()
        }
    }

    func handle(_ event: Gesture) {
        let actions = prefs.actions
        if setup != nil {
            guard connected, !setupPaused else { return }
            setup?.apply(event, count: actions.count, pressed: input.pressed)
            return
        }
        let state = hud.state
        trace("gesture \(event)")
        switch event {
        case .open:
            ProductAnalytics.shared.capture(.wheelOpened)
            targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            state.index = 0
            state.actions = actions
            state.held = input.pressed
            state.fraction = 0
            recent = "Wheel open"
            hud.show(.wheel)
            if prefs.feedback && connected { radio.blink() }
        case .move(let steps):
            state.index = ((state.index + steps) % actions.count + actions.count) % actions.count
            recent = "\(steps > 0 ? "↻" : "↺")  \(actions[state.index].name)"
            trace("position \(state.index + 1)")
        case .cancel:
            recent = volume == nil ? "Cancelled" : "Volume set"
            volume = nil
            hud.hide()
        case .select:
            if volume != nil {
                dismiss()
                recent = "Volume set"
                return
            }
            let action = state.actions[state.index]
            if action.kind == .key
                && targetPID != NSWorkspace.shared.frontmostApplication?.processIdentifier
            {
                ProductAnalytics.shared.capture(.actionResult, kind: action.kind, trigger: .wheel, result: .failed)
                hud.toast("Active app changed. Try again.", icon: "exclamationmark.triangle")
                return
            }
            perform(action, trigger: .wheel)
        case .doubleClick, .strongClick:
            let id = event == .doubleClick ? prefs.doubleID : prefs.strongID
            if let action = actions.first(where: { $0.id == id }) {
                perform(action, trigger: event == .doubleClick ? .doubleClick : .strongClick)
            }
        }
    }

    private func adjust(_ travel: Double) {
        guard var dial = volume else { return }
        let previous = dial.motion.level
        dial.motion.turn(travel)
        volume = dial
        let level = dial.motion.level
        hud.state.display = .volume(level, position: dial.motion.position)
        guard level != previous else { return }
        recent = "Volume · \(level)%"
        volumeWriter.submit { [weak self, output = dial.output] in
            guard !output.set(level) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.volume?.output.session == output.session else { return }
                self.dismiss()
                self.hud.toast("Check the audio output and try again", icon: "speaker.slash")
            }
        }
    }

    private func perform(_ action: Action, trigger: ProductAnalytics.Trigger) {
        if action.kind == .volume {
            guard let output = Media.output() else {
                ProductAnalytics.shared.capture(.actionResult, kind: action.kind, trigger: trigger, result: .failed)
                dismiss()
                hud.toast("This output has no software volume control", icon: "speaker.slash")
                return
            }
            let index = prefs.actions.firstIndex(where: { $0.id == action.id }) ?? 0
            let motion = VolumeMotion(
                initial: output.initial, items: visibleItems(prefs.actions.count, at: index),
                step: prefs.volumeStep ?? 2)
            volume = (motion, output)
            input.begin(at: now)
            recent = "Volume · \(motion.level)%"
            hud.show(.volume(motion.level, position: motion.position))
            ProductAnalytics.shared.capture(.actionResult, kind: action.kind, trigger: trigger, result: .accepted)
            return
        }
        hud.hide()
        recent = "Running \(action.name)"
        action.run { [weak self] error in
            ProductAnalytics.shared.capture(.actionResult, kind: action.kind, trigger: trigger, result: error == nil ? .accepted : .failed)
            guard let self else { return }
            trace(error == nil ? "Action dispatched" : "Action failed")
            self.recent = error ?? action.name
            if !self.input.showing {
                self.hud.toast(
                    self.recent, icon: error == nil ? "checkmark.circle.fill" : "exclamationmark.triangle",
                    seconds: error == nil ? 1.2 : 3)
            }
        }
    }
}
