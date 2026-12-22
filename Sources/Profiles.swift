import AppKit
import Speech

extension KeyChord {
    init(_ code: UInt16, _ label: String) { self.init(code, [], label) }
    init(_ code: UInt16, _ flags: NSEvent.ModifierFlags, _ label: String) {
        self.init(code: code, flags: UInt64(flags.rawValue), display: label)
    }
}

struct DialKeys: Codable, Equatable {
    var left: KeyChord?
    var right: KeyChord?
    var tap: KeyChord?
    var twice: KeyChord?
    var sensitivity = 1.0
    var timeout = 4
    var valid: Bool {
        guard left != nil, right != nil, (0.5...3).contains(sensitivity), (2...20).contains(timeout) else {
            return false
        }
        let allowed = UInt64(NSEvent.ModifierFlags([.command, .option, .shift, .control]).rawValue)
        return [left, right, tap, twice].compactMap { $0 }.allSatisfy {
            $0.code < 128 && $0.flags & ~allowed == 0 && !$0.display.isEmpty && $0.display.count <= 30
        }
    }
}

struct Profile: Codable, Equatable, Identifiable {
    var id = ""
    var name = "Everywhere"
    var turn: UUID?
    var pressed: UUID?
    var tap: UUID?
    var twice: UUID?
    var strong: UUID?
    var wheel: [UUID] = []
    var enabled = true
    var talk = false
}

struct Studio: Codable, Equatable {
    var base = Profile()
    var apps: [Profile] = []
    static let languages = ["uk-UA", "en-US", "pl-PL", "en-GB", "de-DE", "fr-FR", "es-ES", "it-IT"]
    static func supported(_ code: String) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: code))?.supportsOnDeviceRecognition == true
    }
    static let initialLanguage = languages.first(where: supported) ?? "en-US"
    var language = Studio.initialLanguage
    var animate = true
    var quickHUD = true

    func profile(for bundle: String) -> Profile {
        apps.first(where: { $0.enabled && $0.id == bundle }) ?? base
    }
    mutating func remove(_ id: UUID) {
        func cleaned(_ current: Profile) -> Profile {
            var p = current
            for key in [\Profile.tap, \.twice, \.strong, \.turn, \.pressed] where p[keyPath: key] == id {
                p[keyPath: key] = nil
            }
            p.wheel.removeAll { $0 == id }
            return p
        }
        base = cleaned(base)
        apps = apps.map(cleaned)
    }
}

extension Preferences {
    static func laboratory() -> Preferences {
        var p = Preferences()
        let main: [Action] = [
            Action(name: "Volume", kind: .volume), Action(name: "Play/Pause", kind: .play),
            Action(name: "Agents", kind: .agents), Action(name: "Focus", kind: .focus),
            Gallery.tabs, Action(name: "Dictate", kind: .voice),
            Action(name: "Scroll", kind: .scroll), Action(name: "Tracks", kind: .tracks),
            Action(name: "Next track", kind: .next), Action(name: "Mute", kind: .mute),
            Action(name: "Audio out", kind: .output), Gallery.video,
            Action(name: "Mic mute", kind: .mic), Gallery.zoom, Gallery.history, Gallery.slides,
        ]
        p.actions = main
        var controls = Studio()
        controls.base = Profile(turn: main[0].id, pressed: main[7].id, tap: main[1].id, twice: main[8].id)
        p.studio = controls
        return p
    }

    var controls: Studio {
        get { studio ?? Studio(base: Profile(twice: doubleID, strong: strongID)) }
        set { studio = newValue }
    }
    func action(_ id: UUID?) -> Action? { actions.first { $0.id == id } }
    func wheel(_ profile: Profile) -> [Action] {
        let custom = profile.wheel.compactMap(action)
        return custom.isEmpty ? actions : custom
    }
    mutating func removeAction(_ id: UUID) {
        guard actions.count > 1 else { return }
        controls.remove(id)
        if strongID == id { strongID = nil }
        if doubleID == id { doubleID = nil }
        actions.removeAll { $0.id == id }
        for i in actions.indices { actions[i].sequence?.removeAll { $0 == id } }
    }
}

