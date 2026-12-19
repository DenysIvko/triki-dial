import AppKit
import SwiftUI

@main
struct Render {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = Controller()
        model.prefs = Preferences()
        model.connected = true
        model.status = "Triki"
        model.battery = "35%"
        model.meter.hz = 52
        let view = SettingsView(model: model)
        let wheel = Wheel(actions: model.prefs.actions, index: 0)
        try save(view, "settings")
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
