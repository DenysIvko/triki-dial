import AppKit
import AudioToolbox
import CoreAudio

// One system write at a time. While it runs, only the newest target matters.
final class VolumeWriter {
    private let queue = DispatchQueue(label: "local.triki.dial.volume", qos: .userInitiated)
    private let lock = NSLock()
    private var running = false
    private var pending: (() -> Void)?

    func submit(_ write: @escaping () -> Void) {
        let start = lock.withLock {
            pending = write
            if running { return false }
            running = true
            return true
        }
        if start {
            queue.async { [self] in
                while let write = takeNext() { write() }
            }
        }
    }

    private func takeNext() -> (() -> Void)? {
        lock.withLock {
            guard let write = pending else {
                running = false
                return nil
            }
            pending = nil
            return write
        }
    }
}

enum Media {
    private static func defaultOutput() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
                == noErr
        else { return nil }
        return device
    }

    // Read once on entry. Don't accumulate deltas from a stale or rounded hardware reading.
    struct Output {
        let session = UUID()
        let initial: Float
        let device: AudioDeviceID
        let address: AudioObjectPropertyAddress

        func set(_ level: Int) -> Bool {
            guard defaultOutput() == device else { return false }
            var property = address
            var amount = Float(level) / 100
            return AudioObjectSetPropertyData(
                device, &property, 0, nil, UInt32(MemoryLayout.size(ofValue: amount)), &amount) == noErr
        }
    }

    static func output() -> Output? {
        guard let device = defaultOutput() else { return nil }
        var address = AudioObjectPropertyAddress(
            mSelector: 0, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            address.mSelector = selector
            var writable = DarwinBoolean(false)
            var amount: Float = 0
            var size = UInt32(MemoryLayout.size(ofValue: amount))
            guard AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue,
                AudioObjectGetPropertyData(device, &address, 0, nil, &size, &amount) == noErr, amount.isFinite
            else { continue }
            return Output(initial: amount, device: device, address: address)
        }
        return nil
    }

    static func key(_ code: Int) -> String? {
        guard CGPreflightPostEventAccess() else {
            _ = CGRequestPostEventAccess()
            return "Allow Triki Dial in Accessibility"
        }
        // System-defined media key, play, next or previous, down and up.
        let events = [0xA, 0xB].compactMap { state in
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: (code << 16) | (state << 8), data2: -1)?.cgEvent
        }
        guard events.count == 2 else { return "Could not send media key" }
        events.forEach { $0.post(tap: .cghidEventTap) }
        return nil
    }
}

// Resolve the optional macOS display service at runtime. Third-party monitors
// may have no software brightness control. Never substitute volume on failure.
struct LevelOutput {
    let session = UUID()
    let initial: Float
    let brightness: Bool
    let set: (Int) -> Bool

    static func open(brightness: Bool) -> LevelOutput? {
        if !brightness {
            guard let audio = Media.output() else { return nil }
            return LevelOutput(initial: audio.initial, brightness: false, set: audio.set)
        }
        let display = CGMainDisplayID()
        guard let service = displayService,
            let get = dlsym(service, "DisplayServicesGetBrightness"),
            let put = dlsym(service, "DisplayServicesSetBrightness")
        else { return nil }
        let read = unsafeBitCast(get, to: ReadBrightness.self)
        let write = unsafeBitCast(put, to: SetBrightness.self)
        var initial: Float = 0
        guard read(display, &initial) == 0, (0...1).contains(initial) else { return nil }
        return LevelOutput(initial: initial, brightness: true) { level in
            CGMainDisplayID() == display && write(display, Float(level) / 100) == 0
        }
    }

    private typealias ReadBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let displayService = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
}
