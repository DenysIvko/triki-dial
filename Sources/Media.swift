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

    static func playPause() -> String? { key(16) }

    static func key(_ code: Int) -> String? {
        guard CGPreflightPostEventAccess() else {
            _ = CGRequestPostEventAccess()
            return "Allow Triki Dial in Accessibility"
        }
        // System-defined media key, NX_KEYTYPE_PLAY (16), down and up.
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

extension Media {
    static func toggleMic() -> (message: String, icon: String) {
        var prop = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: 0)
        var id: UInt32 = 0
        var size: UInt32 = 4
        var muted: UInt32 = 0
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size, &id) == 0
        else { return ("No default input", "exclamationmark.triangle") }
        prop.mSelector = kAudioDevicePropertyMute
        prop.mScope = kAudioDevicePropertyScopeInput
        guard AudioObjectGetPropertyData(id, &prop, 0, nil, &size, &muted) == 0 else {
            return ("This microphone has no mute switch", "exclamationmark.triangle")
        }
        muted = muted == 0 ? 1 : 0
        guard AudioObjectSetPropertyData(id, &prop, 0, nil, size, &muted) == 0 else {
            return ("Cannot change microphone mute", "exclamationmark.triangle")
        }
        return muted == 1 ? ("Microphone muted", "mic.slash.fill") : ("Microphone on", "mic.fill")
    }

    static func speakers() -> [(String, AudioDeviceID)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == 0, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == 0 else { return [] }
        return ids.compactMap { id in
            var check = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice, mScope: kAudioDevicePropertyScopeOutput,
                mElement: 0)
            var flag: UInt32 = 0
            var bytes: UInt32 = 4
            guard AudioObjectGetPropertyData(id, &check, 0, nil, &bytes, &flag) == 0, flag == 1 else { return nil }
            var label: Unmanaged<CFString>?
            var name = AudioObjectPropertyAddress(
                mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
            bytes = UInt32(MemoryLayout.size(ofValue: label))
            guard AudioObjectGetPropertyData(id, &name, 0, nil, &bytes, &label) == 0, let label else { return nil }
            return (label.takeRetainedValue() as String, id)
        }
    }
    static func switchTo(_ device: AudioDeviceID) -> Bool {
        var id = device
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: 0)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, 4, &id) == 0
    }
}
