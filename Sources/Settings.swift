import AppKit
import ServiceManagement
import SwiftUI

struct Editor: View {
    @State var action: Action
    var available: [Action] = []
    let save: (Action) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var monitor: Any?
    @State private var recording: String?
    @State private var shortcuts: [String] = []

    private func pickFile() {
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.canChooseFiles = true
        open.allowsMultipleSelection = false
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        if open.runModal() == .OK, let url = open.url {
            action.target = url.path
            if action.name.isEmpty { action.name = url.deletingPathExtension().lastPathComponent }
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    private func record(_ slot: String = "Key", _ target: Binding<KeyChord?>? = nil) {
        if monitor != nil {
            stopListening()
            return
        }
        recording = slot
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            defer { stopListening() }
            if event.keyCode != 53, let chord = KeyChord(event) {
                if let target {
                    target.wrappedValue = chord
                    return nil
                }
                action.chord = chord
                if action.name.isEmpty { action.name = chord.display }
            }
            return nil
        }
    }

    private func loadShortcuts() {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let names = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            DispatchQueue.main.async { shortcuts = names.sorted() }
        }
    }

    private var dialKeys: Binding<DialKeys> {
        Binding(get: { action.keys ?? DialKeys() }, set: { action.keys = $0 })
    }
    private func keySlot(_ label: String, _ key: Binding<KeyChord?>) -> some View {
        HStack {
            Text(label)
            Spacer()
            Button(recording == label ? "Listening… Esc to stop" : key.wrappedValue?.display ?? "Record keys") {
                record(label, key)
            }
            Button {
                key.wrappedValue = nil
            } label: {
                Image(systemName: "xmark.circle")
            }.disabled(key.wrappedValue == nil)
        }
    }
    private var dialControls: some View {
        VStack(spacing: 12) {
            keySlot("↶  Turn left", dialKeys.left)
            keySlot("↷  Turn right", dialKeys.right)
            keySlot("Click · optional", dialKeys.tap)
            keySlot("Double click · optional", dialKeys.twice)
            Stepper(
                "Sensitivity   \(dialKeys.wrappedValue.sensitivity, specifier:"%g")×", value: dialKeys.sensitivity,
                in: 0.5...3, step: 0.25)
            Stepper("Exit after \(dialKeys.wrappedValue.timeout) s", value: dialKeys.timeout, in: 2...20)
        }
    }
    private var sceneControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Choose up to 12 steps. A failed action stops the sequence.").foregroundStyle(.secondary)
            ScrollView {
                VStack {
                    ForEach(Array((action.sequence ?? []).enumerated()), id: \.offset) { i, id in
                        HStack {
                            Text("\(i+1). " + (available.first { $0.id == id }?.name ?? "Missing action"))
                            Spacer()
                            Button {
                                action.sequence?.remove(at: i)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                        }
                    }
                }
            }.frame(height: 140)
            Menu("Add a step") {
                ForEach(available.filter { $0.kind.sequenceSafe && $0.id != action.id }) { a in
                    Button(a.name) { action.sequence = (action.sequence ?? []) + [a.id] }
                }
            }.disabled((action.sequence?.count ?? 0) >= 12)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Wheel action").font(.title2.bold()).foregroundStyle(lilac)
            Picker("Type", selection: $action.kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.menu)
            .onChange(of: action.kind) {
                stopListening()
                if action.name.isEmpty || Kind.allCases.contains(where: { $0.rawValue == action.name }) {
                    action.name = action.kind.simple ? action.kind.rawValue : ""
                }
                action.target = ""
                action.chord = nil
                action.keys = action.kind == .dial ? DialKeys() : nil
                action.sequence = action.kind == .scene ? [] : nil
            }
            TextField("Display name", text: $action.name).textFieldStyle(.roundedBorder)
            Group {
                switch action.kind {
                case .dial: dialControls
                case .scene: sceneControls
                case .volume, .play, .agents, .focus, .next, .previous, .voice, .scroll, .tracks, .mic, .mute,
                    .output:
                    Label(action.detail, systemImage: action.kind.icon)
                case .file:
                    HStack {
                        Button("Choose...") { pickFile() }
                        Text(action.target.isEmpty ? "Select an app, document or folder" : action.target)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                case .web:
                    TextField("https://example.com", text: $action.target).textFieldStyle(.roundedBorder)
                case .key:
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Button(monitor == nil ? "Record keys" : "Listening... Esc to stop") { record() }
                            Text(action.chord?.display ?? "").font(.title3.bold())
                        }
                        Text(
                            "Sends keys to the frontmost app. Allow Triki Dial in Privacy & Security > Accessibility when prompted."
                        ).foregroundStyle(.secondary)
                    }
                case .shortcut:
                    VStack(alignment: .leading) {
                        HStack {
                            TextField("Exact shortcut name", text: $action.target).textFieldStyle(.roundedBorder)
                            Menu("Choose") {
                                ForEach(shortcuts, id: \.self) { name in
                                    Button(name) {
                                        action.target = name
                                        if action.name.isEmpty { action.name = name }
                                    }
                                }
                            }.fixedSize().disabled(shortcuts.isEmpty)
                        }
                        Text("Build multi-step tasks in Apple's Shortcuts app.").foregroundStyle(.secondary)
                    }.onAppear { loadShortcuts() }
                }
            }.frame(minHeight: 55, alignment: .topLeading)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save action") {
                    save(action)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(!action.valid || monitor != nil)
            }
        }
        .padding(26).frame(width: 480)
        .background(ink).tint(lilac).environment(\.colorScheme, .dark)
        .onDisappear { stopListening() }
    }
}

