import AppKit
import Foundation

@main
struct Checks {
    static func main() throws {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ why: String) {
            precondition(condition(), why)
            count += 1
        }
        check(CastRoute("cast 1234567890abcdef 60")?.level == 60, "TV level")
        check(CastRoute("cast 1234567890abcdef 101") == nil, "invalid TV level")
        check(CastRoute("local") == nil, "TV has stopped")
        check(CastRoute.command(for: .brightness) == nil, "keep brightness local")
        check(CastRoute.command(for: .shortcut) == nil, "keep shortcuts local")
        check(CastRoute.command(for: .play) == "toggle", "toggle TV media")
        check(CastRoute.command(for: .next) == "next", "advance TV queue")
        check(CastRoute.command(for: .previous) == "previous", "previous TV item")
        for icon in ["Ready", "Attention"] {
            let sizes = NSImage(contentsOfFile: "Tray/\(icon).ico")?.representations.map(\.pixelsWide) ?? []
            check(sizes.contains(18) && sizes.contains(36), "\(icon) menu bar icon at 1x and 2x")
        }
        let bytes: [UInt8] = [0x22, 1, 0x9c, 0xff, 0, 0, 0xe8, 3, 0, 0, 0, 0, 0, 0xf8]
        for split in 0...14 {
            var stream = Frames()
            let a = stream.decode(Data([0x21, 0, 0, 0, 0, 0x22, 5] + bytes.prefix(split)))
            let b = stream.decode(Data(bytes.dropFirst(split) + bytes))
            let frames = a + b
            check(frames.count == 2, "chunking at \(split)")
            check(
                frames.allSatisfy { $0.down && abs($0.gyro.x + 7) < 0.001 && $0.gyro.z == 70 && $0.accel.z == -1 },
                "units")
        }
        var engine = Gestures()
        var t = Tuning()
        var time = 0.0
        var face = 1.0
        var events: [Gesture] = []
        func send(_ n: Int, button: Bool = false, rotation: Double = 0, acceleration: Double = 1) {
            for _ in 0..<n {
                time += 1.0 / 52
                let s = Sample(
                    down: button, gyro: SIMD3(0, 0, -face * rotation), accel: SIMD3(0, 0, face * acceleration))
                if let e = engine.feed(s, at: time, tuning: t) { events.append(e) }
            }
        }
        func expect(_ wanted: [Gesture], _ reason: String) {
            check(events == wanted, "\(reason) - got \(events)")
            events = []
        }
        func open() {
            send(52)
            send(51, button: true)
            expect([], "early")
            send(37, button: true)
            expect([.open], "open once")
            send(14)
            expect([], "release is consumed")
        }
        for f in [1.0, -1.0] {
            face = f
            open()
            send(52, rotation: 90)
            expect([.move(1), .move(1), .move(1)], "clockwise quarter-turn")
            send(52, rotation: -30)
            expect([.move(-1)], "counterclockwise")
            send(6, button: true, rotation: 300)
            send(8, rotation: 80)
            expect([.select], "select once without drift")
        }
        open()
        send(1000)
        expect([.cancel], "idle timeout")
        open()
        send(75, button: true)
        send(10)
        expect([.cancel], "hold cancel")
        open()
        face = -face
        send(52)
        expect([.cancel], "flip cancel")
        open()
        send(6, button: true)
        time += 0.75
        send(10)
        expect([.cancel], "link lost mid click")
        t.reverse = true
        open()
        send(1, rotation: 1990)
        send(100, rotation: 1)
        expect([], "spike and drift")
        send(52, rotation: 30)
        expect([.move(-1)], "reverse")
        send(6, button: true)
        send(20)
        expect([.select], "click")
        for n in 1...4 {
            send(33)
            for i in 1...n {
                send(5, button: true, acceleration: 2.1)
                send(2)
                check(engine.releasedCount == i, "show the click count immediately")
                send(6)
                if i < 4 { expect([], "no premature click action") }
            }
            send(26)
            expect([.clicks(n)], "run only the complete sequence")
        }
        check(abs(engine.lastImpact - 1.1) < 0.001, "impact subtracts rest")
        send(1, button: true)
        send(52)
        expect([], "bounce")
        send(5, button: true)
        send(7)
        time += 0.8
        send(50)
        expect([], "connection gap discards click")
        send(6, button: true)
        send(7)
        send(60, button: true)
        send(25)
        expect([.open], "hold suppresses previous click")
        engine.close(at: time)
        send(58, rotation: -90)
        check(
            engine.rotation != 0 && engine.travel == 0 && engine.fraction == 0,
            "idle tray motion cannot change levels")
        expect([], "idle turn sends no command")
        t.timeout = 4
        open()
        send(180)
        expect([], "volume remains visible before timeout")
        send(30)
        expect([.cancel], "volume closes after four seconds")
        for (items, degrees, reverse) in [(8, 30.0, false), (6, 45.0, true)] {
            t = Tuning(timeout: 4, step: degrees, reverse: reverse)
            engine.begin(at: time)
            var dial = VolumeMotion(initial: 0.5, items: items, step: 2)
            var moved = 0
            func turn(_ n: Int, _ rate: Double) {
                for _ in 0..<n {
                    send(1, rotation: rate)
                    dial.turn(engine.travel)
                    if case .move(let steps) = events.last { moved += steps }
                    events = []
                    let pointer = 0.5 + (Double(moved) + engine.fraction) / Double(items)
                    check(abs(dial.position - pointer) < 0.00001, "volume tracks the menu pointer every frame")
                }
            }
            turn(2, degrees)
            check(dial.position != 0.5 && dial.level == 50, "dot moves before the first audio step")
            turn(50, degrees)
            check(moved == (reverse ? -1 : 1), "same degrees per item and reverse setting")
            turn(52, -degrees)
            turn(10, 0)
            check(abs(dial.position - 0.5) < 0.00001, "direction change and stop")
            send(6, button: true)
            send(8)
            expect([.select], "click exits volume mode")
        }
        var dial = VolumeMotion(initial: 1, items: 8, step: 2)
        dial.turn(2)
        check(dial.position == 1 && dial.level == 100, "upper volume limit")
        dial.turn(-0.02)
        check(dial.position < 1 && dial.level == 100, "immediate counterclockwise travel from maximum")
        dial.turn(-3.98)
        check(abs(dial.position - 0.5) < 0.00001 && dial.level == 50, "half a wheel")
        dial.turn(-6)
        check(dial.position == 0 && dial.level == 0, "lower volume limit")
        dial.turn(0.8)
        check(dial.level == 10, "no overshoot to unwind")
        var coarse = VolumeMotion(initial: 0.023, items: 8, step: 5)
        coarse.turn(-0.2)
        check(coarse.level == 0, "exact zero even for an uneven last step")
        let writer = VolumeWriter()
        let started = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        var writes: [Int] = []
        writer.submit {
            writes.append(0)
            started.signal()
            precondition(resume.wait(timeout: .now() + 3) == .success, "UI blocked by audio driver")
        }
        check(started.wait(timeout: .now() + 3) == .success, "audio worker starts")
        let start = ProcessInfo.processInfo.systemUptime
        for i in 1...100 {
            writer.submit {
                writes.append(i)
                if i == 100 { finished.signal() }
            }
        }
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        resume.signal()
        check(finished.wait(timeout: .now() + 3) == .success, "worker drains final target")
        check(writes == [0, 100], "only first and last targets applied during a blocked write")
        print("Queued 100 levels in \(elapsed) ms while driver was blocked. Writes: \(writes)")
        check(AppOptions.isNewer("v1.10.0", than: "1.9.9"), "version ordering")
        check(!AppOptions.isNewer("v2.0.0-rc", than: "1.0.0"), "ignore prereleases")
        var p = Preferences()
        check(
            p.actions.map(\.kind) == [
                .volume, .play, .brightness, .next, .previous, .shortcut, .shortcut, .shortcut,
            ], "one compact wheel")
        check((1...4).compactMap { p.binding($0)?.kind } == [.play, .next, .previous, .volume], "click order")
        let fixture = "Example (test) (7250ee04-5fc0-4157-a8c6-612b74abe8d8)\nBad (unknown)"
        let rows = Shortcut.parse(fixture)
        check(rows.count == 1 && rows.first?.name == "Example (test)", "parse Shortcuts identities")
        p.actions[5].choose(rows[0])
        check(p.actions[5].valid && p.actions[5].name == rows[0].name, "import name")
        p.actions[5].name = "Custom"
        p.actions[5].symbol = "bolt.fill"
        p.actions[5].choose(Shortcut(name: "Renamed", id: rows[0].id))
        check(p.actions[5].name == "Custom" && p.actions[5].icon == "bolt.fill", "keep custom label and icon")
        p.clicks[2] = p.actions[5].id
        p.actions.swapAt(1, 5)
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let old = Data(
            #"{"actions":[{"kind":"App or file","name":"Finder"},{"kind":"Apple Shortcut","target":"Task","name":"Example"}],"step":40,"reverse":true}"#
                .utf8)
        store.set(old, forKey: "settings")
        let upgraded = Preferences.load(store)
        check(
            upgraded.reverse && upgraded.step == 40 && upgraded.actions[5].target == "Task",
            "restore custom shortcuts")
        p.save(store)
        let restored = Preferences.load(store)
        check(
            restored.actions == p.actions && restored.binding(3)?.shortcutID == rows[0].id,
            "saved binding survives reorder")
        check(store.data(forKey: "settings") == old, "keep old config for rollback")
        print("\(count) checks passed")
    }
}
