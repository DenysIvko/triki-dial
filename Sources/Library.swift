import SwiftUI
import UniformTypeIdentifiers

struct SignalStrip: View {
    @ObservedObject var signals: Signals
    let live: Bool
    let enabled: Bool
    var body: some View {
        HStack(spacing: 12) {
            if let icon = signals.preview {
                Image(nsImage: icon)
            } else {
                Image(systemName: live ? "dial.medium.fill" : "exclamationmark.triangle.fill").foregroundStyle(
                    live ? Color.cyan : Color.yellow)
            }
            Text("TRAY").font(.caption.bold()).tracking(1.6).foregroundStyle(.secondary)
            Text(!enabled ? "Animation off" : live ? signals.label : "Waiting for a signal").font(
                .callout.weight(.medium))
            Spacer()
            ForEach([Pulse.single, .double, .turn(1), .voice], id: \.name) { pulse in
                Image(nsImage: Signals.icon(pulse, phase: 0.2)).help(pulse.name)
            }
        }.padding(.horizontal, 13).frame(height: 40).background(.white.opacity(0.055), in: Capsule()).padding(
            .bottom, 9)
    }
}

struct ProfileView: View {
    @ObservedObject var model: Controller
    @State private var notice = ""
    private var profile: Profile { model.profile }
    private var activeID: String { model.selectedProfile }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Profile", selection: $model.selectedProfile) {
                    Text("Everywhere").tag("")
                    ForEach(model.prefs.controls.apps) { app in Text(app.name).tag(app.id) }
                }.labelsHidden().font(.headline)
                Button("Add app…") { newApp() }
                if !activeID.isEmpty {
                    Button {
                        let old = activeID
                        model.selectedProfile = ""
                        model.prefs.controls.apps.removeAll { $0.id == old }
                    } label: {
                        Image(systemName: "minus.circle")
                    }.help("Remove profile")
                }
                Menu {
                    Button("Export profile…") { transfer(false) }
                    Button("Import profile…") { transfer(true) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }.fixedSize()
            }
            if activeID.isEmpty {
                Text("Default controls for apps without a profile.").foregroundStyle(.secondary)
            } else {
                Toggle("Switch automatically in " + profile.name, isOn: $model.profile.enabled).lineLimit(1)
            }
            VStack(spacing: 1) {
                row("Turn", "arrow.triangle.2.circlepath", $model.profile.turn, true)
                row("Press + turn", "hand.draw", $model.profile.pressed, true)
                row("Click", "hand.tap", $model.profile.tap)
                row("Double click", "2.circle", $model.profile.twice)
                row("Strong click", "bolt.fill", $model.profile.strong)
            }.padding(.horizontal, 13).padding(.vertical, 4).background(
                .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            Toggle("Click, then hold to dictate · release to insert", isOn: $model.profile.talk)
            HStack {
                Label("Menu", systemImage: "circle.grid.3x3.circle")
                Spacer()
                Menu(profile.wheel.isEmpty ? "All actions" : "\(profile.wheel.count) selected") {
                    Button("Use all actions") { model.profile.wheel = [] }
                    Divider()
                    ForEach(model.prefs.actions) { a in
                        Toggle(
                            a.name,
                            isOn: Binding(
                                get: { model.profile.wheel.contains(a.id) },
                                set: { on in
                                    if on {
                                        model.profile.wheel.append(a.id)
                                    } else {
                                        model.profile.wheel.removeAll { $0 == a.id }
                                    }
                                }))
                    }
                }.frame(width: 196)
            }
            if let assigned = model.prefs.action(profile.turn), let keys = assigned.keys {
                Text(
                    "↶  \(keys.left?.display ?? "")       ↷  \(keys.right?.display ?? "")       Click  \(keys.tap?.display ?? "Off")"
                )
                .font(.system(.body, design: .rounded).bold()).foregroundStyle(lilac)
            }
            Text(
                notice.isEmpty
                    ? "Use Gallery to map a complete set of controls to this profile. Turn while pressing before the menu opens."
                    : notice
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.onChange(of: activeID) { notice = "" }
    }
    private func row(_ name: String, _ symbol: String, _ binding: Binding<UUID?>, _ rotary: Bool = false)
        -> some View
    {
        HStack {
            Image(systemName: symbol).foregroundStyle(lilac).frame(width: 26)
            Text(name)
            Spacer()
            Picker(name, selection: binding) {
                Text("Off").tag(UUID?.none)
                ForEach(model.prefs.actions.filter { !rotary || $0.kind.rotary }) { a in
                    Text(a.kind == .dial && !rotary ? a.name + " · button" : a.name).tag(Optional(a.id))
                }
            }.labelsHidden().frame(width: 198)
        }.frame(height: 41)
    }
    private func newApp() {
        model.choosing = true
        defer { model.choosing = false }
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.applicationBundle]
        guard open.runModal() == .OK, let url = open.url, let id = Bundle(url: url)?.bundleIdentifier else {
            return
        }
        if !model.prefs.controls.apps.contains(where: { $0.id == id }) {
            var profile = model.prefs.controls.base
            profile.id = id
            profile.name = url.deletingPathExtension().lastPathComponent
            model.prefs.controls.apps.append(profile)
        }
        model.selectedProfile = id
    }
    private func transfer(_ importing: Bool) {
        model.choosing = true
        defer { model.choosing = false }
        do {
            if importing {
                let open = NSOpenPanel()
                open.allowedContentTypes = [.json]
                guard open.runModal() == .OK, let url = open.url else { return }
                let pack = try ProfilePack.read(url)
                let alert = NSAlert()
                alert.messageText = "Import controls into " + profile.name + "?"
                alert.informativeText =
                    "Only import trusted profiles. These shortcuts can type into your active app. Current gesture bindings will be replaced.\n\n"
                    + pack.summary
                alert.addButton(withTitle: "Cancel")
                alert.addButton(withTitle: "Import")
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                var prefs = model.prefs
                let received = pack.apply(to: &prefs, destination: profile)
                model.prefs = prefs
                model.profile = received
                notice = "Imported controls for " + profile.name
            } else {
                let pack = try ProfilePack(profile, model.prefs)
                let save = NSSavePanel()
                save.nameFieldStringValue = profile.name + ".triki.json"
                save.allowedContentTypes = [.json]
                guard save.runModal() == .OK, let url = save.url else { return }
                try JSONEncoder().encode(pack).write(to: url, options: .atomic)
                notice = "Exported profile to " + url.lastPathComponent
            }
        } catch { notice = "Check the profile. Only built-in actions and custom dials can be shared." }
    }
}

