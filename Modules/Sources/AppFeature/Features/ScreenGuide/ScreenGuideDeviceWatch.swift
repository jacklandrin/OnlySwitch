import CoreAudio
import Foundation

/// Tells when the default microphone or loudspeaker becomes another one.
final class ScreenGuideDeviceWatch: Sendable {
    private static let selectors = [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice]
    private let queue = DispatchQueue(label: "onlyswitch.screenguide.devices")
    /// A block from the beginning: a closure would become a new one with each call, and could not be removed again.
    private let onChange: @convention(block) @Sendable (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = { _, _ in onChange() }
        for selector in Self.selectors {
            var address = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, self.onChange)
        }
    }

    deinit {
        for selector in Self.selectors {
            var address = Self.address(selector)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, onChange)
        }
    }

    /// Both devices together, because the echo depends on both.
    static func route() -> String { selectors.map { String(device($0)) }.joined(separator: "/") }

    /// From 0 to 1. A loudspeaker that does not tell counts as loud.
    static func outputVolume() -> Float {
        let output = device(kAudioHardwarePropertyDefaultOutputDevice)
        if let isMuted: UInt32 = value(of: output, kAudioDevicePropertyMute, 0, 0), isMuted != 0 { return 0 }
        // Some have a volume for both sides together, others one for each.
        let volumes = (0...2).compactMap { value(of: output, kAudioDevicePropertyVolumeScalar, $0, Float(0)) }
        return volumes.max() ?? 1
    }

    private static func device(_ selector: AudioObjectPropertySelector) -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size), address = address(selector)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private static func value<Value: BitwiseCopyable>(
        of device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement, _ initial: Value
    ) -> Value? {
        var value = initial, size = UInt32(MemoryLayout<Value>.size)
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
