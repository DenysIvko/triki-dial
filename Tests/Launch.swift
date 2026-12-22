import AppKit

// Opt-in integration test. Exercise the same view model as the physical cap,
// drive it with simulated events and verify that Calculator actually launches.
@main
struct Launch {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = Controller()
        let bundleID = "com.apple.calculator"
        let alreadyOpen = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        let previous = NSWorkspace.shared.frontmostApplication
        model.prefs = Preferences()
        var frames = 0
        model.signals.render = { image, label in
            if let image {
                precondition(image.size == NSSize(width: 20, height: 20))
                frames += 1
            } else {
                precondition(label == "Ready")
            }
        }
        for (command, pulse) in [
            (Gesture.singleClick, Pulse.single), (.doubleClick, .double), (.strongClick, .strong),
            (.direct(0.5, pressed: false), .turn(1)), (.direct(-0.5, pressed: false), .turn(-1)),
        ] {
            model.handle(command)
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            precondition(model.signals.label == pulse.name)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        precondition(model.signals.preview == nil && model.signals.label == "Ready" && frames >= 5)
        let idle = frames
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(idle == frames)
        model.prefs.controls.animate = false
        model.handle(.singleClick)
        precondition(model.signals.preview == nil)
        print("Tray clicks, direction, idle and animation toggle passed")
        model.prefs = Preferences.laboratory()
        model.handle(.open)
        model.handle(.move(3))
        model.handle(.select)
        guard case .minutes(25) = model.hud.state.display else { fatalError("Focus dial") }
        model.handle(.move(1))
        model.handle(.select)
        precondition(model.remaining == "30:00")
        model.stopFocus()
        model.handle(.open)
        model.handle(.move(4))
        model.handle(.select)
        guard case .rotary = model.hud.state.display else { fatalError("Custom dial") }
        model.handle(.open)
        model.handle(.cancel)
        if CommandLine.arguments.contains("--local-sessions") {
            model.handle(.open)
            model.handle(.move(2))
            model.handle(.select)
            let until = Date().addingTimeInterval(4)
            repeat {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                if case .choices = model.hud.state.display { break }
            } while Date() < until
            guard case .choices(let choices) = model.hud.state.display, !choices.isEmpty else {
                fatalError("Local session feed")
            }
            model.handle(.move(-1))
            precondition(model.hud.state.index == choices.count - 1)
            model.handle(.cancel)
            print("Local Agent Sessions picker and wraparound passed for \(choices.count) sessions")
        }
        model.prefs = Preferences()
        precondition(model.prefs.actions[6].target == "/System/Applications/Calculator.app")
        for offset in [-1, 1, 4] {
            model.handle(.open)
            model.handle(.move(offset))
            precondition(model.hud.state.index == (offset + 8) % 8)
            model.handle(.cancel)
        }
        if !alreadyOpen {
            precondition(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty)
        }
        print("Navigation and wraparound passed")
        model.handle(.open)
        model.handle(.move(-2))
        model.handle(.select)
        let end = Date().addingTimeInterval(6)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.10))
            if let calculator = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
                calculator.isFinishedLaunching
            {
                print("Verified Calculator is running, pid", calculator.processIdentifier)
                if !alreadyOpen { _ = calculator.terminate() }
                previous?.activate()
                return
            }
        } while Date() < end
        fatalError("Calculator did not launch")
    }
}
