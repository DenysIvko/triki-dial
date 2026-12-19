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
    let signals = Signals()
    let voice = Dictation()
    @Published var appID = ""
    @Published var selectedProfile = ""
    @Published var remaining = ""
    @Published var choosing = false { didSet { resetContext() } }
    var active: Profile { prefs.controls.profile(for: appID) }
    private var rotor: Action?
    private var rotaryID: UUID?
    private var rotaryTotal = 0.0
    private var lastTurn = -1.0
    private var quickVolume = false
    private var lastPressPID: pid_t?
    private var expiry: Timer?
    private var sessionTask: Task<Void, Never>?
    private var picker: [Choice] = []
    private var pickerIndex = 0
    private var focusMinutes = 0
    private var countdown: Timer?
    private var sceneID = UUID()

    var profile: Profile {
        get { prefs.controls.apps.first { $0.id == selectedProfile } ?? prefs.controls.base }
        set {
            var c = prefs.controls
            if let i = c.apps.firstIndex(where: { $0.id == selectedProfile }) {
                c.apps[i] = newValue
            } else {
                c.base = newValue
            }
            prefs.controls = c
        }
    }

    private func signal(_ pulse: Pulse, _ delta: Double = 0) {
        if prefs.controls.animate { signals.send(pulse, delta: delta) }
    }
    private func resetContext() {
        sceneID = UUID()
        dismiss()
        input = Gestures()
        signals.stop()
    }
    @Published var prefs = Preferences.load() {
        didSet {
            prefs.save()
            resetContext()
        }
    }
    @Published var status = "Starting Bluetooth"
    @Published var battery = ""
    @Published var firmware = ""
    @Published var connected = false
    @Published var paused = false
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

    static let isLab = Bundle.main.bundleIdentifier == "local.triki.dial.lab"
    @Published var standby = false
    private var started = false
    private var stable: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "local.triki.dial").first
    }
    func start(live: Bool = false) {
        guard !started else { return }
        if Self.isLab && !live && stable != nil {
            standby = true
            paused = true
            status = "Stable version is running"
            statusChanged?()
            return
        }
        started = true
        standby = false
        paused = false
        voice.message = { [weak self] text, live in
            guard let self else { return }
            self.recent = text
            if live {
                self.signal(.voice)
                self.hud.show(.toast("waveform", text + " · Release or click to finish"))
            } else {
                self.signals.stop()
                self.hud.toast(text, icon: "mic", seconds: 2)
            }
        }
        let workspace = NSWorkspace.shared
        appID = workspace.frontmostApplication?.bundleIdentifier ?? ""
        workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self.appID = app?.bundleIdentifier ?? ""
            if self.voice.active || self.input.showing || self.input.waitingForClick || self.input.pressed
                || self.sessionTask != nil
                || self.rotaryID != nil || self.rotor != nil
            {
                self.dismiss()
                self.input = Gestures()
                self.signals.stop()
            }
        }
        radio.onState = { [weak self] message, live in
            guard let self else { return }
            self.status = message
            self.connected = live
            self.lastActive = now
            self.measureFrom = now
            self.count = 0
            if !live {
                self.resetContext()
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

    func takeOver() {
        guard !started else { return }
        if let stable {
            guard stable.terminate() else {
                status = "Quit Triki Dial first"
                return
            }
            status = "Switching to Lab…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self else { return }
                if self.stable == nil { self.start(live: true) } else { self.status = "Quit Triki Dial first" }
            }
        } else {
            start(live: true)
        }
    }
    func shutdown() {
        dismiss()
        if started { radio.pause(true) }
    }
    func togglePause() {
        if standby {
            takeOver()
            return
        }
        paused.toggle()
        radio.pause(paused)
        statusChanged?()
    }

    var connectionHint: String {
        if standby { return "Stable version running · Switch to Lab" }
        if paused { return "Disconnected · Choose Connect" }
        if status.hasPrefix("Resting") { return "Resting · Choose Reconnect now" }
        if status == "Waiting for your Triki" || status == "Looking for Triki" {
            return "\(status) · Press Triki once"
        }
        return status
    }

    func reconnect() {
        if standby {
            takeOver()
            return
        }
        paused = false
        if suspended.isEmpty { radio.pause(false) }
    }

    func dismiss() {
        expiry?.invalidate()
        sessionTask?.cancel()
        sessionTask = nil
        voice.cancel()
        picker = []
        pickerIndex = 0
        focusMinutes = 0
        volume = nil
        quickVolume = false
        rotor = nil
        rotaryID = nil
        rotaryTotal = 0
        input.close(at: now)
        hud.hide()
    }

    func receive(_ frames: [Sample]) {
        let clock = now
        var tuning = prefs.tuning
        count += frames.count
        if clock - measureFrom > 2 {
            let rate = Int((Double(count) / (clock - measureFrom)).rounded())
            if meter.hz != rate { meter.hz = rate }
            count = 0
            measureFrom = clock
        }
        guard !paused, suspended.isEmpty, !choosing, editing == nil, let latest = frames.last else { return }
        for f in frames {
            if f.down || simd_length(f.gyro) > 30 { lastActive = clock }
            let profile = active
            tuning.quickSingle = true
            tuning.quickDouble = rotor == nil ? profile.twice != nil : rotor?.keys?.twice != nil
            tuning.quickImpact = rotor == nil && profile.strong != nil
            tuning.talk = rotor == nil && profile.talk
            tuning.direct = true
            tuning.alternate = rotor == nil && profile.pressed != nil
            tuning.timeout = volume == nil ? 18 : Double(prefs.volumeTimeout ?? 4)
            let wasPressed = input.pressed
            let event = input.feed(f, at: clock, tuning: tuning)
            if !wasPressed && input.pressed {
                lastPressPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                if voice.active {
                    voice.stop()
                    input.close(at: clock)
                } else {
                    signal(.press)
                }
            }
            if wasPressed && !input.pressed && input.waitingForClick { signal(.single) }
            if voice.active && event != .talkStop && event != .cancel { continue }
            if wasPressed != input.pressed {
                trace(
                    "button \(input.pressed ? "down" : "up"), impact \(String(format:"%.2f",input.lastImpact)) g")
            }
            if input.travel != 0 { signal(.turn(input.travel > 0 ? 1 : -1), input.travel) }
            if volume != nil && !quickVolume && input.travel != 0 {
                adjust(input.travel)
            } else if let event {
                handle(event)
            }
        }
        if voice.active { return }
        if input.showing && volume == nil {
            if hud.state.held != input.pressed { hud.state.held = input.pressed }
            if hud.state.fraction != input.fraction { hud.state.fraction = input.fraction }
        } else if !input.showing && input.pressed && !input.consumed && input.held > 0.32
            && !input.movedWhilePressed
        {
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
        let state = hud.state
        if case .direct = event {} else { trace("gesture \(event)") }
        switch event {
        case .direct(let delta, let pressed):
            sessionTask?.cancel()
            sessionTask = nil
            signal(.turn(delta > 0 ? 1 : -1), delta)
            let id = pressed ? active.pressed : active.turn
            if let item = rotor ?? prefs.action(id), item.kind.rotary {
                direct(item, delta: delta)
            }
        case .open:
            sessionTask?.cancel()
            sessionTask = nil
            expiry?.invalidate()
            quickVolume = false
            volume = nil
            rotor = nil
            rotaryID = nil
            signal(.hold)
            targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            state.actions = prefs.wheel(active)
            state.index = 0
            state.held = input.pressed
            state.fraction = 0
            recent = "Wheel open"
            hud.show(.wheel)
            if prefs.feedback && connected { radio.blink() }
        case .move(let steps):
            if focusMinutes > 0 {
                focusMinutes = min(120, max(5, focusMinutes + steps * 5))
                updateFocus()
                return
            }
            if !picker.isEmpty {
                pickerIndex = (pickerIndex + steps % picker.count + picker.count) % picker.count
                hud.state.index = pickerIndex
                return
            }
            let actions = state.actions
            guard !actions.isEmpty else { return }
            state.index = ((state.index + steps) % actions.count + actions.count) % actions.count
            recent = "\(steps > 0 ? "↻" : "↺")  \(actions[state.index].name)"
            trace("position \(state.index + 1)")
        case .cancel:
            let finished = volume != nil
            recent = finished ? "Volume set" : "Cancelled"
            dismiss()
            signal(finished ? .done : .cancel)
        case .select:
            signal(.single)
            if focusMinutes > 0 {
                let minutes = focusMinutes
                dismiss()
                startFocus(minutes)
                return
            }
            if !picker.isEmpty {
                let row = picker[pickerIndex]
                dismiss()
                let result = row.activate()
                hud.toast(
                    result ?? row.success,
                    icon: result == nil ? "checkmark.circle.fill" : "exclamationmark.triangle")
                return
            }
            if volume != nil {
                dismiss()
                recent = "Volume set"
                return
            }
            guard state.actions.indices.contains(state.index) else {
                dismiss()
                return
            }
            let action = state.actions[state.index]
            if action.kind == .key
                && targetPID != NSWorkspace.shared.frontmostApplication?.processIdentifier
            {
                hud.toast("Active app changed. Try again.", icon: "exclamationmark.triangle")
                return
            }
            dismiss()
            perform(action)
        case .talkStart:
            if let pid = lastPressPID { startVoice(pid) }
        case .talkStop: voice.stop()
        case .singleClick, .doubleClick, .strongClick:
            signal(event == .strongClick ? .strong : event == .doubleClick ? .double : .single)
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard lastPressPID == nil || pid == lastPressPID else { return }
            targetPID = pid
            let id = event == .doubleClick ? active.twice : event == .strongClick ? active.strong : active.tap
            guard let action = rotor ?? prefs.action(id) else { return }
            if action.kind == .dial {
                if let key = event == .doubleClick ? action.keys?.twice : action.keys?.tap {
                    if let error = send(key) {
                        dismiss()
                        hud.toast(error, icon: "exclamationmark.triangle")
                    } else {
                        hud.toast(key.display, icon: "keyboard")
                        if rotor != nil { expire(action.keys?.timeout ?? 4) }
                    }
                } else if rotor != nil {
                    dismiss()
                }
            } else if rotor != nil {
                dismiss()
                if action.kind == .tracks { perform(Action(name: "Play/Pause", kind: .play)) }
            } else {
                dismiss()
                perform(action)
            }
        }
    }

    private func adjust(_ travel: Double) {
        guard var dial = volume else { return }
        let previous = dial.motion.level
        dial.motion.turn(travel)
        volume = dial
        let level = dial.motion.level
        if quickVolume {
            if prefs.controls.quickHUD { hud.show(.smallVolume(level, dial.motion.position)) }
        } else {
            hud.state.display = .volume(level, position: dial.motion.position)
        }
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

    private func perform(_ action: Action) {
        switch action.kind {
        case .mic:
            let result = Media.toggleMic()
            recent = result.message
            hud.toast(result.message, icon: result.icon)
            return
        case .focus:
            if countdown != nil {
                stopFocus()
                hud.toast("Timer stopped", icon: "timer")
                return
            }
            focusMinutes = 25
            input.begin(at: now)
            updateFocus()
            return
        case .output:
            showChoices(Media.speakers().map { .output($0.0, $0.1) })
            return
        case .agents:
            hud.show(.toast("bolt.horizontal.circle", "Reading Agent Sessions…"))
            sessionTask = Task { @MainActor [weak self] in
                do {
                    let rows = try await SessionFeed.read()
                    guard !Task.isCancelled else { return }
                    self?.sessionTask = nil
                    self?.showChoices(rows.map { .agent($0) })
                } catch {
                    if !Task.isCancelled {
                        self?.sessionTask = nil
                        self?.hud.toast("Start Agent Sessions on this computer", icon: "bolt.horizontal.circle")
                    }
                }
            }
            return
        case .dial, .scroll, .tracks:
            rotor = action
            input.armDial(at: now)
            hud.state.spin = 0
            hud.show(
                .rotary(
                    action.name, action.kind.icon, 0, action.keys?.left?.display ?? "↶",
                    action.keys?.right?.display ?? "↷"))
            expire(action.keys?.timeout ?? 4)
            return
        case .scene:
            sceneID = UUID()
            let steps = (action.sequence ?? []).compactMap(prefs.action)
            guard !steps.isEmpty, steps.count == action.sequence?.count,
                steps.allSatisfy({ $0.kind.sequenceSafe && $0.valid })
            else {
                hud.toast("Check sequence in Wheel", icon: "exclamationmark.triangle")
                return
            }
            sequence(steps[...], sceneID)
            return
        case .voice:
            if let pid = targetPID { startVoice(pid) }
            return
        default: break
        }
        if action.kind == .volume {
            guard let output = Media.output() else {
                dismiss()
                hud.toast("This output has no software volume control", icon: "speaker.slash")
                return
            }
            let wheel = prefs.wheel(active)
            let index = wheel.firstIndex(where: { $0.id == action.id }) ?? 0
            let motion = VolumeMotion(
                initial: output.initial, items: visibleItems(wheel.count, at: index),
                step: prefs.volumeStep ?? 2)
            volume = (motion, output)
            input.begin(at: now)
            recent = "Volume · \(motion.level)%"
            hud.show(.volume(motion.level, position: motion.position))
            return
        }
        hud.hide()
        recent = "Running \(action.name)"
        action.run { [weak self] error in
            guard let self else { return }
            trace(error == nil ? "Action dispatched" : "Action failed")
            self.recent = error ?? action.name
            if !self.input.showing && self.rotor == nil && !self.voice.active && !self.quickVolume {
                self.hud.toast(
                    self.recent, icon: error == nil ? "checkmark.circle.fill" : "exclamationmark.triangle",
                    seconds: error == nil ? 1.2 : 3)
            }
        }
    }
}

extension Controller {
    private func showChoices(_ rows: [Choice]) {
        guard !rows.isEmpty else {
            hud.toast("Nothing available", icon: "tray")
            return
        }
        picker = rows
        pickerIndex = 0
        hud.state.index = 0
        hud.state.fraction = 0
        input.begin(at: now)
        hud.show(.choices(rows))
    }
    private func expire(_ seconds: Int) {
        expiry?.invalidate()
        expiry = Timer.scheduledTimer(withTimeInterval: Double(seconds), repeats: false) { [weak self] _ in
            guard let self, !self.input.showing, !self.voice.active else { return }
            if self.input.pressed || self.input.waitingForClick {
                self.expire(1)
                return
            }
            self.rotor = nil
            self.rotaryID = nil
            self.quickVolume = false
            self.volume = nil
            self.hud.hide()
        }
    }
    private func send(_ key: KeyChord) -> String? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
            pid != ProcessInfo.processInfo.processIdentifier, pid == targetPID
        else { return "Switch to the target app first" }
        return key.send()
    }
    private func direct(_ action: Action, delta: Double) {
        let t = now
        if rotaryID != action.id || t - lastTurn > 0.42 {
            rotaryTotal = 0
            targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
        if action.kind != .volume {
            quickVolume = false
            volume = nil
        }
        lastTurn = t
        rotaryID = action.id
        if action.kind == .volume {
            if !quickVolume {
                guard let output = Media.output() else {
                    hud.toast("No volume control", icon: "speaker.slash")
                    return
                }
                quickVolume = true
                volume = (
                    VolumeMotion(
                        initial: output.initial, items: min(8, prefs.wheel(active).count),
                        step: prefs.volumeStep ?? 2), output
                )
            }
            adjust(delta)
            expire(prefs.volumeTimeout ?? 4)
            return
        }
        let d = delta * (action.keys?.sensitivity ?? 1)
        rotaryTotal += d
        let count = abs(rotaryTotal) >= 0.68 ? Int(rotaryTotal.rounded()) : 0
        rotaryTotal -= Double(count)
        var failure: String?
        if action.kind == .scroll {
            if !AXIsProcessTrusted() {
                failure = "Allow Accessibility for scrolling"
            } else {
                CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                    wheel1: -Int32((d * 170).rounded()), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
            }
        } else if count != 0 {
            for _ in 0..<min(3, abs(count)) {
                if action.kind == .tracks {
                    failure = Media.key(count > 0 ? 17 : 18)
                } else if let key = count > 0 ? action.keys?.right : action.keys?.left {
                    failure = send(key)
                }
                if failure != nil { break }
            }
        }
        if let failure {
            dismiss()
            hud.toast(failure, icon: "exclamationmark.triangle")
            return
        }
        hud.state.spin += d / 8
        if prefs.controls.quickHUD || rotor != nil {
            hud.show(
                .rotary(
                    action.name, action.kind.icon, hud.state.spin, action.keys?.left?.display ?? "↶",
                    action.keys?.right?.display ?? "↷"))
        }
        expire(rotor == nil ? 1 : action.keys?.timeout ?? 4)
    }
    private func startVoice(_ pid: pid_t) {
        guard pid != ProcessInfo.processInfo.processIdentifier,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        else {
            hud.toast("Focus a text field first", icon: "mic")
            return
        }
        expiry?.invalidate()
        voice.start(language: prefs.controls.language, pid: pid)
    }
    private func updateFocus() {
        hud.show(.minutes(focusMinutes))
    }
    func stopFocus() {
        countdown?.invalidate()
        countdown = nil
        remaining = ""
        statusChanged?()
    }
    private func startFocus(_ minutes: Int) {
        let end = Date().addingTimeInterval(Double(minutes * 60))
        remaining = "\(minutes):00"
        statusChanged?()
        hud.toast("Focus · \(minutes) min", icon: "timer")
        countdown = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let seconds = max(0, Int(ceil(end.timeIntervalSinceNow)))
            if seconds == 0 {
                self.stopFocus()
                if !self.input.showing && !self.voice.active {
                    self.hud.toast("Time for a break", icon: "cup.and.saucer.fill", seconds: 4)
                }
                self.signal(.done)
            } else {
                self.remaining = String(format: "%d:%02d", seconds / 60, seconds % 60)
                self.statusChanged?()
            }
        }
    }
    private func sequence(_ items: ArraySlice<Action>, _ id: UUID) {
        guard id == sceneID else { return }
        guard let first = items.first else {
            hud.toast("Sequence complete")
            return
        }
        guard first.kind != .key || targetPID == NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            hud.toast("Focus changed · sequence stopped", icon: "pause.circle")
            return
        }
        first.run { [weak self] error in
            guard let self, self.sceneID == id else { return }
            if let error {
                self.hud.toast(error, icon: "exclamationmark.triangle")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
                self?.sequence(items.dropFirst(), id)
            }
        }
    }
}
