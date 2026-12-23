import AudioVisualizer
import CoreAudio
import Foundation

/// A private, input-only aggregate. No hardware subdevices, output routing or playback changes.
@available(macOS 14.4, *)
final class MusicProcessTap: Sendable {
    private let tap: AudioObjectID
    private let device: AudioObjectID
    private let proc: AudioDeviceIOProcID
    private let analysis: PlaybackSpectrumTap

    nonisolated init?(processes: [UInt32], onFrame: @escaping @Sendable (SpectrumFrame) -> Void) {
        guard !processes.isEmpty, !processes.contains(kAudioObjectUnknown) else { return nil }
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.isPrivate = true
        description.muteBehavior = .unmuted
        description.name = "OnlySwitch Music"
        var tapID = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tapID) == noErr,
              tapID != kAudioObjectUnknown else { return nil }
        var ready = false
        defer { if !ready { AudioHardwareDestroyProcessTap(tapID) } }
        guard !Task.isCancelled,
              let uid = SystemAudioMixer.stringProperty(kAudioTapPropertyUID, of: tapID) else { return nil }
        let configuration: [String: Any] = [
            kAudioAggregateDeviceNameKey: description.name,
            kAudioAggregateDeviceUIDKey: "com.onlyswitch.visualizer.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            // Do not block AudioDeviceStart waiting for a player that may have paused.
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: uid]]
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(configuration as CFDictionary, &aggregate) == noErr,
              aggregate != kAudioObjectUnknown else { return nil }
        defer { if !ready { AudioHardwareDestroyAggregateDevice(aggregate) } }
        let analyzer = PlaybackSpectrumTap(onFrame: onFrame)
        guard let rate = SystemAudioMixer.stereoInputFormat(aggregate)?.mSampleRate,
              (1...768_000).contains(rate),
              let writer = analyzer.makeProcessWriter(sampleRate: rate) else { return nil }
        var procID: AudioDeviceIOProcID?
        guard AudioDeviceCreateIOProcIDWithBlock(&procID, aggregate, nil, writer) == noErr,
              let procID else { return nil }
        guard !Task.isCancelled, AudioDeviceStart(aggregate, procID) == noErr else {
            AudioDeviceDestroyIOProcID(aggregate, procID)
            return nil
        }
        tap = tapID
        device = aggregate
        proc = procID
        analysis = analyzer
        ready = true
        analyzer.setEnabled(true)
    }

    deinit {
        analysis.invalidate()
        AudioDeviceStop(device, proc)
        AudioDeviceDestroyIOProcID(device, proc)
        AudioHardwareDestroyAggregateDevice(device)
        AudioHardwareDestroyProcessTap(tap)
    }
}
