import AppKit
import SwiftUI

let lilac = Color(red: 0.71, green: 0.55, blue: 1)
let ink = Color(red: 0.055, green: 0.045, blue: 0.08)
let spectrum = [
    Color(red: 0.99, green: 0.53, blue: 0.27),
    Color(red: 0.91, green: 0.25, blue: 0.79),
    Color(red: 0.61, green: 0.42, blue: 1),
    Color(red: 0.2, green: 0.77, blue: 0.91),
]
let ribbon = LinearGradient(colors: spectrum, startPoint: .leading, endPoint: .trailing)

private struct DialFace: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.16, green: 0.115, blue: 0.23), ink,
                            Color(red: 0.12, green: 0.08, blue: 0.19),
                        ], center: .center, startRadius: 16, endRadius: 248)
                )
                .overlay(
                    Circle().strokeBorder(
                        AngularGradient(colors: spectrum + [spectrum[0]], center: .center),
                        lineWidth: 2)
                )
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for i in 0..<120 {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: -223))
                    path.addLine(to: CGPoint(x: 0, y: i % 5 == 0 ? -214 : -219))
                    context.stroke(path, with: .color(.white.opacity(i % 5 == 0 ? 0.39 : 0.16)), lineWidth: 1.6)
                    context.rotate(by: .degrees(3))
                }
            }
        }
    }
}

private func point(_ angle: Double, _ r: Double) -> CGSize {
    CGSize(width: sin(angle) * r, height: -cos(angle) * r)
}

private struct DialPointer: View {
    let turns: Double
    var body: some View {
        Circle().fill(.white).frame(width: 9, height: 9).shadow(color: lilac, radius: 5)
            .offset(point(turns.truncatingRemainder(dividingBy: 1) * 2 * .pi, 224))
    }
}

struct VolumeDial: View {
    let value: Int
    let position: Double

