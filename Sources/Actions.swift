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

    // Raw values are part of the saved settings format.
    var title: String {
        switch self {
        case .file: return "Aplikacja lub plik"
        case .web: return "Strona internetowa"
        case .key: return "Skrót klawiszowy"
        case .volume: return "Głośność"
        case .play: return "Odtwórz/pauza"
        case .shortcut: return "Skrót Apple"
        }
    }

    var icon: String {
        switch self {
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

    init?(_ event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let names: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Spacja", 51: "⌫", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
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
            return "Zezwól na dostęp w ustawieniach dostępności"
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
            let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
        else {
            return "Nie udało się wysłać skrótu"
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

    // Only translate built-in labels. Leave the stored name and target intact.
    var displayName: String {
        if (kind == .volume || kind == .play) && name == kind.rawValue { return kind.title }
        if kind == .file && target == "/System/Applications/\(name).app" {
            return [
                "Notes": "Notatki", "Calendar": "Kalendarz", "Calculator": "Kalkulator", "Shortcuts": "Skróty",
            ][name] ?? name
        }
        return name
    }

    var forEditing: Self {
        var copy = self
        copy.name = displayName
        return copy
    }

    var detail: String {
        switch kind {
        case .volume: return "Obróć, aby zmienić głośność"
        case .play: return "Włącz lub wstrzymaj odtwarzanie"
        case .web: return URL(string: target)?.host ?? target
        case .file: return URL(fileURLWithPath: target).lastPathComponent
        case .key: return chord?.display ?? "Nagraj skrót"
        case .shortcut: return target
        }
    }

    var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch kind {
        case .volume, .play: return true
        case .key: return chord != nil
        case .file: return target.hasPrefix("/") && FileManager.default.fileExists(atPath: target)
        case .web:
            guard let url = URL(string: target), let scheme = url.scheme?.lowercased() else { return false }
            return ["http", "https"].contains(scheme) && !(url.host ?? "").isEmpty
        case .shortcut: return !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func run(completion: @escaping (String?) -> Void) {
        guard valid else { return completion("Sprawdź akcję w ustawieniach") }
        switch kind {
        case .volume: return completion("Obróć Triki, aby zmienić głośność")
        case .play: return completion(Media.playPause())
        case .key:
            guard
                NSWorkspace.shared.frontmostApplication?.processIdentifier
                    != ProcessInfo.processInfo.processIdentifier
            else {
                return completion("Najpierw przejdź do właściwej aplikacji")
            }
            completion(chord?.send())
        case .file, .web:
            let url = kind == .file ? URL(fileURLWithPath: target) : URL(string: target)!
            completion(NSWorkspace.shared.open(url) ? nil : "Nie udało się otworzyć „\(displayName)”")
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
                        process.terminationStatus == 0 ? nil : "Sprawdź nazwę i uprawnienia w aplikacji Skróty")
                }
            }
            do { try task.run() } catch { completion("Nie udało się uruchomić aplikacji Skróty") }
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
        return Preferences()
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
