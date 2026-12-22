import AppKit

enum Pulse: Equatable {
    case press, hold, single, double, strong
    case turn(Int)
    case voice, cancel, done
    var name: String {
        switch self {
        case .press: return "Pressed"
        case .hold: return "Hold"
        case .single: return "Click"
        case .double: return "Double click"
        case .strong: return "Strong click"
        case .turn(let sign): return sign > 0 ? "Clockwise" : "Counterclockwise"
        case .voice: return "Listening"
        case .cancel: return "Cancelled"
        case .done: return "Finished"
        }
    }
}

// One timer while moving, no polling when still. Batch BLE packets into display frames.
final class Signals: ObservableObject {
    var render: ((NSImage?, String) -> Void)?
    @Published var preview: NSImage?
    @Published var label = "Ready"
    private var timer: Timer?
    private var phase = 0.0
    private var event: Pulse?
    private var start = 0.0
    private var until = 0.0
    private var reduced = false
    private var lastFrame = 0.0
    private var clock: Double { ProcessInfo.processInfo.systemUptime }

    func stop() {
        timer?.invalidate()
        timer = nil
        event = nil
        preview = nil
        label = "Ready"
        render?(nil, label)
    }
    func send(_ pulse: Pulse, delta: Double = 0) {
        let t = clock
        if pulse != event { start = t }
        phase += delta / 8
        event = pulse
        until = t + (pulse == .voice ? 62 : pulse == .press ? 1.05 : delta == 0 ? 0.65 : 0.3)
        if timer == nil {
            reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        if delta == 0 || t - lastFrame > 0.032 { tick() }
    }
    private func tick() {
        guard let event, clock < until else {
            stop()
            return
        }
        let elapsed = clock - start
        if reduced && label == event.name && preview != nil { return }
        let frame = Self.icon(event, phase: reduced ? 0 : phase, age: reduced ? 0 : elapsed)
        if label != event.name { label = event.name }
        lastFrame = clock
        preview = frame
        render?(frame, label)
    }
    static func icon(_ event: Pulse, phase: Double = 0, age: Double = 0) -> NSImage {
        NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            let cyan = NSColor(srgbRed: 0.23, green: 0.88, blue: 1, alpha: 1)
            let pink = NSColor(srgbRed: 1, green: 0.38, blue: 0.68, alpha: 1)
            let mint = NSColor(srgbRed: 0.39, green: 1, blue: 0.75, alpha: 1)
            let purple = NSColor(srgbRed: 0.80, green: 0.61, blue: 1, alpha: 1)
            let dark = NSColor(srgbRed: 0.07, green: 0.05, blue: 0.14, alpha: 1)
            func dot(_ x: Double, _ y: Double, _ r: Double, _ c: NSColor) {
                c.setFill()
                NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
            }
            func ring(_ c: NSColor) {
                dot(10, 10, 9.7, dark)
                c.setStroke()
                let p = NSBezierPath(ovalIn: NSRect(x: 1.9, y: 1.9, width: 16.2, height: 16.2))
                p.lineWidth = 2.1
                p.stroke()
            }
            let pulse = (1 + cos(age * 16)) / 2
            switch event {
            case .turn(let sign):
                let color = sign > 0 ? cyan : purple
                ring(color.withAlphaComponent(0.35))
                for i in (0...12).reversed() {
                    let a = 2 * Double.pi * phase - Double(sign * i) * 0.16
                    let x = 10 + 7.5 * sin(a)
                    let y = 10 + 7.5 * cos(a)
                    dot(
                        x, y, 2.4 - Double(i) * 0.1, i == 0 ? .white : color.withAlphaComponent(1 - Double(i) / 14)
                    )
                }
                dot(10, 10, 2, color)
            case .press, .hold:
                ring(event == .hold ? purple : cyan)
                dot(10, 10, 3.8 + 1.6 * pulse, .white)
            case .voice:
                ring(pink)
                for i in -1...1 {
                    let h = 2 + abs(cos(age * 8 + Double(i))) * 3
                    let bar = NSBezierPath(
                        roundedRect: NSRect(x: 9 + Double(i) * 3.5, y: 10 - h, width: 2, height: 2 * h),
                        xRadius: 1, yRadius: 1)
                    NSColor.white.setFill()
                    bar.fill()
                }
            default:
                let color =
                    event == .double ? purple : event == .strong ? pink : event == .cancel ? NSColor.orange : mint
                ring(color)
                let symbol =
                    event == .single
                    ? "1" : event == .double ? "2" : event == .strong ? "!" : event == .cancel ? "×" : "✓"
                let text = NSAttributedString(
                    string: symbol,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12 + pulse, weight: .heavy),
                        .foregroundColor: NSColor.white,
                    ])
                text.draw(at: NSPoint(x: 10 - text.size().width / 2, y: 10 - text.size().height / 2))
            }
            return true
        }
    }
}
