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
    let cast = CastRemote()
    let hud = HUD()
    let meter = Meter()
    let signals = Signals()
    var openSettings: (() -> Void)?
    @Published var authorized = AXIsProcessTrusted()

    func requestAccessibility() {
        authorized = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    private func signal(_ pulse: Pulse, _ delta: Double = 0) {
        if prefs.animate { signals.send(pulse, delta: delta) }
    }
    @Published var prefs = Preferences.load() {
        didSet {
            prefs.save()
            dismiss()
            signals.stop()
        }
    }
    @Published var status = "Starting Bluetooth"
    @Published var battery = ""
    @Published var firmware = ""
    @Published var connected = false
    @Published var paused = false
    let options = AppOptions()
    private var levelDial: (motion: VolumeMotion, output: LevelOutput)?
    private let volumeWriter = VolumeWriter()
    private let brightnessWriter = VolumeWriter()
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
    private var suspended = Set<Notification.Name>()

    func start() {
        radio.onState = { [weak self] message, live in
            guard let self else { return }
            self.status = message
            self.connected = live
            self.lastActive = now
            self.measureFrom = now
            self.count = 0
            if !live {
                self.dismiss()
                self.input = Gestures()
                self.signals.stop()
                self.battery = ""
                self.firmware = ""
                self.meter.hz = 0
                self.meter.held = 0
                self.meter.turn = 0
            }
            self.statusChanged?()
        }
        radio.onDetails = { [weak self] name, value in
            trace("\(name) \(value)")
            if name == "Battery" { self?.battery = value }
            if name == "Firmware" { self?.firmware = value }
            self?.statusChanged?()
        }
        radio.onSamples = { [weak self] frames in self?.receive(frames) }
        cast.notice = { [weak self] message in
            guard let self else { return }
            self.recent = message
            if !self.input.showing { self.hud.toast(message, icon: "tv") }
        }
        cast.start()
        radio.start()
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
        levelDial = nil
        input.close(at: now)
        hud.hide()
    }

    private func receive(_ frames: [Sample]) {
        let clock = now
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
            tuning.timeout = levelDial == nil ? 18 : Double(prefs.volumeTimeout)
            let wasPressed = input.pressed
            let event = input.feed(f, at: clock, tuning: tuning)
            if !wasPressed && input.pressed { signal(.press) }
            if input.releasedCount > 0 { signal(.clicks(input.releasedCount)) }
            if input.rotation != 0 { signal(.turn(input.rotation > 0 ? 1 : -1), input.rotation) }
            if wasPressed != input.pressed {
                trace(
                    "button \(input.pressed ? "down" : "up"), impact \(String(format:"%.2f",input.lastImpact)) g")
            }
            if levelDial != nil && input.travel != 0 {
                adjust(input.travel)
            } else if let event {
                handle(event)
            }
        }
        if input.showing && levelDial == nil {
            if hud.state.held != input.pressed { hud.state.held = input.pressed }
            if hud.state.fraction != input.fraction { hud.state.fraction = input.fraction }
        } else if !input.showing && input.pressed && !input.consumed && input.held > 0.32 {
            hud.show(.hold(min(1, input.held / tuning.hold)))
        } else if case .hold = hud.state.display {
            hud.hide()
        }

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

    func handle(_ event: Gesture) {
        let actions = prefs.actions
        let state = hud.state
        trace("gesture \(event)")
        switch event {
        case .open:
            signal(.hold)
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
            recent = levelDial == nil ? "Cancelled" : levelName + " set"
            signal(levelDial == nil ? .cancel : .done)
            dismiss()
        case .select:
            signal(.clicks(1))
            if levelDial != nil {
                recent = levelName + " set"
                dismiss()
                return
            }
            guard state.actions.indices.contains(state.index) else { return }
            perform(state.actions[state.index])
        case .clicks(let count):
            if let action = prefs.binding(count) { perform(action) }
        }
    }
    private var levelName: String { levelDial?.output.brightness == true ? "Brightness" : "Volume" }

    private func adjust(_ travel: Double) {
        guard var dial = levelDial else { return }
        let previous = dial.motion.level
        dial.motion.turn(travel)
        levelDial = dial
        let level = dial.motion.level
        hud.state.display = .level(level, position: dial.motion.position, brightness: dial.output.brightness)
        guard level != previous else { return }
        recent = "\(levelName) · \(level)%"
        let writer = dial.output.brightness ? brightnessWriter : volumeWriter
        writer.submit { [weak self, output = dial.output] in
            guard !output.set(level) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.levelDial?.output.session == output.session else { return }
                self.dismiss()
                self.hud.toast(
                    output.brightness ? "Cannot change display brightness" : "Check the audio output",
                    icon: "exclamationmark.triangle")
            }
        }
    }

    private func perform(_ action: Action) {
        if action.unassigned {
            dismiss()
            focus = prefs.actions.firstIndex { $0.id == action.id } ?? 0
            openSettings?()
            editing = action
            return
        }
        if action.kind == .volume || action.kind == .brightness {
            let brightness = action.kind == .brightness
            let target = brightness ? nil : cast.route
            hud.state.tv = target != nil
            let remote = target.map { route in
                LevelOutput(initial: Float(route.level) / 100, brightness: false) { [cast] level in
                    cast.send(String(level), on: route)
                }
            }
            guard let output = remote ?? LevelOutput.open(brightness: brightness) else {
                dismiss()
                hud.toast(
                    brightness ? "Brightness unavailable on this display" : "No software volume control",
                    icon: "exclamationmark.triangle")
                return
            }
            let motion = VolumeMotion(
                initial: output.initial, items: prefs.actions.count,
                step: prefs.volumeStep)
            levelDial = (motion, output)
            input.begin(at: now)
            recent = "\(levelName) · \(motion.level)%"
            hud.show(.level(motion.level, position: motion.position, brightness: brightness))
            return
        }
        hud.hide()
        recent = "Running \(action.name)"
        if let command = CastRoute.command(for: action.kind), let target = cast.route {
            if !cast.send(command, on: target) { hud.toast("TV session ended", icon: "tv") }
            return
        }
        action.run { [weak self] error in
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
