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
        precondition(model.prefs.actions[6].target == "/System/Applications/Calculator.app")
        model.prefs = Preferences()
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
