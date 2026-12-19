import AppKit
import ServiceManagement
import SwiftUI

struct Editor: View {
    @State var action: Action
    let save: (Action) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var monitor: Any?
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
    }

    private func record() {
        if monitor != nil {
            stopListening()
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            defer { stopListening() }
            if event.keyCode != 53, let chord = KeyChord(event) {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Akcja na kole").font(.title2.bold()).foregroundStyle(lilac)
            Picker("Typ", selection: $action.kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.menu)
            .onChange(of: action.kind) {
                stopListening()
                if action.name.isEmpty || [Kind.volume.title, Kind.play.title].contains(action.name) {
                    action.name = [.volume, .play].contains(action.kind) ? action.kind.title : ""
                }
                action.target = ""
                action.chord = nil
            }
            TextField("Nazwa na kole", text: $action.name).textFieldStyle(.roundedBorder)
            Group {
                switch action.kind {
                case .volume, .play:
                    Label(action.detail, systemImage: action.kind.icon)
                case .file:
                    HStack {
                        Button("Wybierz...") { pickFile() }
                        Text(action.target.isEmpty ? "Wybierz aplikację, dokument lub folder" : action.target)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                case .web:
                    TextField("https://example.com", text: $action.target).textFieldStyle(.roundedBorder)
                case .key:
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Button(monitor == nil ? "Nagraj skrót" : "Naciśnij klawisze, Esc kończy") { record() }
                            Text(action.chord?.display ?? "").font(.title3.bold())
                        }
                        Text(
                            "Skrót trafia do aktywnej aplikacji. Jeśli pojawi się monit, zezwól na dostęp w sekcji Prywatność i ochrona > Dostępność."
                        ).foregroundStyle(.secondary)
                    }
                case .shortcut:
                    VStack(alignment: .leading) {
                        HStack {
                            TextField("Dokładna nazwa skrótu", text: $action.target).textFieldStyle(.roundedBorder)
                            Menu("Wybierz") {
                                ForEach(shortcuts, id: \.self) { name in
                                    Button(name) {
                                        action.target = name
                                        if action.name.isEmpty { action.name = name }
                                    }
                                }
                            }.fixedSize().disabled(shortcuts.isEmpty)
                        }
                        Text("Utwórz zadanie w aplikacji Skróty na Macu.").foregroundStyle(.secondary)
                    }.onAppear { loadShortcuts() }
                }
            }.frame(minHeight: 55, alignment: .topLeading)
            HStack {
                Spacer()
                Button("Anuluj") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zapisz akcję") {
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
            measurement("DANE", "\(meter.hz) Hz")
            Divider().frame(height: 30)
            measurement("CZAS KLIKU", String(format: "%.1f s", locale: Locale(identifier: "pl_PL"), meter.held))
            Divider().frame(height: 30)
            measurement("OBRÓT", String(format: "%.0f°/s", meter.turn))
            Divider().frame(height: 30)
            measurement("WSTRZĄS", String(format: "%.2f g", locale: Locale(identifier: "pl_PL"), meter.impact))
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
    @State private var deleting: Action?
    private var actions: [Action] { model.prefs.actions }
    private var focused: Int { min(model.focus, actions.count - 1) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Circle().fill(model.connected ? lilac : .orange).frame(width: 9, height: 9)
                    Text(model.status).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if !model.battery.isEmpty {
                        Label("≈" + model.battery, systemImage: batterySymbol).monospacedDigit()
                            .help("Odczyt baterii przy połączeniu. Poziom może się zmieniać pod obciążeniem.")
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
                            ? "Połącz się z kontrolerem"
                            : model.radio.resting
                                ? "Naciśnij Triki lub wybierz „Połącz ponownie”"
                                : "Naciśnij środek Triki, aby go obudzić"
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
                    Text("Triki z Żabki").font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    OptionsButton(options: model.options)
                }
                Picker("Ustawienia", selection: $tab) {
                    Text("Koło").tag(0)
                    Text("Gesty").tag(1)
                    Text("Urządzenie").tag(2)
                    Text("Aplikacja").tag(3)
                }.labelsHidden().pickerStyle(.segmented)
                if tab == 0 { list }
                if tab == 1 { gestures }
                if tab == 2 { device }
                if tab == 3 { AppPanel(model: model, options: model.options) }
                Spacer(minLength: 0)
                Divider()
                Text(
                    "Przytrzymaj przez \(model.prefs.hold, specifier:"%g") s, puść, obróć i kliknij.\nPrzytrzymaj ponownie przez 1 s, aby anulować."
                ).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }.padding(24).frame(width: 402)
        }
        .frame(width: 850, height: 606)
        .background(Color(red: 0.125, green: 0.118, blue: 0.15))
        .tint(lilac)
        .environment(\.colorScheme, .dark)
        .sheet(item: $model.editing) { draft in
            Editor(action: draft.forEditing) { result in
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
            "Usunąć „\(deleting?.displayName ?? "")” z koła?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { action in
            Button("Usuń", role: .destructive) {
                guard actions.count > 1 else { return }
                if model.prefs.strongID == action.id { model.prefs.strongID = nil }
                if model.prefs.doubleID == action.id { model.prefs.doubleID = nil }
                model.focus = max(0, focused - 1)
                model.prefs.actions.removeAll { $0.id == action.id }
            }
            Button("Anuluj", role: .cancel) {}
        }
    }

    private var batterySymbol: String {
        let level = Int(model.battery.dropLast()) ?? 0
        return "battery.\(min(100,max(0,((level + 12) / 25) * 25)))"
    }

    private var list: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Akcje").font(.headline)
                Spacer()
                Button {
                    model.editing = Action(name: "")
                } label: {
                    Label("Dodaj akcję", systemImage: "plus")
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
                                    Text(action.displayName).fontWeight(.medium)
                                    Text(
                                        action.kind == .file && action.target.hasSuffix(".app")
                                            ? "Otwórz aplikację" : action.detail
                                    )
                                    .foregroundStyle(.secondary).font(.caption)
                                }.lineLimit(1)
                                Spacer()
                                Button {
                                    model.focus = index
                                    model.editing = action
                                } label: {
                                    Image(systemName: "pencil").frame(width: 25, height: 25)
                                }.buttonStyle(.borderless).help("Edytuj akcję")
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
                }.disabled(focused == 0).help("Przenieś w górę")
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.down")
                }.disabled(focused == actions.count - 1).help("Przenieś w dół")
                Button {
                    deleting = actions[focused]
                } label: {
                    Image(systemName: "trash")
                }.disabled(actions.count == 1).help("Usuń z koła")
                Spacer()
                Button("Edytuj akcję") { model.editing = actions[focused] }
            }
        }
    }

    private func move(_ step: Int) {
        let old = focused
        model.prefs.actions.swapAt(old, old + step)
        model.focus = old + step
    }

    private func bindingPicker(_ label: String, _ selection: Binding<UUID?>) -> some View {
        Picker(label, selection: selection) {
            Text("Wyłączone").tag(UUID?.none)
            ForEach(actions) { action in Text(action.displayName).tag(Optional(action.id)) }
        }
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Sterowanie kołem").font(.headline)
            LabeledContent("Czas przytrzymania") {
                Stepper("\(model.prefs.hold, specifier:"%g") s", value: $model.prefs.hold, in: 1...5, step: 0.5)
            }
            LabeledContent("Obrót o jedną pozycję") {
                Stepper("\(model.prefs.step, specifier:"%.0f")°", value: $model.prefs.step, in: 10...60, step: 5)
            }
            Toggle("Odwróć kierunek obrotu", isOn: $model.prefs.reverse)
            Toggle("Odwróć kontroler, aby anulować", isOn: $model.prefs.flipToCancel)
            Divider()
            Text("Gdy koło jest zamknięte").font(.headline)
            bindingPicker("Podwójne kliknięcie", $model.prefs.doubleID)
            bindingPicker("Mocne kliknięcie", $model.prefs.strongID)
            LabeledContent("Próg wstrząsu") {
                Stepper(
                    "\(model.prefs.impactThreshold, specifier:"%.1f") g", value: $model.prefs.impactThreshold,
                    in: 0.1...4.0, step: 0.1)
            }
            Text(
                "Wstrząs to ruch przy kliknięciu. Porównaj odczyty przy lekkim i mocnym kliknięciu. Mocne kliknięcie ma pierwszeństwo."
            ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var device: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Bluetooth LE").font(.headline)
            LabeledContent("Oprogramowanie", value: model.firmware.isEmpty ? "Nieznane" : model.firmware)
            HStack {
                Button(model.paused ? "Połącz" : "Rozłącz") { model.togglePause() }
                Button("Mignij diodą") { model.radio.blink() }.disabled(!model.connected)
                Spacer()
                Button("Zapomnij") {
                    model.paused = true
                    model.radio.pause(true, forget: true)
                }
            }
            Toggle("Mignięcie diody po otwarciu koła", isOn: $model.prefs.feedback)
            Picker("Uśpij po", selection: $model.prefs.sleepMinutes) {
                ForEach([5, 15, 30, 60], id: \.self) { Text("\($0) min") }
                Text("Nigdy").tag(0)
            }
            Text(
                "Po uśpieniu wybierz „Połącz ponownie”. Jeśli minęło kilka minut, najpierw naciśnij Triki."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Połącz ponownie") {
                model.paused = false
                model.radio.pause(false)
            }
            Divider()
            Text("Uprawnienia").font(.headline)
            HStack {
                Button("Bluetooth") { privacy("Bluetooth") }
                Button("Dostępność") { privacy("Accessibility") }
            }
            Text("Zezwól na obsługę skrótów i muzyki w Dostępności.").font(.callout)
                .foregroundStyle(.secondary)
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
            Button("Pobierz") { options.download() }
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
            Text("Regulacja głośności").font(.headline)
            Stepper(
                "Zamknij po \(model.prefs.volumeTimeout ?? 4) s",
                value: Binding(get: { model.prefs.volumeTimeout ?? 4 }, set: { model.prefs.volumeTimeout = $0 }),
                in: 2...10)
            Stepper(
                "Krok regulacji \(model.prefs.volumeStep ?? 2)%",
                value: Binding(get: { model.prefs.volumeStep ?? 2 }, set: { model.prefs.volumeStep = $0 }),
                in: 1...5)
            Text(
                "Wybierz „Głośność” i obracaj kontroler. Kliknij, aby zakończyć, lub poczekaj na zamknięcie koła."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Toggle("Otwieraj po zalogowaniu", isOn: Binding(get: { options.login }, set: { options.setLogin($0) }))
            if !options.loginNote.isEmpty {
                Button(options.loginNote) { SMAppService.openSystemSettingsLoginItems() }
            }
            Toggle("Codziennie sprawdzaj aktualizacje", isOn: $dailyChecks)
            Button("Sprawdź aktualizacje") { options.check() }
            Link(
                "Instrukcja instalacji",
                destination: URL(string: "https://triki.kivdra.com/#setup")!)
        }.onAppear { options.refresh() }
    }
}
