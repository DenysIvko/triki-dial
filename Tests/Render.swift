import AppKit
import SwiftUI

@main
struct Render {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = Controller()
        model.prefs = Preferences()
        try checkSetup(model)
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

    // Feed example Triki frames through the actual decoder, gestures and editor.
    // This renderer never starts Bluetooth, requests permissions or loads a project token.
    @MainActor static func checkSetup(_ model: Controller) throws {
        model.beginSetup()
        try save(SettingsView(model: model), "setup-01-connect")
        model.connectionChanged("Allow Bluetooth in System Settings", false)
        try save(SettingsView(model: model), "setup-02-permission")
        model.endSetup()
        precondition(model.setup == nil && !model.connected)
        model.beginSetup()
        var frames = Frames()
        var time = ProcessInfo.processInfo.systemUptime
        func feed(_ count: Int, down: Bool = false, turn: Bool = false) {
            for _ in 0..<count {
                time += 1.0 / 52
                // Flat with +1 g on Z. A raw -429 gives a clockwise turn of ~30°/s.
                let bytes: [UInt8] = [
                    0x22, down ? 1 : 0, 0, 0, 0, 0, turn ? 0x53 : 0, turn ? 0xfe : 0, 0, 0, 0, 0, 0, 8,
                ]
                let samples = frames.decode(Data(bytes))
                precondition(samples.count == 1)
                model.receive(samples, at: time)
            }
        }
        model.connectionChanged("Reading controller", false)
        model.handle(.open)
        precondition(model.setup?.stage == .ready)
        model.connectionChanged("Triki", true)
        try save(SettingsView(model: model), "setup-03-practice")
        feed(52)
        feed(58, down: true)
        precondition(model.setup?.stage == .opened && model.setup?.release == true)
        model.connectionChanged("No data from Triki", false)
        precondition(model.setup?.stage == .ready)
        model.connectionChanged("Triki", true)
        feed(60, down: true)
        precondition(model.setup?.stage == .ready && model.setup?.needsRelease == true, "Release before trying again")
        feed(52)
        precondition(model.setup?.needsRelease == false)
        feed(58, down: true)
        feed(14)
        feed(52, turn: true)
        precondition(model.setup?.stage == .turned && model.setup?.index == 1)
        try save(SettingsView(model: model), "setup-04-click")
        feed(6, down: true)
        feed(12)
        precondition(model.setup?.stage == .selected && model.recent == "Ready")
        try save(SettingsView(model: model), "setup-05-finish")
        model.pauseSetup(true)
        model.pauseSetup(false)
        precondition(model.setup?.stage == .selected, "Preserve completion across focus changes")
        model.endSetup()
        precondition(model.setup == nil)
        print("Setup skip, replay, interrupted hold and controller practice passed")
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
