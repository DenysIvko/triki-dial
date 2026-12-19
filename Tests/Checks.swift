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
        check(Media.change(0.99, steps: 2, percent: 2) == 1, "upper volume limit")
        check(Media.change(0.01, steps: -1, percent: 2) == 0, "lower volume limit")
        t = Tuning(timeout: 4, step: Media.degreesPerStep)
        engine.begin(at: time)
        var volume: Float = 0
        func turnDial(_ degrees: Double, to target: Float) {
            send(52, rotation: degrees)
            for event in events {
                guard case .move(let steps) = event else { preconditionFailure("unexpected volume event") }
                volume = Media.change(volume, steps: steps, percent: 2)
            }
            events = []
            check(volume == target, "turn \(degrees) degrees to \(target), got \(volume)")
        }
        turnDial(180, to: 0.5)
        turnDial(180, to: 1)
        turnDial(72, to: 1)
        turnDial(-360, to: 0)
        turnDial(-72, to: 0)
        turnDial(36, to: 0.1)
        send(6, button: true)
        send(8)
        expect([.select], "click exits volume mode")
        check(Media.change(0.023, steps: -1, percent: 2) == 0, "displayed zero sets exact zero")
        check(AppOptions.isNewer("v1.10.0", than: "1.9.9"), "version ordering")
        check(!AppOptions.isNewer("v2.0.0-rc", than: "1.0.0"), "ignore prereleases")
        var p = Preferences()
        check(p.actions[0].kind == .volume && p.actions[1].kind == .play, "default media actions")
        check(p.actions[0].displayName == "Głośność" && p.actions[0].name == "Volume", "localized volume label")
        check(p.actions[1].forEditing.name == "Odtwórz/pauza", "localized editor label")
        check(p.actions[1].forEditing.id == p.actions[1].id, "editing preserves quick action ID")
        check(p.actions[6].displayName == "Kalkulator", "localized app label")
        check(Action(name: "Moja muzyka", kind: .play).displayName == "Moja muzyka", "preserve custom names")
        check(Action(name: "Volume", kind: .web).displayName == "Volume", "label depends on action kind")
        check(
            try! JSONDecoder().decode(Kind.self, from: Data(#""Play/Pause""#.utf8)) == .play,
            "read existing action type")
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