struct GalleryView: View {
    @ObservedObject var model: Controller
    @Binding var tab: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Apply to").foregroundStyle(.secondary)
                Text(model.profile.name).fontWeight(.semibold).lineLimit(1)
                Spacer()
                Button("New dial") { model.editing = Action(name: "", kind: .dial, keys: DialKeys()) }
                Button("Sequence") { model.editing = Action(name: "", kind: .scene, sequence: []) }
            }
            Text("Pick a preset to map turn, click and double click. Press + turn keeps its current assignment.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                    ForEach(Gallery.presets.indices, id: \.self) { i in
                        let item = Gallery.presets[i]
                        Button {
                            use(item.0)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Image(
                                        systemName: [
                                            "rectangle.on.rectangle", "play.rectangle", "magnifyingglass",
                                            "rectangle.on.rectangle.angled", "arrow.uturn.left", "paintbrush",
                                            "folder", "film", "book", "rectangle.3.group", "speedometer", "video",
                                            "camera.viewfinder", "sparkle.magnifyingglass",
                                        ][i]
                                    )
                                    .foregroundStyle(i % 3 == 0 ? Color.cyan : i % 3 == 1 ? lilac : Color.orange)
                                    .frame(width: 24)
                                    Text(item.1).font(.headline)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                                }
                                Text(item.2).foregroundStyle(.secondary).font(.callout).lineLimit(2).frame(
                                    maxWidth: .infinity, alignment: .leading)
                            }.padding(12).frame(height: 78).background(
                                .white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.plain)
                    }
                }.padding(.trailing, 4)
            }
        }
    }
    private func use(_ source: Action) {
        var a = source
        if let match = model.prefs.actions.first(where: {
            $0.kind == a.kind && $0.keys == a.keys && $0.chord == a.chord
        }) {
            a = match
        } else {
            a.id = UUID()
            model.prefs.actions.append(a)
        }
        var p = model.profile
        if let keys = a.keys {
            if source.name == "Meet" {
                if !model.prefs.actions.contains(where: { $0.kind == .volume }) {
                    model.prefs.actions.append(Action(name: "Volume", kind: .volume))
                }
                p.turn = model.prefs.actions.first(where: { $0.kind == .volume })?.id
            } else {
                p.turn = a.id
            }
            p.tap = keys.tap == nil ? nil : a.id
            p.twice = keys.twice == nil ? nil : a.id
        } else {
            p.tap = a.id
        }
        model.profile = p
        model.focus = model.prefs.actions.firstIndex(where: { $0.id == a.id }) ?? 0
        tab = 4
    }
}
