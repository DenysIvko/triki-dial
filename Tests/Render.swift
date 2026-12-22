import AppKit
import SwiftUI

@main
struct Render {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = Controller()
        model.prefs = Preferences.laboratory()
        model.connected = true
        model.status = "Triki"
        model.battery = "35%"
        model.meter.hz = 52
        let view = SettingsView(model: model)
        let wheel = Wheel(actions: model.prefs.actions, index: 0)
        try save(view, "settings")
        try save(SettingsView(model: model, tab: 5), "gallery")
        try save(SettingsView(model: model, tab: 0), "actions")
        try save(Editor(action: Gallery.tabs, save: { _ in }), "custom")
        model.hud.state.display = .minutes(25)
        try save(Overlay(state: model.hud.state), "focus")
        let examples = [
            "Review API changes", "Design music controls", "New onboarding", "Build packages", "Explain shortcut",
            "Write project notes", "Explore camera", "Translate guide",
        ]
        let rows: [Choice] = examples.enumerated().map { i, title in
            .agent(
                SessionRow(
                    source: i % 2 == 0 ? "codex" : "claude", title: title,
                    project: ["Dashboard", "Triki", "Kivdra", "Desktop", "Actions", "Notes", "Photo", "Travel"][i],
                    id: UUID().uuidString, sessionId: nil, running: i < 2, unread: i == 2,
                    status: i == 3 ? "failed" : "completed", activityAt: 100))
        }
        try save(Orbit(rows: rows, index: 1, fraction: 0.1), "agents")
        model.connected = false
        model.standby = true
        model.status = "Stable version is running"
        try save(view, "standby")
        model.connected = true
        model.standby = false
        model.status = "Triki"
        try save(SettingsView(model: model, tab: 1), "gestures")
        try save(SettingsView(model: model, tab: 2), "device")
        try save(
            Editor(action: Action(name: "New tab", kind: .key), save: { _ in }).background(
                Color(nsColor: .windowBackgroundColor)), "editor")
        try save(wheel, "wheel")
        try save(SettingsView(model: model, tab: 3), "app")
        for value in [0, 1, 25, 50, 75, 99, 100] {
            try save(VolumeDial(value: value, position: Double(value) / 100), "volume-\(value)")
        }
        model.hud.state.display = .volume(42, position: 0.42)
        try save(Overlay(state: model.hud.state), "volume")
        var many = model.prefs.actions
        many.append(Action(name: "New window", kind: .key))
        many.append(Action(name: "Research", kind: .shortcut))
        try save(Wheel(actions: many, index: 1), "eight")
    }

    @MainActor static func save<V: View>(_ view: V, _ name: String) throws {
        let host = NSHostingView(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless],
            backing: .buffered, defer: false)
        win.contentView = host
        win.display()
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/\(name).png"))
    }
}
