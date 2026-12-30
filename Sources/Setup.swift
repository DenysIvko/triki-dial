import SwiftUI

struct SetupGuide: View {
    @ObservedObject var model: Controller
    let practice: Practice

    private var actions: [Action] { model.prefs.actions }
    private var done: Bool { practice.stage == .selected }
    private var hold: String { String(format: "%g", model.prefs.hold) }
    private var first: Bool { model.status == "Bluetooth not started" }
    private var denied: Bool { model.status == "Allow Bluetooth in System Settings" }

    private var guidance: String {
        guard model.connected else { return "Wheel preview" }
        if model.setupPaused && !done { return "Practice paused" }
        if practice.release || practice.needsRelease { return "Release now" }
        if practice.holding { return "Keep holding" }
        switch practice.stage {
        case .opened: return actions.count == 1 ? "Click to select" : "Turn to choose"
        case .turned: return "Click to select"
        case .selected: return "Selection received"
        default: return "Hold for \(hold) s"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Label("Triki Dial", systemImage: "dial.high.fill")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Spacer()
                Wheel(actions: actions, index: practice.index, fraction: practice.fraction, guidance: guidance)
                    .scaleEffect(0.85).frame(width: 396, height: 396)
                    .allowsHitTesting(false).accessibilityElement(children: .ignore)
                    .accessibilityLabel("Practice wheel")
                    .accessibilityValue("\(actions[practice.index].name). \(guidance)")
                Spacer()
                Label("Actions and shortcuts are paused during setup", systemImage: "shield.checkered")
                    .font(.body.weight(.medium))
            }
            .padding(24).frame(width: 448).background(ControllerBackdrop())
            VStack(alignment: .leading, spacing: 18) {
                Text(!model.connected ? "1 of 3   /   Connect" : done ? "3 of 3   /   Finish" : "2 of 3   /   Practice")
                    .font(.headline).foregroundStyle(lilac)
                Text(!model.connected ? "Set up your Triki" : done ? "You made a selection" : "Try the wheel")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Label(model.connected ? "Connected · Motion received" : model.status,
                      systemImage: model.connected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                    .font(.headline).foregroundStyle(lilac)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(lilac.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                if !model.connected { connect }
                else if done { finish }
                else { tryWheel }
                Spacer(minLength: 0)
                Divider()
                HStack {
                    if done {
                        Button("Practice again") { model.beginSetup() }
                        Spacer()
                        Button("Finish setup") { model.endSetup() }
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.44, green: 0.25, blue: 0.82))
                            .keyboardShortcut(.defaultAction)
                    } else {
                        Button("Skip to Wheel") { model.endSetup() }.keyboardShortcut(.cancelAction)
                        Spacer()
                        if !model.connected {
                            Button(first ? "Connect" : "Retry connection") { model.reconnect() }
                                .buttonStyle(.borderedProminent).tint(Color(red: 0.44, green: 0.25, blue: 0.82))
                                .keyboardShortcut(.defaultAction)
                        } else {
                            Button("Start over") { model.beginSetup() }
                        }
                    }
                }.controlSize(.large)
                Text(model.connected ? "Return anytime via Setup guide in the editor." : "No controller? Skip now. Reopen via Setup guide.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .font(.system(size: 15)).lineSpacing(3)
            .padding(28).frame(width: 402)
        }
    }

    private func tip(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).fontWeight(.semibold)
            Text(text).foregroundStyle(.white.opacity(0.8))
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var connect: some View {
        if denied {
            tip("Allow Bluetooth for Triki Dial", "Go to System Settings → Privacy & Security → Bluetooth. Turn on Triki Dial, then return here and retry.")
            Button("Open Bluetooth privacy") { privacy("Bluetooth") }
        } else if model.status == "Turn on Bluetooth" {
            tip("Bluetooth is off", "Open System Settings → Bluetooth. Turn Bluetooth on, then come back and retry.")
        } else if model.status == "Bluetooth LE unavailable" {
            tip("Bluetooth Low Energy is required", "Check that your Mac supports Bluetooth LE. You can still set up wheel actions without a controller.")
        } else {
            if first {
                tip("Turn a Żabka Triki into a shortcut wheel", "Adjust volume, open apps and run shortcuts with your controller.")
                tip("Turn on Bluetooth and choose Connect", "Allow Bluetooth when asked. Only keystrokes and Play/Pause may need Accessibility. Practice works without it.")
            } else if model.status == "Waiting for motion data" {
                tip("Bluetooth link open", "Waiting for your controller to send motion data. If it stays here, retry the connection.")
            } else if model.status.hasPrefix("Connecting") || model.status == "Reading controller" {
                tip("Triki found", "Keep it nearby. Practice starts once the controller sends motion data.")
            } else if model.status == "Waiting for your Triki" {
                tip("Looking for your saved controller", "Switching controllers? Skip to Wheel, then choose Device → Forget → Reconnect now.")
            } else if model.status.hasPrefix("Resting") || model.status == "Disconnected" {
                tip("Resume practice", "Choose Retry connection to restart the search.")
            } else if model.status.hasPrefix("Starting") || model.status == "Looking for Triki" {
                tip("Looking nearby", "Practice starts when a Triki sends motion data. If nothing happens, retry the connection.")
            } else {
                tip("Connection interrupted", "Triki Dial will search again automatically. Check that Bluetooth is on and retry if needed.")
            }
            tip("Wake your controller", "Keep Triki nearby. Close Żappka and other apps using it. Press the center once. No manual pairing needed.")
        }
    }

    @ViewBuilder private var tryWheel: some View {
        if model.setupPaused {
            tip("Practice paused", "Return to this window to start again.")
        } else {
            tip(guidance, instruction)
            tip("How to cancel", "With the wheel open, hold again for 1 second or wait 18 seconds without moving. Then try again.")
            tip("Practice is safe", "Only the physical controller moves this wheel. A short click tests a selection without running it.")
        }
    }

    private var instruction: String {
        if practice.needsRelease { return "Release the center, then press and hold again for \(hold) s." }
        if practice.release { return "The wheel is open. Let go of the center button and keep Triki flat." }
        if practice.holding { return "Button press received. Keep holding until the wheel opens, then release." }
        switch practice.stage {
        case .opened where actions.count == 1: return "Your wheel has one action. Press the center briefly and release to select it."
        case .opened: return "Keep Triki flat and turn until a different action lights up. Then click the center briefly."
        case .turned: return "You moved the highlight. Stop turning, press the center briefly and release."
        case .missed: return "You clicked before turning. Hold the center again, release, then turn Triki flat to move the highlight."
        case .cancelled: return "Wheel closed. Hold the center again, release and turn Triki flat to try again."
        default: return "Press and hold the center until the wheel opens. Release, keep Triki flat and turn to choose an action."
        }
    }

    @ViewBuilder private var finish: some View {
        Text("Selected \(actions[practice.index].name) in practice. No action ran.")
            .fontWeight(.semibold).lineLimit(3)
        if let volume = actions.first(where: { $0.kind == .volume }) {
            tip("Try it for real after Finish", "Hold for \(hold) s, release and select \(String(volume.name.prefix(32))). Turn to change volume, then click to exit.")
        } else {
            tip("Use your wheel after Finish", "Hold for \(hold) s, release, turn and click to run the highlighted action. For keystrokes, switch to the target app first.")
        }
        tip("Make it yours", "Choose Wheel → Add action or Edit action. Close the window to keep Triki running. Return via Triki → Edit wheel in the menu bar.")
    }
}
