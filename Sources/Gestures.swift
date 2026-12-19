import Foundation
import simd

struct Tuning {
    var hold = 1.0
    var timeout = 18.0
    var step = 30.0
    var reverse = false
    var flipToCancel = true
}

enum Gesture: Equatable {
    case open
    case move(Int)
    case select, cancel
    case clicks(Int)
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
    private(set) var clickCount = 0
    private(set) var releasedCount = 0
    private(set) var rotation = 0.0
    private mutating func clearClicks() {
        lastClick = nil
        clickCount = 0
    }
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

    mutating func begin(at now: Double) {
        showing = true
        face = abs(gravity.z) > 0.5 ? gravity.z : 0
        flippedAt = nil
        lastInteraction = now
        clearClicks()
        fraction = 0
        pendingRate = 0
        if pressed { consumed = true }
    }

    mutating func close(at now: Double) {
        showing = false
        clearClicks()
        disabledUntil = now + 0.45
        fraction = 0
        if pressed { consumed = true }
    }

    mutating func feed(_ s: Sample, at time: Double, tuning t: Tuning) -> Gesture? {
        travel = 0
        rotation = 0
        releasedCount = 0
        let gap = lastTime.map { time - $0 } ?? 0
        if gap > 0.45 {
            let wasOpen = showing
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

        // Preview each release in the tray. Commit only the longest click sequence.
        if !pressed, !s.down, let lastClick, time - lastClick >= 0.36 {
            let count = clickCount
            clearClicks()
            return .clicks(count)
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
                pendingRate = 0
            } else {
                lastImpact = impact
                let duration = candidateAt - pressAt
                held = 0
                turnAfter = time + 0.09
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
                    clearClicks()
                    return nil
                }
                if let lastClick, pressAt - lastClick >= 0.36 { clearClicks() }
                clickCount += 1
                releasedCount = clickCount
                if clickCount == 4 {
                    close(at: time)
                    return .clicks(4)
                }
                lastClick = time
                return nil
            }
        } else {
            changes = 0
        }

        if pressed {
            held = time - pressAt
            guard !consumed else { return nil }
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
        if showing && time - lastInteraction > t.timeout {
            close(at: time)
            return .cancel
        }
        if showing && t.flipToCancel && face * gravity.z < -0.40 {
            if flippedAt == nil { flippedAt = time }
            if time - (flippedAt ?? time) > 0.24 {
                close(at: time)
                return .cancel
            }
            return nil
        }
        flippedAt = nil
        guard time > turnAfter, abs(gravity.z) > 0.42, impulse < 0.55 else {
            pendingRate = 0
            return nil
        }
        let spin = s.gyro - bias
        let z = simd_dot(spin, simd_normalize(gravity))
        guard abs(z) > 5, abs(z) > simd_length(spin) * 0.56 else {
            pendingRate = 0
            return nil
        }
        // Require two consistent samples before counting a turn, so a single
        // sharp jolt cannot move the selection. Clockwise is positive in the UI.
        let rate = (t.reverse ? z : -z)
        if pendingRate * rate <= 0 {
            pendingRate = rate
            turning = false
            return nil
        }
        rotation = (rate + (turning ? 0 : pendingRate)) / (52 * t.step)
        pendingRate = rate
        turning = true
        // Idle motion only animates the tray. It cannot reach a level writer.
        guard showing else { return nil }
        lastInteraction = time
        travel = rotation
        fraction += travel
        if abs(fraction) >= 0.68 {
            let steps = Int(fraction.rounded())
            fraction -= Double(steps)
            return .move(steps)
        }
        return nil
    }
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
