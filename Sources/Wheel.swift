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
    var brightness = false
    var tv = false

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
                Image(systemName: brightness ? "sun.max.fill" : (tv ? "tv" : speaker))
                    .font(.system(size: 35, weight: .medium)).frame(height: 42)
                Text(brightness ? "BRIGHTNESS" : (tv ? "TV VOLUME" : "VOLUME")).tracking(2.2)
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
        .accessibilityLabel(brightness ? "Brightness" : (tv ? "TV volume" : "Volume"))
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
        let count = actions.count
        let angle = Double.pi * 2 / Double(count)
        let current = actions[index]
        ZStack {
            DialFace()
            Circle().stroke(.white.opacity(0.11), lineWidth: 1).frame(width: 235, height: 235)
            DialPointer(turns: (Double(index) + fraction) / Double(count))
            ForEach(0..<count, id: \.self) { i in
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
                .offset(point(Double(i) * angle, 159))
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
                        ? "Select to edit"
                        : held ? "Release to turn" : current.unassigned ? "Click to set up" : "Click to run"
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
    case hidden
    case hold(Double)
    case wheel
    case level(Int, position: Double, brightness: Bool)
    case toast(String, String)
}

final class DialState: ObservableObject {
    var tv = false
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
            case .wheel:
                Wheel(
                    actions: state.actions, index: state.index, fraction: state.fraction, held: state.held)
                hint("Hold 1 second to cancel")
            case .level(let value, let position, let brightness):
                VolumeDial(value: value, position: position, brightness: brightness, tv: state.tv)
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
