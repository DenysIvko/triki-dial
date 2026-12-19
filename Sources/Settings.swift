import AppKit
import ServiceManagement
import SwiftUI

struct Editor: View {
    @State var action: Action
    let save: (Action) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var shortcuts: [Shortcut] = []
    @State private var loading = false
    @State private var failed = false
    @State private var filter = ""

    private let icons = [
        "sparkles", "bolt.fill", "cpu", "terminal.fill", "message.fill", "music.note",
        "camera.fill", "house.fill", "lightbulb.fill", "moon.fill", "timer", "globe",
        "star.fill", "headphones", "paperplane.fill", "book.fill", "heart.fill", "gearshape.fill",
    ]
    private var filtered: [Shortcut] {
        shortcuts.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
    }
    private func refresh() {
        guard action.kind == .shortcut, !loading else { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let entries = try? Shortcut.list()
            DispatchQueue.main.async {
                loading = false
                failed = entries == nil
                shortcuts = entries ?? []
                if let matching = shortcuts.first(where: { $0.id == action.shortcutID }) {
                    action.choose(matching)
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ActionIcon(action: action, size: 46).foregroundStyle(lilac)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Wheel action").font(.title2.bold())
                    Text(action.name.isEmpty ? "Choose an action" : action.name).lineLimit(1).foregroundStyle(
                        lilac)
                }
                Spacer()
                Picker("Action", selection: $action.kind) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.rawValue) }
                }.labelsHidden().frame(width: 170)
                    .onChange(of: action.kind) {
                        action.name = action.kind == .shortcut ? "" : action.kind.rawValue
                        action.shortcutID = nil
                        action.target = ""
                        action.symbol = nil
                        filter = ""
                        refresh()
                    }
            }
            if action.kind == .shortcut {
                HStack {
                    TextField("Search Apple Shortcuts", text: $filter).textFieldStyle(.roundedBorder)
                    Button {
                        refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(loading).help("Reload shortcuts")
                    Button("Open Shortcuts") {
                        if let url = NSWorkspace.shared.urlForApplication(
                            withBundleIdentifier: "com.apple.shortcuts")
                        {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if filtered.isEmpty {
                            Text(
                                loading
                                    ? "Loading…"
                                    : failed
                                        ? "Cannot load Shortcuts. Open it and retry."
                                        : shortcuts.isEmpty
                                            ? "Create a shortcut, then reload." : "No matching shortcuts"
                            )
                            .foregroundStyle(.secondary).padding()
                        }
                        ForEach(filtered) { item in
                            let on = item.id == action.shortcutID
                            Button {
                                action.choose(item)
                            } label: {
                                HStack {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(on ? lilac : .secondary)
                                    Text(item.name).lineLimit(1)
                                    Spacer()
                                    if shortcuts.contains(where: { $0.name == item.name && $0.id != item.id }) {
                                        Text(item.id.uuidString.prefix(6)).font(.caption.monospaced())
                                    }
                                }.padding(.horizontal, 10).frame(height: 32)
                                    .background(
                                        on ? lilac.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(5)
                }.frame(height: 150).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                if !loading && action.shortcutID != nil
                    && !shortcuts.contains(where: { $0.id == action.shortcutID })
                {
                    Text("Shortcut unavailable. Choose a replacement.").foregroundStyle(.orange)
                }
            }
            LabeledContent("Wheel label") {
                TextField("Display name", text: $action.name).textFieldStyle(.roundedBorder).frame(width: 295)
            }
            HStack {
                Text("Icon").font(.headline)
                Spacer()
                Button("Automatic") { action.symbol = nil }.disabled(action.symbol == nil)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 9), spacing: 7) {
                ForEach(icons, id: \.self) { sym in
                    Button {
                        action.symbol = sym
                    } label: {
                        Image(systemName: sym).font(.system(size: 17, weight: .medium))
                            .frame(width: 39, height: 34)
                            .foregroundStyle(action.symbol == sym ? ink : .white)
                            .background(
                                action.symbol == sym ? lilac : .white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain).help(sym)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save action") {
                    action.name = action.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    save(action)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!action.valid)
            }
        }
        .padding(24).frame(width: 494)
        .background(ink).tint(lilac).environment(\.colorScheme, .dark)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }
}

struct TrayReadout: View {
    @ObservedObject var signals: Signals
    var live: Bool
    var body: some View {
        if live, let image = signals.preview {
            Image(nsImage: image).help(signals.label).accessibilityLabel(signals.label)
        }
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
    @State var tab = 0
    @State private var clearing = false
    private var actions: [Action] { model.prefs.actions }
    private var focused: Int { min(model.focus, actions.count - 1) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Circle().fill(model.connected ? lilac : .orange).frame(width: 9, height: 9)
                    Text(model.status).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    TrayReadout(signals: model.signals, live: model.connected)
                    if !model.battery.isEmpty {
                        Label("≈" + model.battery, systemImage: batterySymbol).monospacedDigit()
                            .help("Estimate reported by Triki on connection. Values can change under load.")
                    }
                }.frame(height: 24)
                Spacer()
                Wheel(actions: actions, index: focused, compact: true) { i in
                    model.focus = i
                    tab = 0
                    model.editing = actions[i]
                }
                .scaleEffect(0.845).frame(width: 396, height: 396)
                Spacer()
                Text(
                    model.connected
                        ? model.recent
                        : model.paused
                            ? "Connect to use your controller"
                            : model.status.hasPrefix("Resting")
                                ? "Press after sleep or choose Reconnect now"
                                : "Press the center of Triki once to wake it"
                )
                .font(.system(size: 14, weight: .medium)).lineLimit(1)
                .foregroundStyle(model.connected ? lilac : .white).padding(.bottom, 14)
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
                    Text("For Żabka Triki").font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    OptionsButton(options: model.options)
                }
                Picker("Settings", selection: $tab) {
                    Text("Wheel").tag(0)
                    Text("Gestures").tag(1)
                    Text("Device").tag(2)
                    Text("App").tag(3)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: .infinity, alignment: .leading)
                if tab == 0 { list }
                if tab == 1 { gestures }
                if tab == 2 { device }
                if tab == 3 { AppPanel(model: model, options: model.options) }
                Spacer(minLength: 0)
                Divider()
                Text(
                    "Hold for \(model.prefs.hold, specifier:"%g") s, release, then turn and click.\nHold for 1 s with the wheel open to cancel."
                ).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }.padding(24).frame(width: 458)
        }
        .frame(width: 906, height: 656)
        .background(Color(red: 0.125, green: 0.118, blue: 0.15))
        .tint(lilac)
        .environment(\.colorScheme, .dark)
        .sheet(item: $model.editing) { draft in
            Editor(action: draft) { result in
                if let index = actions.firstIndex(where: { $0.id == result.id }) {
                    model.prefs.actions[index] = result
                    model.focus = index
                }
            }
        }
    }

    private var batterySymbol: String {
        let level = Int(model.battery.dropLast()) ?? 0
        return "battery.\(min(100,max(0,((level + 12) / 25) * 25)))"
    }

    private var list: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Wheel actions").font(.headline)
                Spacer()
                Text("Click a slot to edit").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                Button {
                    model.focus = index
                    model.editing = action
                } label: {
                    HStack(spacing: 10) {
                        Text("\(index+1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 15)
                        ActionIcon(action: action, size: 29).foregroundStyle(lilac)
                        Text(action.name).fontWeight(.medium).lineLimit(1)
                        Spacer()
                        if action.kind == .shortcut {
                            Text(action.unassigned ? "Choose shortcut" : "Apple Shortcut")
                                .font(.caption).foregroundStyle(lilac)
                        }
                        Image(systemName: "pencil").foregroundStyle(.secondary)
                    }.padding(.horizontal, 12).frame(height: 39)
                        .background(
                            index == focused ? lilac.opacity(0.18) : .white.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack {
                Button {
                    move(-1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(focused == 0).help("Move up")
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(focused == actions.count - 1).help("Move down")
                Text("Move \(actions[focused].name)").lineLimit(1).foregroundStyle(.secondary)
                Spacer()
                if !actions[focused].unassigned {
                    Button("Clear slot") { clearing = true }
                        .confirmationDialog("Clear this slot and its click bindings?", isPresented: $clearing) {
                            Button("Clear slot", role: .destructive) { clear(focused) }
                        }
                }
            }
        }
    }

    private func clear(_ index: Int) {
        var p = model.prefs
        let id = p.actions[index].id
        p.actions[index] = Action(id: id, name: "Shortcut \(index+1)", kind: .shortcut)
        p.clicks = p.clicks.map { $0 == id ? nil : $0 }
        model.prefs = p
    }

    private func move(_ step: Int) {
        let old = focused
        model.prefs.actions.swapAt(old, old + step)
        model.focus = old + step
    }

    private func bindingPicker(_ label: String, _ selection: Binding<UUID?>) -> some View {
        Picker(label, selection: selection) {
            Text("Off").tag(UUID?.none)
            ForEach(actions.filter(\.valid)) { action in Text(action.name).tag(Optional(action.id)) }
        }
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
            Text("When the wheel is closed").font(.headline)
            ForEach(0..<4, id: \.self) { i in
                bindingPicker(Preferences.clickNames[i], $model.prefs.clicks[i])
            }
            Toggle("Animate the tray icon", isOn: $model.prefs.animate)
            Text(
                "Each click lights up immediately. The action runs after a short pause or on the fourth click. Turning alone never changes volume or brightness."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var device: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Bluetooth LE").font(.headline)
            LabeledContent("Firmware", value: model.firmware.isEmpty ? "Unknown" : model.firmware)
            HStack {
                Button(model.paused ? "Connect" : "Disconnect") { model.togglePause() }
                Button("Blink LED") { model.radio.blink() }.disabled(!model.connected)
                Spacer()
                Button("Forget") {
                    model.paused = true
                    model.radio.pause(true, forget: true)
                }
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
            Text(
                model.authorized
                    ? "Accessibility enabled" : "Allow Triki Dial in Accessibility to control playback."
            ).font(.callout).foregroundStyle(.secondary)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Volume and brightness").font(.headline)
            Stepper(
                "Close after \(model.prefs.volumeTimeout) s",
                value: Binding(get: { model.prefs.volumeTimeout }, set: { model.prefs.volumeTimeout = $0 }),
                in: 2...10)
            Stepper(
                "Adjust by \(model.prefs.volumeStep)% per step",
                value: Binding(get: { model.prefs.volumeStep }, set: { model.prefs.volumeStep = $0 }),
                in: 1...5)
            Text(
                "The dot moves at the same speed as on the wheel. The step controls how often the level changes. Click to finish."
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
