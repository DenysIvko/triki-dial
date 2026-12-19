import AppKit
import SwiftUI

enum Kind: String, Codable, CaseIterable {
    case volume = "Volume"
    case play = "Play/Pause"
    case brightness = "Brightness"
    case next = "Next track"
    case previous = "Previous"
    case shortcut = "Apple Shortcut"

    var icon: String {
        switch self {
        case .volume: return "speaker.wave.3.fill"
        case .brightness: return "sun.max.fill"
        case .play: return "playpause.fill"
        case .next: return "forward.end.fill"
        case .previous: return "backward.end.fill"
        case .shortcut: return "square.stack.3d.up.fill"
        }
    }
}

struct Shortcut: Identifiable, Equatable {
    let name: String
    let id: UUID
    // Names may contain parentheses or repeat. Only the final UUID is the identity.
    static func parse(_ output: String) -> [Shortcut] {
        output.split(separator: "\n").compactMap { line in
            guard line.hasSuffix(")"), let start = line.lastIndex(of: "("),
                let id = UUID(uuidString: String(line[line.index(after: start)...].dropLast()))
            else { return nil }
            let name = line[..<start].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : Shortcut(name: name, id: id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func list() throws -> [Shortcut] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        task.arguments = ["list", "--show-identifiers"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return parse(String(decoding: data, as: UTF8.self))
    }
}

struct Action: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: Kind
    var target = ""
    var shortcutID: UUID?
    var symbol: String?
    var icon: String { symbol ?? (unassigned ? "plus" : kind.icon) }
    var unassigned: Bool { kind == .shortcut && shortcutID == nil && target.isEmpty }
    var valid: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !unassigned }

    mutating func choose(_ shortcut: Shortcut) {
        if unassigned || name.isEmpty || name == target { name = shortcut.name }
        target = shortcut.name
        shortcutID = shortcut.id
    }

    func run(completion: @escaping (String?) -> Void) {
        guard valid else { return completion("Choose a shortcut in Triki Dial") }
        switch kind {
        case .volume, .brightness: return completion("Use the dial to adjust the level")
        case .play: return completion(Media.key(16))
        case .next: return completion(Media.key(17))
        case .previous: return completion(Media.key(18))
        case .shortcut:
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            task.arguments = ["run", "--", shortcutID?.uuidString ?? target]
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            task.terminationHandler = { process in
                DispatchQueue.main.async {
                    completion(process.terminationStatus == 0 ? nil : "Check the shortcut and its permissions")
                }
            }
            do { try task.run() } catch { completion("Could not start Shortcuts") }
        }
    }
}

struct Preferences: Codable {
    static let clickNames = ["Single click", "Double click", "Triple click", "Four clicks"]
    var actions: [Action]
    var clicks: [UUID?]
    var hold = 1.0
    var volumeTimeout = 4
    var volumeStep = 2
    var step = 30.0
    var reverse = false
    var flipToCancel = true
    var feedback = true
    var animate = true
    var sleepMinutes = 15

    init() {
        let defaults = [Kind.volume, .play, .brightness, .next, .previous].map {
            Action(name: $0.rawValue, kind: $0)
        }
        actions = defaults + (1...3).map { Action(name: "Shortcut \($0)", kind: .shortcut) }
        clicks = [defaults[1].id, defaults[3].id, defaults[4].id, defaults[0].id]
    }
    func binding(_ count: Int) -> Action? {
        guard (1...4).contains(count) else { return nil }
        return actions.first { $0.id == clicks[count - 1] && $0.valid }
    }
    var tuning: Tuning {
        Tuning(hold: hold, step: step, reverse: reverse, flipToCancel: flipToCancel)
    }

    // Keep the entire earlier wheel under its original key for rollback.
    private struct Legacy: Decodable {
        struct Item: Decodable {
            let name: String
            let kind: String
            let target: String?
        }
        let actions: [Item]
        let hold: Double?
        let volumeTimeout, volumeStep, sleepMinutes: Int?
        let step: Double?
        let reverse, flipToCancel, feedback: Bool?
    }
    static func load(_ defaults: UserDefaults = .standard) -> Preferences {
        if let data = defaults.data(forKey: "wheelV2"),
            let saved = try? JSONDecoder().decode(Self.self, from: data),
            saved.actions.count == 8, Set(saved.actions.map(\.id)).count == 8, saved.clicks.count == 4
        {
            return saved
        }
        var p = Preferences()
        if let data = defaults.data(forKey: "settings"),
            let old = try? JSONDecoder().decode(Legacy.self, from: data)
        {
            if old.volumeTimeout != nil { p.hold = old.hold ?? 1 }
            p.volumeTimeout = old.volumeTimeout ?? 4
            p.volumeStep = old.volumeStep ?? 2
            p.sleepMinutes = old.sleepMinutes ?? 15
            p.step = old.step ?? 30
            p.reverse = old.reverse ?? false
            p.flipToCancel = old.flipToCancel ?? true
            p.feedback = old.feedback ?? true
            let shortcuts = old.actions.filter { $0.kind == Kind.shortcut.rawValue && $0.target?.isEmpty == false }
            for (i, slot) in shortcuts.prefix(3).enumerated() {
                p.actions[5 + i] = Action(name: slot.name, kind: .shortcut, target: slot.target ?? "")
            }
        }
        return p
    }
    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "wheelV2") }
    }
}

struct ActionIcon: View {
    let action: Action
    var size: CGFloat
    var body: some View {
        Image(systemName: action.icon)
            .font(.system(size: size * 0.53, weight: .semibold))
            .frame(width: size, height: size)
            .background(Color.purple.opacity(0.20), in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}
