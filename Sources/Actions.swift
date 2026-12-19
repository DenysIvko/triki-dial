import AppKit
import ApplicationServices
import SwiftUI

enum Kind: String, Codable, CaseIterable {
    case file = "App or file"
    case web = "Website"
    case key = "Keystroke"
    case volume = "Volume"
    case play = "Play/Pause"
    case shortcut = "Apple Shortcut"

    case dial = "Custom Dial"
    case scroll = "Scroll"
    case tracks = "Tracks"
    case next = "Next track"
    case previous = "Previous track"
    case mute = "Mute audio"
    case mic = "Mute mic"
    case output = "Audio output"
    case agents = "Agent Sessions"
    case focus = "Focus timer"
    case voice = "Dictation"
    case scene = "Sequence"

    var icon: String {
        switch self {
        case .dial: return "dial.high.fill"
        case .scroll: return "arrow.up.and.down"
        case .tracks: return "forward.end.fill"
        case .next: return "forward.fill"
        case .previous: return "backward.fill"
        case .mute: return "speaker.slash.fill"
        case .mic: return "mic.slash.fill"
        case .output: return "hifispeaker.2.fill"
        case .agents: return "bolt.horizontal.circle.fill"
        case .focus: return "timer"
        case .voice: return "waveform"
        case .scene: return "square.stack.fill"

        case .volume: return "speaker.wave.3.fill"
        case .play: return "playpause.fill"
        case .file: return "folder.fill"
        case .web: return "globe"
        case .key: return "command"
        case .shortcut: return "square.stack.3d.up.fill"
        }
    }
}

struct KeyChord: Codable, Equatable {
    var code: UInt16
    var flags: UInt64
    var display: String

    init(code: UInt16, flags: UInt64, display: String) {
        self.code = code
        self.flags = flags
        self.display = display
    }

    init?(_ event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let names: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        let label = names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
        guard !label.isEmpty else { return nil }
        code = event.keyCode
        flags = UInt64(mods.rawValue)
        display =
            (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "")
            + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + label
    }

    func send() -> String? {
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            return "Allow Triki Dial in Accessibility"
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
            let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
        else {
            return "Could not send shortcut"
        }
        down.flags = CGEventFlags(rawValue: flags)
        up.flags = down.flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return nil
    }
}

struct Action: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: Kind = .file
    var target = ""
    var chord: KeyChord?
    var keys: DialKeys?
    var sequence: [UUID]?

    var detail: String {
        switch kind {
        case .dial: return "Turn either way to send shortcuts"
        case .scroll: return "Turn to scroll under the pointer"
        case .tracks: return "Previous or next · click to play"
        case .next: return "Skip forward"
        case .previous: return "Skip back"
        case .mute: return "Toggle output mute"
        case .mic: return "Toggle the default input device"
        case .output: return "Choose speakers or headphones"
        case .agents: return "Browse local coding sessions"
        case .focus: return "Turn for minutes · click to start"
        case .voice: return "On-device speech to text"
        case .scene: return "Run actions in order"
        case .volume: return "Turn to adjust output"
        case .play: return "Toggle media playback"
        case .web: return URL(string: target)?.host ?? target
        case .file: return URL(fileURLWithPath: target).lastPathComponent
        case .key: return chord?.display ?? "Record keys"
        case .shortcut: return target
        }
    }

    var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch kind {
        case .dial: return keys?.valid == true
        case .scene: return !(sequence ?? []).isEmpty && (sequence?.count ?? 0) <= 12
        case .volume, .play, .mute, .mic, .next, .previous, .agents, .focus, .tracks, .scroll, .voice, .output:
            return true
        case .key: return chord != nil
        case .file: return target.hasPrefix("/") && FileManager.default.fileExists(atPath: target)
        case .web:
            guard let url = URL(string: target), let scheme = url.scheme?.lowercased() else { return false }
            return ["http", "https"].contains(scheme) && !(url.host ?? "").isEmpty
        case .shortcut: return !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func run(completion: @escaping (String?) -> Void) {
        guard valid else { return completion("Check this action in Settings") }
        switch kind {
        case .next: return completion(Media.key(17))
        case .previous: return completion(Media.key(18))
        case .mute: return completion(Media.key(7))
        case .mic: return completion(Media.toggleMic())
        case .volume, .tracks, .scroll, .dial, .scene, .agents, .focus, .voice, .output:
            return completion("Use the controller for this action")
        case .play: return completion(Media.playPause())
        case .key:
            guard
                NSWorkspace.shared.frontmostApplication?.processIdentifier
                    != ProcessInfo.processInfo.processIdentifier
            else {
                return completion("Switch to the target app first")
            }
            completion(chord?.send())
        case .file, .web:
            let url = kind == .file ? URL(fileURLWithPath: target) : URL(string: target)!
            completion(NSWorkspace.shared.open(url) ? nil : "Could not open \(name)")
        case .shortcut:
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            task.arguments = ["run", "--", target]
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            task.terminationHandler = { process in
                DispatchQueue.main.async {
                    completion(
                        process.terminationStatus == 0 ? nil : "Check the name and permissions in Shortcuts")
                }
            }
            do { try task.run() } catch { completion("Could not start Shortcuts") }
        }
    }
}

struct Preferences: Codable {
    static func media() -> [Action] {
        [Action(name: "Volume", kind: .volume), Action(name: "Play/Pause", kind: .play)]
    }
    var actions =
        media() + [
            Action(name: "Finder", target: "/System/Library/CoreServices/Finder.app"),
            Action(name: "Safari", target: "/Applications/Safari.app"),
            Action(name: "Notes", target: "/System/Applications/Notes.app"),
            Action(name: "Calendar", target: "/System/Applications/Calendar.app"),
            Action(name: "Calculator", target: "/System/Applications/Calculator.app"),
            Action(name: "Shortcuts", target: "/System/Applications/Shortcuts.app"),
        ]
    var studio: Studio?
    var hold = 1.0
    var volumeTimeout: Int? = 4
    var volumeStep: Int? = 2
    var step = 30.0
    var reverse = false
    var flipToCancel = true
    var feedback = true
    var sleepMinutes = 15
    var impactThreshold = 0.9
    var strongID: UUID?
    var doubleID: UUID?

    var tuning: Tuning {
        Tuning(
            hold: hold, step: step, reverse: reverse, flipToCancel: flipToCancel,
            impactThreshold: impactThreshold, quickImpact: strongID != nil, quickDouble: doubleID != nil)
    }

    static func load() -> Preferences {
        if let data = UserDefaults.standard.data(forKey: "settings"),
            var saved = try? JSONDecoder().decode(Self.self, from: data), !saved.actions.isEmpty
        {
            if saved.volumeTimeout == nil {
                saved.volumeTimeout = 4
                saved.volumeStep = 2
                if saved.hold == 3 { saved.hold = 1 }
                saved.actions.insert(contentsOf: media(), at: 0)
                saved.save()
            }
            return saved
        }
        return Bundle.main.bundleIdentifier == "local.triki.dial.lab" ? .laboratory() : Preferences()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "settings")
        }
    }
}

struct ActionIcon: View {
    let action: Action
    var size: CGFloat
    var body: some View {
        if action.kind == .file {
            Image(nsImage: NSWorkspace.shared.icon(forFile: action.target))
                .resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: action.kind.icon)
                .font(.system(size: size * 0.52, weight: .semibold))
                .frame(width: size, height: size)
                .background(Color.purple.opacity(0.2), in: RoundedRectangle(cornerRadius: size * 0.28))
        }
    }
}