struct Readings: View {
    @ObservedObject var meter: Meter
    var body: some View {
        HStack(spacing: 0) {
            measurement("STREAM", "\(meter.hz) Hz")
            Divider().frame(height: 30)
            measurement("HOLD", String(format: "%.1f s", meter.held))
            Divider().frame(height: 30)
            measurement("TURN", String(format: "%.0f°/s", meter.turn))
            Divider().frame(height: 30)
            measurement("LAST IMPACT", String(format: "%.2f g", meter.impact))
        }.padding(.vertical, 13).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
    }

    private func measurement(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label).font(.system(size: 10, weight: .semibold)).tracking(0.7).foregroundStyle(
                .white.opacity(0.62))
            Text(value).font(.system(size: 15, weight: .medium, design: .rounded)).monospacedDigit()
        }.frame(maxWidth: .infinity)
    }
}

private struct ControllerBackdrop: View {
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color.purple.opacity(0.65), ink], center: .center, startRadius: 80, endRadius: 310)
            Canvas { context, size in
                for i in 0..<18 {
                    let t = Double(i) / 17
                    var curve = Path()
                    curve.move(to: CGPoint(x: -10, y: 120 + 100 * t))
                    curve.addCurve(
                        to: CGPoint(x: size.width + 10, y: 430 - 160 * t),
                        control1: CGPoint(x: 130, y: 410 + 100 * t),
                        control2: CGPoint(x: 250, y: 115 + 130 * t))
                    context.opacity = i % 5 == 0 ? 0.65 : 0.2
                    context.stroke(
                        curve,
                        with: .linearGradient(
                            Gradient(colors: spectrum),
                            startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                        lineWidth: i % 5 == 0 ? 2 : 1)
                }
            }
        }
        .clipped()
    }
}

struct SettingsView: View {
    @ObservedObject var model: Controller
    @State var tab = 4
    @State private var deleting: Action?
    private var actions: [Action] { model.prefs.actions }
    private var focused: Int { min(model.focus, actions.count - 1) }

