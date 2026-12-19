import AppKit
import AudioToolbox
import CoreAudio

enum Media {
    // Fifty detents per turn cover 0 to 100 at the default 2% step.
    static let degreesPerStep = 360.0 / 50

    static func change(_ old: Float, steps: Int, percent: Int) -> Float {
        let level = Int((old * 100).rounded()) + steps * percent
        return Float(min(100, max(0, level))) / 100
    }

    // Use the active endpoint's virtual main control, retaining stereo balance and mute.
    static func volume(steps: Int = 0, percent: Int = 2) -> Float? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
                == noErr
        else { return nil }
        address.mScope = kAudioDevicePropertyScopeOutput
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            address.mSelector = selector
            var writable = DarwinBoolean(false)
            var amount: Float = 0
            size = UInt32(MemoryLayout.size(ofValue: amount))
            guard AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue,
                AudioObjectGetPropertyData(device, &address, 0, nil, &size, &amount) == noErr, amount.isFinite
            else { continue }
            if steps != 0 {
                amount = change(amount, steps: steps, percent: percent)
                guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &amount) == noErr else {
                    return nil
                }
            }
            return amount
        }
        return nil
    }

    static func playPause() -> String? {
        guard CGPreflightPostEventAccess() else {
            _ = CGRequestPostEventAccess()
            return "Zezwól na dostęp w ustawieniach dostępności"
        }
        // System-defined media key, NX_KEYTYPE_PLAY (16), down and up.
        let events = [0xA, 0xB].compactMap { state in
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: (16 << 16) | (state << 8), data2: -1)?.cgEvent
        }
        guard events.count == 2 else { return "Nie udało się wysłać polecenia" }
        events.forEach { $0.post(tap: .cghidEventTap) }
        return nil
    }
}