enum Gallery {
    static func dial(
        _ name: String, _ a: KeyChord, _ b: KeyChord, _ click: KeyChord? = nil, _ twice: KeyChord? = nil
    ) -> Action {
        Action(name: name, kind: .dial, keys: DialKeys(left: a, right: b, tap: click, twice: twice))
    }
    static let tabs = dial(
        "Tabs", KeyChord(48, [.control, .shift], "⌃⇧⇥"), KeyChord(48, .control, "⌃⇥"),
        KeyChord(17, .command, "⌘T"), KeyChord(17, [.command, .shift], "⇧⌘T"))
    static let video = dial(
        "Video", KeyChord(123, "←"), KeyChord(124, "→"), KeyChord(49, "Space"), KeyChord(3, "F"))
    static let zoom = dial(
        "Zoom", KeyChord(27, .command, "⌘−"), KeyChord(24, .command, "⌘+"), KeyChord(29, .command, "⌘0"))
    static let slides = dial("Slides", KeyChord(123, "←"), KeyChord(124, "→"), KeyChord(53, "Esc"))
    static let history = dial("Undo / Redo", KeyChord(6, .command, "⌘Z"), KeyChord(6, [.shift, .command], "⇧⌘Z"))
    static let presets: [(Action, String, String)] = [
        (tabs, "Browser", "Switch tabs · new tab · reopen"),
        (video, "Video", "Seek · play · fullscreen"),
        (zoom, "Zoom", "Zoom out · in · reset"),
        (slides, "Present", "Back · next · end presentation"),
        (history, "Edit", "Step through undo and redo"),
        (
            dial("Brush", KeyChord(33, "["), KeyChord(30, "]"), KeyChord(6, .command, "⌘Z")), "Brush",
            "Resize a brush · undo"
        ),
        (
            dial("Files", KeyChord(126, "↑"), KeyChord(125, "↓"), KeyChord(49, "Space")), "Finder",
            "Select a file · Quick Look"
        ),
        (
            dial("Frames", KeyChord(123, "←"), KeyChord(124, "→"), KeyChord(49, "Space")), "Timeline",
            "Step frames · play"
        ),
        (dial("Pages", KeyChord(116, "Page Up"), KeyChord(121, "Page Down")), "Reading", "Page through documents"),
        (
            dial(
                "Spaces", KeyChord(123, .control, "⌃←"), KeyChord(124, .control, "⌃→"),
                KeyChord(126, .control, "⌃↑")), "Desktops", "Switch spaces · Mission Control"
        ),
        (
            dial("Speed", KeyChord(43, .shift, "⇧,"), KeyChord(47, .shift, "⇧."), KeyChord(40, "K")), "YouTube",
            "Speed down · up · pause"
        ),
        (
            dial(
                "Meet", KeyChord(125, "↓"), KeyChord(126, "↑"), KeyChord(2, .command, "⌘D"),
                KeyChord(14, .command, "⌘E")), "Meet", "Volume · mic · camera"
        ),
        (
            Action(name: "Screenshot", kind: .key, chord: KeyChord(21, [.command, .shift], "⇧⌘4")), "Capture",
            "Select an area of the screen"
        ),
        (
            Action(name: "Spotlight", kind: .key, chord: KeyChord(49, .command, "⌘Space")), "Spotlight",
            "Search your Mac"
        ),
    ]
}

extension Kind {
    var rotary: Bool { [.volume, .tracks, .dial, .scroll].contains(self) }
    var sequenceSafe: Bool { [.web, .file, .shortcut, .play, .next, .previous, .mute, .key].contains(self) }
    var simple: Bool { ![.web, .file, .shortcut, .key, .dial, .scene].contains(self) }
}

struct ProfilePack: Codable {
    private let version: Int
    private let source: Profile
    private let actions: [Action]
    private static func refs(_ p: Profile) -> [UUID] {
        [p.tap, p.twice, p.strong, p.turn, p.pressed].compactMap { $0 } + p.wheel
    }
    init(_ p: Profile, _ prefs: Preferences) throws {
        version = 1
        source = p
        let ids = Self.refs(p)
        actions = prefs.actions.filter { ids.contains($0.id) }
        try validate()
    }
    private func validate() throws {
        let ids = Set(actions.map(\.id))
        guard version == 1, actions.count <= 64, ids.count == actions.count, source.wheel.count <= 64,
            Set(source.wheel).count == source.wheel.count,
            ids == Set(Self.refs(source)),
            [source.turn, source.pressed].compactMap({ $0 }).allSatisfy({ id in
                actions.first { $0.id == id }?.kind.rotary == true
            }),
            actions.allSatisfy({ action in
                (action.kind.simple || action.kind == .dial) && action.target.isEmpty && action.chord == nil
                    && action.sequence == nil && action.name.count <= 64 && action.valid
                    && (action.kind == .dial || action.keys == nil)
            })
        else { throw CocoaError(.fileReadCorruptFile) }
    }
    static func read(_ url: URL) throws -> ProfilePack {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: 65537), data.count <= 65536 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let pack = try JSONDecoder().decode(Self.self, from: data)
        try pack.validate()
        return pack
    }
    var summary: String {
        actions.map { a in
            guard let keys = a.keys else { return a.kind.rawValue }
            return a.name + " · "
                + [keys.left, keys.right, keys.tap, keys.twice].compactMap { $0 }.map {
                    "\($0.display) [\($0.code)/\($0.flags)]"
                }.joined(separator: "   ")
        }.joined(separator: "\n")
    }
    func apply(to prefs: inout Preferences, destination: Profile) -> Profile {
        var map = [UUID: UUID]()
        for a in actions {
            if let same = prefs.actions.first(where: {
                $0.kind == a.kind && $0.keys == a.keys && $0.name == a.name
            }) {
                map[a.id] = same.id
            } else {
                var copy = a
                copy.id = UUID()
                prefs.actions.append(copy)
                map[a.id] = copy.id
            }
        }
        var p = destination
        for key in [\Profile.tap, \.twice, \.strong, \.turn, \.pressed] {
            p[keyPath: key] = source[keyPath: key].flatMap { map[$0] }
        }
        p.talk = source.talk
        p.wheel = source.wheel.compactMap { map[$0] }
        return p
    }
}
