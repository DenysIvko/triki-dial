import Foundation
import simd

struct Tuning {
    var hold = 1.0
    var timeout = 18.0
    var step = 30.0
    var reverse = false
    var flipToCancel = true
    var impactThreshold = 0.9
    var quickSingle = false
    var direct = false
    var alternate = false
    var talk = false
    var quickImpact = false
    var quickDouble = false
}

enum Gesture: Equatable {
    case open
    case move(Int)
    case select, cancel, singleClick, doubleClick, strongClick, talkStart, talkStop
    case direct(Double, pressed: Bool)
}

// Keep the gesture recognizer independent of UI, Bluetooth and action execution.
// Button timing uses monotonic time. Integration uses the sensor period because
// multiple frames can share one delivery timestamp.
struct Gestures {
    private(set) var showing = false
    private(set) var held = 0.0
    private(set) var lastImpact = 0.0
    private(set) var fraction = 0.0
    // Signed travel in wheel items for this sample, including sub-step motion.
    private(set) var travel = 0.0
    private(set) var pressed = false
    private(set) var consumed = false
    private var candidateAt = 0.0
    private var changes = 0
    private var pressAt = 0.0
    private var lastTime: Double?
    private var lastClick: Double?
    private var disabledUntil = 0.0
    private var turnAfter = 0.0
    private var impact = 0.0
    private var previousImpulse = 0.0
    private var gravity = SIMD3<Double>.zero
    private var bias = SIMD3<Double>.zero
    private var face = 0.0
    private var flippedAt: Double?
    private var lastInteraction = 0.0
    private var pendingRate = 0.0
    private var turning = false
    private var idleDistance = 0.0
    private var lastSpin = -1.0
    private var engaged = false
    private var talking = false
    private(set) var movedWhilePressed = false
    var waitingForClick: Bool { lastClick != nil }

    private mutating func resetSpin() {
        pendingRate = 0
        idleDistance = 0
        engaged = false
        movedWhilePressed = false
    }

    private mutating func spin(_ s: Sample, _ t: Tuning, _ impulse: Double) -> Double {
        let v = s.gyro - bias
        guard abs(gravity.z) > 0.42, impulse < 0.55 else {
            pendingRate = 0
            return 0
        }
        let z = simd_dot(v, simd_normalize(gravity))
        guard abs(z) > 5, abs(z) > simd_length(v) * 0.56 else {
            pendingRate = 0
            return 0
        }
        let rate = t.reverse ? z : -z
        defer { pendingRate = rate }
        guard pendingRate * rate > 0 else {
            turning = false
            return 0
        }
        let degrees = (rate + (turning ? 0 : pendingRate)) / 52
        turning = true
        return degrees / max(1, t.step)
    }

    private mutating func directTurn(_ s: Sample, _ t: Tuning, _ impulse: Double, _ time: Double) -> Gesture? {
        guard time >= disabledUntil, time >= turnAfter, !pressed || (t.alternate && held > 0.08) else {
            return nil
        }
        if time - lastSpin > 0.22 {
            idleDistance = 0
            engaged = false
            pendingRate = 0
        }
        let d = spin(s, t, impulse)
        // Keep the first candidate sample until the second confirms direction.
        if pendingRate != 0 { lastSpin = time }
        guard d != 0 else { return nil }
        if !engaged {
            idleDistance += d
            guard abs(idleDistance * t.step) >= (pressed ? 12 : 8) else { return nil }
            engaged = true
            lastClick = nil
            if pressed { movedWhilePressed = true }
            return .direct(idleDistance, pressed: pressed)
        }
        return .direct(d, pressed: pressed)
    }

    mutating func begin(at now: Double) {
        resetSpin()
        showing = true
        face = abs(gravity.z) > 0.5 ? gravity.z : 0
        flippedAt = nil
        lastInteraction = now
        lastClick = nil
        fraction = 0
        pendingRate = 0
        if pressed { consumed = true }
    }

    mutating func close(at now: Double) {
        resetSpin()
        talking = false
        showing = false
        lastClick = nil
        disabledUntil = now + 0.45
        fraction = 0
        if pressed { consumed = true }
    }

    // Keep the 90 ms mechanical release guard, skip the longer post-action lockout.
    mutating func armDial(at now: Double) {
        disabledUntil = now
    }