    var body: some View {
        let preview = tab == 4 || tab == 5 ? model.prefs.wheel(model.profile) : actions
        let index = preview.firstIndex { $0.id == actions[focused].id } ?? 0
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Circle().fill(model.connected ? lilac : .orange).frame(width: 9, height: 9)
                    Text(model.status).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if model.standby {
                        Button("Switch to Lab") { model.takeOver() }.buttonStyle(.borderedProminent).tint(.indigo)
                    } else if !model.battery.isEmpty {
                        Label("≈" + model.battery, systemImage: batterySymbol).monospacedDigit()
                            .help("Estimate reported by Triki on connection. Values can change under load.")
                    }
                }.frame(height: 24)
                Spacer()
                Wheel(actions: preview, index: index, compact: true) { i in
                    guard let chosen = actions.firstIndex(where: { $0.id == preview[i].id }) else { return }
                    model.focus = chosen
                    tab = 0
                    model.editing = actions[chosen]
                }
                .scaleEffect(0.845).frame(width: 396, height: 396)
                Spacer()
                Text(
                    model.connected
                        ? model.recent
                        : model.standby
                            ? "Switch to Lab to hand over the controller"
                            : model.paused
                                ? "Connect to use your controller"
                                : model.status.hasPrefix("Resting")
                                    ? "Press after sleep or choose Reconnect now"
                                    : "Press the center of Triki once to wake it"
                )
                .font(.system(size: 14, weight: .medium)).lineLimit(1)
                .foregroundStyle(model.connected ? lilac : .white).padding(.bottom, 14)
                SignalStrip(signals: model.signals, live: model.connected, enabled: model.prefs.controls.animate)
                Readings(meter: model.meter)
            }
            .padding(22).frame(width: 448).foregroundStyle(.white).background(ControllerBackdrop())
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "dial.high.fill").font(.system(size: 18))
                        Text("Triki Dial").font(.system(size: 21, weight: .heavy, design: .rounded))
                    }
                    .foregroundStyle(ink).padding(.vertical, 7).padding(.horizontal, 12)
                    .background(
                        lilac,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 7, bottomLeadingRadius: 7,
                            bottomTrailingRadius: 25, topTrailingRadius: 25))
                    Spacer()
                    Text(Controller.isLab ? "LAB   /   Żabka Triki" : "For Żabka Triki").font(
                        .callout.weight(.medium)
                    ).foregroundStyle(.secondary)
                    Spacer()
                    OptionsButton(options: model.options)
                }
                Picker("Settings", selection: $tab) {
                    Text("Profiles").tag(4)
                    Text("Wheel").tag(0)
                    Text("Gallery").tag(5)
                    Text("Gestures").tag(1)
                    Text("Device").tag(2)
                    Text("App").tag(3)
                }.labelsHidden().pickerStyle(.segmented)
                if tab == 4 { ProfileView(model: model) }
                if tab == 5 { GalleryView(model: model, tab: $tab) }
                if tab == 0 { list }
                if tab == 1 { gestures }
                if tab == 2 { device }
                if tab == 3 { AppPanel(model: model, options: model.options) }
                Spacer(minLength: 0)
                Divider()
                Text(
                    "Hold for \(model.prefs.hold, specifier:"%g") s, release, then turn and click.\nHold for 1 s with the wheel open to cancel."
                ).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }.padding(24).frame(width: 524)
        }
        .frame(width: 972, height: 674)
        .background(Color(red: 0.125, green: 0.118, blue: 0.15))
        .tint(lilac)
        .environment(\.colorScheme, .dark)
        .sheet(item: $model.editing) { draft in
            Editor(action: draft, available: actions) { result in
                if let index = actions.firstIndex(where: { $0.id == result.id }) {
                    model.prefs.actions[index] = result
                    model.focus = index
                } else {
                    model.prefs.actions.append(result)
                    model.focus = actions.count - 1
                }
            }
        }
        .alert(
            "Remove \(deleting?.name ?? "") from the wheel?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { action in
            Button("Remove", role: .destructive) {
                guard actions.count > 1 else { return }
                if model.prefs.strongID == action.id { model.prefs.strongID = nil }
                if model.prefs.doubleID == action.id { model.prefs.doubleID = nil }
                model.focus = max(0, focused - 1)
                model.prefs.removeAction(action.id)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var batterySymbol: String {
        let level = Int(model.battery.dropLast()) ?? 0
        return "battery.\(min(100,max(0,((level + 12) / 25) * 25)))"
    }

    private var list: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Actions").font(.headline)
                Spacer()
                Button {
                    model.editing = Action(name: "")
                } label: {
                    Label("Add action", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent).tint(Color(red: 0.44, green: 0.25, blue: 0.82))
            }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                            HStack(spacing: 10) {
                                Text("\(index+1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 18)
                                ActionIcon(action: action, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(action.name).fontWeight(.medium)
                                    Text(
                                        action.kind == .file && action.target.hasSuffix(".app")
                                            ? "Open app" : action.detail
                                    )
                                    .foregroundStyle(.secondary).font(.caption)
                                }.lineLimit(1)
                                Spacer()
                                Button {
                                    model.focus = index
                                    model.editing = action
                                } label: {
                                    Image(systemName: "pencil").frame(width: 25, height: 25)
                                }.buttonStyle(.borderless).help("Edit action")
                            }
                            .padding(.horizontal, 9).frame(height: 46)
                            .background(
                                index == focused ? lilac.opacity(0.2) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .contentShape(Rectangle()).onTapGesture { model.focus = index }.id(index)
                        }
                    }
                }.onChange(of: focused) { reader.scrollTo(focused) }
            }
            HStack {
                Button {
                    move(-1)
                } label: {
                    Image(systemName: "chevron.up")
                }.disabled(focused == 0).help("Move up")
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.down")
                }.disabled(focused == actions.count - 1).help("Move down")
                Button {
                    deleting = actions[focused]
                } label: {
                    Image(systemName: "trash")
                }.disabled(actions.count == 1).help("Remove from wheel")
                Spacer()
                Button("Edit action") { model.editing = actions[focused] }
            }
        }
    }

    private func move(_ step: Int) {
        let old = focused
        model.prefs.actions.swapAt(old, old + step)
        model.focus = old + step
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Wheel controls").font(.headline)
            LabeledContent("Hold to open") {
                Stepper("\(model.prefs.hold, specifier:"%g") s", value: $model.prefs.hold, in: 1...5, step: 0.5)
            }
            LabeledContent("Turn per item") {
                Stepper("\(model.prefs.step, specifier:"%.0f")°", value: $model.prefs.step, in: 10...60, step: 5)
            }
            Toggle("Reverse rotation", isOn: $model.prefs.reverse)
            Toggle("Flip the controller to cancel", isOn: $model.prefs.flipToCancel)
            Divider()
            Text("Live feedback").font(.headline)
            Toggle("Animate the tray icon", isOn: $model.prefs.controls.animate)
            Toggle("Show a small dial for direct turns", isOn: $model.prefs.controls.quickHUD)
            Text("Assign clicks and turns in Profiles.").foregroundStyle(.secondary)
            LabeledContent("Impact threshold") {
                Stepper(
                    "\(model.prefs.impactThreshold, specifier:"%.1f") g", value: $model.prefs.impactThreshold,
                    in: 0.1...4.0, step: 0.1)
            }
            Text(
                "Impact estimates motion during a click. Compare soft and sharp clicks before assigning an action. Strong clicks take priority."
            ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var device: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Bluetooth LE").font(.headline)
            LabeledContent("Firmware", value: model.firmware.isEmpty ? "Unknown" : model.firmware)
            HStack {
                Button(model.standby ? "Switch to Lab" : model.paused ? "Connect" : "Disconnect") {
                    model.togglePause()
                }
                Button("Blink LED") { model.radio.blink() }.disabled(!model.connected)
                Spacer()
                Button("Forget") {
                    model.paused = true
                    model.radio.pause(true, forget: true)
                }.disabled(model.standby)
            }
            Toggle("Blink when the wheel opens", isOn: $model.prefs.feedback)
            Picker("Rest after inactivity", selection: $model.prefs.sleepMinutes) {
                ForEach([5, 15, 30, 60], id: \.self) { Text("\($0) min") }
                Text("Never").tag(0)
            }
            Text(
                "Rest saves battery. During the first few minutes, use Reconnect to wake immediately. After that, press Triki once and wait for the connection."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Reconnect now") { model.reconnect() }
            Divider()
            Text("Permissions").font(.headline)
            HStack {
                Button("Bluetooth") { privacy("Bluetooth") }
                Button("Accessibility") { privacy("Accessibility") }
            }
            Text("Keystrokes and Play/Pause may need Accessibility.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func privacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct OptionsButton: View {
    @ObservedObject var options: AppOptions
    var body: some View {
        if options.newer {
            Button("Download update") { options.download() }
        } else {
            Text(options.updateNote.isEmpty ? "v" + options.version : options.updateNote)
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct AppPanel: View {
    @ObservedObject var model: Controller
    @ObservedObject var options: AppOptions
    @AppStorage("dailyChecks") private var dailyChecks = true
    @State private var offline = Set<String>()

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Offline dictation").font(.headline)
            Picker("Language", selection: $model.prefs.controls.language) {
                ForEach(Studio.languages, id: \.self) {
                    code in
                    Text(
                        (Locale.current.localizedString(forIdentifier: code) ?? code)
                            + (offline.contains(code) ? "" : " · unavailable")
                    ).tag(code)
                }
            }.onAppear { offline = Set(Studio.languages.filter(Studio.supported)) }
            Text(
                offline.contains(model.prefs.controls.language)
                    ? "On-device speech is available. Select an editable field first. Allow permissions when prompted."
                    : "Offline speech unavailable for this language. Choose another language or check Dictation in System Settings."
            ).foregroundStyle(.secondary)
            Divider()
            Text("Volume mode").font(.headline)
            Stepper(
                "Close after \(model.prefs.volumeTimeout ?? 4) s",
                value: Binding(get: { model.prefs.volumeTimeout ?? 4 }, set: { model.prefs.volumeTimeout = $0 }),
                in: 2...10)
            Stepper(
                "Adjust by \(model.prefs.volumeStep ?? 2)% per step",
                value: Binding(get: { model.prefs.volumeStep ?? 2 }, set: { model.prefs.volumeStep = $0 }),
                in: 1...5)
            Text(
                "The dot moves at the same speed as on the wheel. The step controls how often the sound level changes. Click to finish."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Toggle("Open at login", isOn: Binding(get: { options.login }, set: { options.setLogin($0) }))
            if !options.loginNote.isEmpty {
                Button(options.loginNote) { SMAppService.openSystemSettingsLoginItems() }
            }
            Toggle("Check GitHub daily for updates", isOn: $dailyChecks)
            Button("Check for updates") { options.check() }
            Link(
                "Releases and installation guide",
                destination: URL(string: "https://github.com/DenysIvko/triki-dial#install")!)
        }.onAppear { options.refresh() }
    }
}
