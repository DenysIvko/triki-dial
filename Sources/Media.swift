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

    static func playPause() -> String? {
        guard CGPreflightPostEventAccess() else {
            _ = CGRequestPostEventAccess()
            return "Allow Triki Dial in Accessibility"
        }
        // System-defined media key, NX_KEYTYPE_PLAY (16), down and up.
        let events = [0xA, 0xB].compactMap { state in
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: (16 << 16) | (state << 8), data2: -1)?.cgEvent
        }
        guard events.count == 2 else { return "Could not send media key" }
        events.forEach { $0.post(tap: .cghidEventTap) }
        return nil
    }
}