    private var speaker: String {
        switch value {
        case 0: return "speaker.slash.fill"
        case 1...33: return "speaker.wave.1.fill"
        case 34...66: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    var body: some View {
        ZStack {
            DialFace()
            ZStack {
                Circle().stroke(.white.opacity(0.11), lineWidth: 18)
                Circle().trim(from: 0, to: position)
                    .stroke(ribbon, lineWidth: 18)
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 366, height: 366)
            DialPointer(turns: position)
            VStack(spacing: 10) {
                Image(systemName: speaker)
                    .font(.system(size: 35, weight: .medium)).frame(height: 42)
                Text("VOLUME").tracking(2.2)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text("\(value)%").font(.system(size: 82, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(.white)
                HStack(spacing: 10) {
                    Image(systemName: "arrow.counterclockwise")
                    Image(systemName: "minus")
                    Spacer().frame(width: 28)
                    Image(systemName: "plus")
                    Image(systemName: "arrow.clockwise")
                }.font(.system(size: 19, weight: .semibold))
            }.foregroundStyle(lilac)
        }
        .frame(width: 466, height: 466)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(value)%")
    }
}

struct Wheel: View {
    let actions: [Action]
    let index: Int
    var fraction = 0.0
    var held = false
    var compact = false
    var choose: ((Int) -> Void)?

    var body: some View {
        let start = index / 8 * 8
        let count = visibleItems(actions.count, at: index)
        let angle = Double.pi * 2 / Double(count)
        let current = actions[index]
        ZStack {
            DialFace()
            Circle().stroke(.white.opacity(0.11), lineWidth: 1).frame(width: 235, height: 235)
            DialPointer(turns: (Double(index - start) + fraction) / Double(count))
            ForEach(start..<(start + count), id: \.self) { i in
                let selected = i == index
                Button {
                    choose?(i)
                } label: {
                    VStack(spacing: 3) {
                        ActionIcon(action: actions[i], size: 43)
                        Text(actions[i].name).font(.system(size: 14, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.79).padding(.horizontal, 4)
                    }
                    .frame(width: 95, height: 78)
                    .foregroundStyle(selected ? ink : Color.white.opacity(0.89))
                    .background(selected ? lilac : Color.clear, in: RoundedRectangle(cornerRadius: 21))
                    .shadow(color: selected ? lilac.opacity(0.34) : .clear, radius: 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(point(Double(i - start) * angle, 159))
            }
            VStack(spacing: 10) {
                Text("\(index + 1) / \(actions.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded)).tracking(1.7)
                    .foregroundStyle(lilac)
                Text(current.name)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.65).multilineTextAlignment(.center)
                    .frame(width: 204)
                Text(
                    compact
                        ? "Select to edit" : held ? "Release to turn" : "Click to run"
                )
                .foregroundStyle(.white.opacity(0.78)).font(.system(size: 16))
                HStack(spacing: 12) {
                    Image(systemName: "arrow.counterclockwise")
                    Text("Turn").font(.system(size: 14, weight: .medium))
                    Image(systemName: "arrow.clockwise")
                }.foregroundStyle(lilac).font(.system(size: 17, weight: .medium))
            }.allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .frame(width: 466, height: 466)
        .environment(\.colorScheme, .dark)
    }
}

enum Display {
    case smallVolume(Int, Double)
    case rotary(String, String, Double, String, String)
    case minutes(Int)
    case choices([Choice])
    case hidden
    case hold(Double)
    case wheel
    case volume(Int, position: Double)
    case toast(String, String)
}

final class DialState: ObservableObject {
    var spin = 0.0
    @Published var display: Display = .hidden
    @Published var index = 0
    @Published var fraction = 0.0
    @Published var held = false
    @Published var actions: [Action] = []
}

struct Overlay: View {
    @ObservedObject var state: DialState

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .padding(.vertical, 8).padding(.horizontal, 17).background(ink, in: Capsule()).overlay(
                Capsule().stroke(lilac.opacity(0.45), lineWidth: 1))
    }

    var body: some View {
        VStack(spacing: 14) {
            switch state.display {
            case .hidden: EmptyView()
            case .choices(let rows):
                let selected = min(rows.count - 1, state.index)
                Orbit(rows: rows, index: selected, fraction: state.fraction)
                hint(rows[selected].copy ? "Click to copy resume command" : "Click to open · Hold to cancel")
            case .smallVolume(let level, let position):
                VolumeDial(value: level, position: position).scaleEffect(0.44).frame(width: 210, height: 210)
            case .minutes(let minutes):
                ZStack {
                    DialFace()
                    Circle().trim(from: 0, to: Double(minutes) / 120).stroke(
                        ribbon, style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    ).rotationEffect(.degrees(-90)).padding(45)
                    DialPointer(turns: (Double(minutes) / 5 + state.fraction) / 24)
                    VStack(spacing: 10) {
                        Image(systemName: "timer").font(.system(size: 38))
                        Text("FOCUS").font(.headline).tracking(3)
                        Text("\(minutes)").monospacedDigit().font(
                            .system(size: 90, weight: .bold, design: .rounded)
                        ).foregroundStyle(.white)
                        Text("minutes").font(.title2)
                    }.foregroundStyle(lilac)
                }.frame(width: 466, height: 466)
                hint("Turn ±5 min · Click to start · Hold to cancel")
            case .rotary(let name, let icon, let spin, let left, let right):
                HStack(spacing: 18) {
                    Text(left).font(.title3.bold()).foregroundStyle(lilac)
                    ZStack {
                        Circle().stroke(
                            AngularGradient(colors: spectrum + [spectrum[0]], center: .center), lineWidth: 3)
                        Circle().fill(.white).frame(width: 8, height: 8).offset(point(spin * 2 * Double.pi, 29))
                        Image(systemName: icon).font(.title2)
                    }.frame(width: 58, height: 58)
                    Text(name).font(.title3.bold()).lineLimit(1)
                    Text(right).font(.title3.bold()).foregroundStyle(lilac)
                }.padding(16).padding(.horizontal, 12).background(ink, in: Capsule())
            case .wheel:
                Wheel(
                    actions: state.actions, index: state.index, fraction: state.fraction, held: state.held)
                hint("Hold 1 second to cancel")
            case .volume(let value, let position):
                VolumeDial(value: value, position: position)
                hint("Click to finish")
            case .hold(let progress):
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                        Circle().trim(from: 0, to: progress).stroke(
                            lilac, style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        Image(systemName: "dial.medium.fill").font(.system(size: 21))
                    }.frame(width: 44, height: 44)
                    Text("Keep holding to open").font(.headline)
                }.padding(16).background(ink, in: Capsule()).overlay(
                    Capsule().stroke(lilac.opacity(0.45), lineWidth: 1))
            case .toast(let icon, let message):
                Label(message, systemImage: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.vertical, 16).padding(.horizontal, 22).background(ink, in: Capsule()).overlay(
                        Capsule().stroke(lilac.opacity(0.45), lineWidth: 1))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        .frame(width: 570, height: 580)
    }
}

final class HUD {
    let state = DialState()
    private let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 570, height: 580),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var hideTask: DispatchWorkItem?

    init() {
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: Overlay(state: state))
    }

    func show(_ mode: Display) {
        hideTask?.cancel()
        state.display = mode
        if !panel.isVisible {
            if let frame =
                (NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main)?
                .visibleFrame
            {
                panel.setFrameOrigin(NSPoint(x: frame.midX - 285, y: frame.midY - 290))
            }
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        hideTask?.cancel()
        state.display = .hidden
        panel.orderOut(nil)
    }

    func toast(_ message: String, icon: String = "checkmark.circle.fill", seconds: Double = 1.35) {
        show(.toast(icon, message))
        let task = DispatchWorkItem { [weak self] in self?.hide() }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: task)
    }
}

enum Choice {
    case agent(SessionRow)
    case output(String, UInt32)
    var label: String {
        switch self {
        case .agent(let a): return a.project
        case .output(let name, _): return name
        }
    }
    var title: String {
        if case .agent(let a) = self { return a.title }
        return label
    }
    var subtitle: String {
        if case .agent(let a) = self { return a.source.capitalized + " · " + a.state }
        return "Audio output"
    }
    var symbol: String {
        if case .agent(let a) = self {
            if a.running { return "waveform" }
            if a.status == "failed" { return "exclamationmark.triangle.fill" }
            if a.unread == true { return "envelope.fill" }
            return a.status == "completed" ? "checkmark.circle.fill" : "moon.fill"
        }
        return "hifispeaker.2.fill"
    }
    var color: Color {
        if case .agent(let a) = self {
            if a.running { return .cyan }
            if a.status == "failed" { return .pink }
            if a.unread == true { return .orange }
            return a.status == "completed" ? .mint : lilac
        }
        return lilac
    }
    var copy: Bool {
        if case .agent(let a) = self, case .copy = a.route { return true }
        return false
    }
    var success: String { copy ? "Resume command copied" : "Opening " + String(label.prefix(22)) }
    func activate() -> String? {
        switch self {
        case .agent(let a): return a.activate()
        case .output(_, let id): return Media.switchTo(id) ? nil : "Audio device unavailable"
        }
    }
}

struct Orbit: View {
    let rows: [Choice]
    let index: Int
    let fraction: Double
    var body: some View {
        let start = index / 8 * 8
        let n = visibleItems(rows.count, at: index)
        let current = rows[index]
        ZStack {
            DialFace()
            DialPointer(turns: (Double(index - start) + fraction) / Double(n))
            Circle().fill(current.color.opacity(0.055)).overlay(Circle().stroke(current.color.opacity(0.36)))
                .frame(width: 235, height: 235)
            ForEach(start..<(start + n), id: \.self) { i in
                let row = rows[i]
                let on = i == index
                VStack(spacing: 6) {
                    Image(systemName: row.symbol).font(.system(size: 23, weight: .semibold)).foregroundStyle(
                        on ? ink : row.color)
                    Text(row.label).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 4)
                }
                .foregroundStyle(on ? ink : Color.white)
                .frame(width: 94, height: 70)
                .background(on ? row.color : .clear, in: RoundedRectangle(cornerRadius: 20))
                .shadow(color: row.color.opacity(on ? 0.30 : 0), radius: 14)
                .offset(point(2 * Double.pi * Double(i - start) / Double(n), 166))
            }
            VStack(spacing: 9) {
                Text("\(index+1) / \(rows.count)").font(.caption.bold()).tracking(2)
                Text(current.title).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(
                    .white
                )
                .lineLimit(3).minimumScaleFactor(0.72).multilineTextAlignment(.center).frame(width: 184)
                Text(current.subtitle).font(.caption.bold())
            }.foregroundStyle(current.color)
        }.frame(width: 466, height: 466)
    }
}
