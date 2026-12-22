import AppKit

// Opt-in integration test. Exercise the same view model as the physical cap,
// drive it with simulated events without sending keys or adjusting system levels.
@main
struct Launch {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = Controller()
        model.prefs = Preferences()
        let rows = try! Shortcut.list()
        print("Read \(rows.count) Shortcuts")
        let before = Media.output()?.initial
        for offset in [-1, 1, 4] {
            model.handle(.open)
            model.handle(.move(offset))
            precondition(model.hud.state.index == (offset + 8) % 8)
            model.handle(.cancel)
        }
        model.handle(.open)
        model.handle(.move(5))
        model.handle(.select)
        precondition(model.editing?.unassigned == true)
        model.editing = nil
        for i in 1...4 {
            model.signals.send(.clicks(i))
            precondition(model.signals.preview?.size.width == 20)
        }
        model.signals.stop()
        precondition(model.signals.preview == nil)
        for bright in [false, true] {
            guard let output = LevelOutput.open(brightness: bright) else { continue }
            model.handle(.open)
            if bright { model.handle(.move(2)) }
            model.handle(.select)
            guard case .level(_, let position, let isBright) = model.hud.state.display else {
                fatalError("Missing dial")
            }
            precondition(isBright == bright && abs(Double(output.initial) - position) < 0.01)
            print("Checked \(isBright ? "brightness" : "volume") at \(Int((position*100).rounded()))%")
            model.handle(.select)
        }
        precondition(Media.output()?.initial == before)
        print("Wraparound, empty slot setup, tray and unchanged volume passed")
    }
}
