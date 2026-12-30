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
        for configured in [false, true] {
            for prompted in [false, true] {
                for enabled in [false, true] {
                    check(ProductAnalytics.canCapture(configured: configured, prompted: prompted, enabled: enabled) == (configured && prompted && enabled), "analytics requires explicit consent")
                }
            }
        }
        let props = ProductAnalytics.properties(version: "test", kind: .web, trigger: .wheel, result: .accepted)
        check(props["action_kind"] as? String == "website" && props["trigger"] as? String == "wheel", "analytics category only")
        check(Set(props.keys) == Set(["product", "platform", "app_version", "$process_person_profile", "$geoip_disable", "$ip", "action_kind", "trigger", "result"]), "analytics allowlist")
        check(props["$process_person_profile"] as? Bool == false && props["$geoip_disable"] as? Bool == true, "anonymous analytics")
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
        var practice = Practice()
        func exercise(_ event: Gesture, count: Int = 8, pressed: Bool = false) {
            practice.apply(event, count: count, pressed: pressed)
        }
        exercise(.select)
        exercise(.strongClick)
        exercise(.doubleClick)
        check(practice.stage == .ready, "Practice ignores unmatched selections and shortcuts")
        exercise(.open, pressed: true)
        check(practice.stage == .opened && practice.release, "Prompt for release after opening")
        exercise(.select)
        check(practice.stage == .missed, "Multi-item practice teaches turning before selection")
        exercise(.open)
        exercise(.move(-1))
        check(practice.stage == .turned && practice.index == 7, "Practice wraps counterclockwise")
        exercise(.cancel)
        exercise(.select)
        check(practice.stage == .cancelled && practice.index == 0, "Cancellation discards practice progress")
        exercise(.open)
        exercise(.move(9))
        exercise(.select)
        exercise(.open)
        check(practice.stage == .selected && practice.index == 1, "A real selection persists until exit or restart")
        practice = Practice()
        exercise(.open, count: 1)
        exercise(.select, count: 1)
        check(practice.stage == .selected && practice.index == 0, "Single-item practice needs no turn")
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
        send(15)
        send(7, button: true, acceleration: 3)
        send(6)
        send(7, button: true)
        send(26)
        expect([], "quick actions default off")
        t.quickDouble = true
        t.quickImpact = true
        send(6, button: true)
        send(8)
        send(6, button: true)
        send(26)
        expect([.doubleClick], "double")
        send(6, button: true, acceleration: 2.1)
        send(26)
        expect([.strongClick], "strong")
        check(abs(engine.lastImpact - 1.1) < 0.001, "impact subtracts rest")
        send(1, button: true)
        send(52)
        expect([], "bounce")

        t.timeout = 4
        open()
        send(180)
        expect([], "volume remains visible before timeout")
        send(30)
        expect([.cancel], "volume closes after four seconds")
        check(visibleItems(14, at: 9) == 6, "use the current page of the wheel")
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
        check(p.actions[0].kind == .volume && p.actions[1].kind == .play, "default media actions")
        check(p.actions.allSatisfy(\.valid), "starter apps installed")
        p.actions.append(Action(name: "Single test", kind: .shortcut, target: "One task"))
        p.doubleID = p.actions.last!.id
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
        check(p.actions == restored.actions && p.doubleID == restored.doubleID, "preferences round trip")
        check(!Action(name: "Bad", kind: .web, target: "file:///etc").valid, "inappropriate web target")
        check(Action(name: "Example", kind: .web, target: "https://example.com").valid, "website")
        print("\(count) checks passed")
    }
}