    mutating func feed(_ s: Sample, at time: Double, tuning t: Tuning) -> Gesture? {
        travel = 0
        let gap = lastTime.map { time - $0 } ?? 0
        if gap > 0.45 {
            let wasOpen = showing || talking
            self = Gestures()
            lastTime = time
            disabledUntil = time + 0.5
            if wasOpen { return .cancel }
        }
        if lastTime == nil { disabledUntil = time + 0.6 }
        lastTime = time
        let strength = simd_length(s.accel)
        let impulse = abs(strength - 1)
        if impulse < 0.25 {
            let unit = s.accel / strength
            gravity = simd_length(gravity) < 0.1 ? unit : gravity * 0.86 + unit * 0.14
        }
        if simd_length(s.gyro) < 4 && impulse < 0.08 {
            bias = bias * 0.975 + s.gyro * 0.025
        }

        if !pressed && !s.down, let first = lastClick, time - first >= 0.36 {
            lastClick = nil
            if t.quickSingle { return .singleClick }
        }
        // Two consecutive samples reject mechanical bounce. Include the sample
        // just before contact in the acceleration peak.
        defer { previousImpulse = impulse }
        if s.down || pressed { impact = max(impact, impulse) }
        if s.down != pressed {
            if changes == 0 {
                candidateAt = time
                if s.down { impact = max(previousImpulse, impulse) }
            }
            changes += 1
            if changes < 2 { return nil }
            changes = 0
            pressed = s.down
            if pressed {
                pressAt = candidateAt
                consumed = false
                lastInteraction = time
                resetSpin()
            } else {
                let turned = movedWhilePressed
                resetSpin()
                lastImpact = impact
                let duration = candidateAt - pressAt
                held = 0
                turnAfter = time + 0.09
                if talking {
                    talking = false
                    lastClick = nil
                    return .talkStop
                }
                if turned {
                    consumed = false
                    lastClick = nil
                    return nil
                }
                guard !consumed else {
                    consumed = false
                    lastInteraction = time
                    return nil
                }
                if showing {
                    close(at: time)
                    return duration < 1 ? .select : .cancel
                }
                if duration >= t.hold {
                    begin(at: time)
                    return .open
                }
                guard duration < 0.60, pressAt >= disabledUntil else {
                    lastClick = nil
                    return nil
                }
                if t.quickImpact && impact >= t.impactThreshold {
                    close(at: time)
                    return .strongClick
                }
                if t.quickDouble, let first = lastClick, pressAt - first < 0.36 {
                    close(at: time)
                    return .doubleClick
                }
                if !t.quickDouble && !t.talk && t.quickSingle { return .singleClick }
                if t.quickDouble || t.talk || t.quickSingle { lastClick = time }
                return nil
            }
        } else {
            changes = 0
        }

        if pressed {
            held = time - pressAt
            guard !consumed, !talking else { return nil }
            if !showing, t.talk, let first = lastClick, pressAt - first < 0.36, held >= 0.30 {
                talking = true
                lastClick = nil
                return .talkStart
            }
            if !showing, lastClick == nil, held < t.hold || movedWhilePressed {
                if let event = directTurn(s, t, impulse, time) { return event }
                if movedWhilePressed { return nil }
            }
            if !showing && held >= t.hold {
                begin(at: time)
                return .open
            }
            if showing && held >= 1 {
                close(at: time)
                return .cancel
            }
            return nil
        }
        guard showing else { return t.direct ? directTurn(s, t, impulse, time) : nil }
        if time - lastInteraction > t.timeout {
            close(at: time)
            return .cancel
        }
        if t.flipToCancel && face * gravity.z < -0.40 {
            if flippedAt == nil { flippedAt = time }
            if time - (flippedAt ?? time) > 0.24 {
                close(at: time)
                return .cancel
            }
            return nil
        }
        flippedAt = nil
        guard time > turnAfter else {
            pendingRate = 0
            return nil
        }
        travel = spin(s, t, impulse)
        guard travel != 0 else { return nil }
        lastInteraction = time
        fraction += travel
        if abs(fraction) >= 0.68 {
            let steps = Int(fraction.rounded())
            fraction -= Double(steps)
            return .move(steps)
        }
        return nil
    }
}

func visibleItems(_ count: Int, at index: Int) -> Int {
    min(count - index / 8 * 8, 8)
}

// Keep the pointer continuous even when the audio endpoint updates in coarse steps.
struct VolumeMotion {
    private(set) var position: Double
    private(set) var level: Int
    let items: Int
    let step: Int

    init(initial: Float, items: Int, step: Int) {
        position = min(1, max(0, Double(initial)))
        level = Int((position * 100).rounded())
        self.items = items
        self.step = max(1, step)
    }

    mutating func turn(_ travel: Double) {
        position = min(1, max(0, position + travel / Double(items)))
        let delta = position * 100 - Double(level)
        if position <= 0.000001 {
            level = 0
        } else if position >= 0.999999 {
            level = 100
        } else {
            let steps = Int((abs(delta) + 0.000001) / Double(step))
            level += (delta < 0 ? -1 : 1) * steps * step
        }
    }
}
