@preconcurrency import AVFoundation
import CoreAudio
import ScreenGuide

/// Records the default input in the recognizer's format. Buffers live in memory only.
///
/// `AVCaptureSession` rather than `AVAudioEngine`: a tap with a stale format raises an Objective-C exception
/// when the input device changes, which Swift cannot catch.
final class ScreenGuideMicrophone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    // Safe: the session is configured in `init` and afterwards used only on `queue`, as are the callbacks.
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "onlyswitch.screenguide.microphone", qos: .userInitiated)
    private let format: AVAudioFormat
    private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void
    private let onFailure: @Sendable (ScreenGuideVoiceFailure) -> Void
    private var observers: [any NSObjectProtocol] = []

    init(
        format: AVAudioFormat, onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
        onFailure: @escaping @Sendable (ScreenGuideVoiceFailure) -> Void
    ) throws {
        guard let device = AVCaptureDevice.default(for: .audio) else { throw ScreenGuideVoiceFailure.noInput }
        guard !Self.isDefaultInputMuted() else { throw ScreenGuideVoiceFailure.microphoneMuted }
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            throw ScreenGuideVoiceFailure.noInput
        }
        self.format = format
        self.onBuffer = onBuffer
        self.onFailure = onFailure
        super.init()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = format.settings
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { throw ScreenGuideVoiceFailure.recordingFailed }
        session.addInput(input)
        session.addOutput(output)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: device, queue: nil) { _ in
                onFailure(.deviceChanged)
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { _ in
                onFailure(.recordingFailed)
            },
        ]
    }

    func start() { queue.async { self.session.startRunning() } }

    /// Returns after the last buffer has been delivered.
    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.observers.forEach(NotificationCenter.default.removeObserver)
                self.observers = []
                self.session.stopRunning()
                // Buffers that arrived while stopping are already waiting on this queue.
                self.queue.async { continuation.resume() }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = Self.pcmBuffer(sampleBuffer, format: format) else { return onFailure(.recordingFailed) }
        if buffer.frameLength > 0 { onBuffer(buffer) }
    }

    /// Nil when the samples are not in the expected format.
    static func pcmBuffer(_ sample: CMSampleBuffer, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let description = CMSampleBufferGetFormatDescription(sample) else { return nil }
        let actual = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard actual.sampleRate == format.sampleRate, actual.channelCount == format.channelCount,
              actual.commonFormat == format.commonFormat,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(frames, 1)) else { return nil }
        buffer.frameLength = frames
        guard frames == 0 || CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList
        ) == noErr else { return nil }
        return buffer
    }

    /// Mute Mic sets the input volume to 0; headsets and Control Center use the mute property.
    static func isDefaultInputMuted() -> Bool {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
        else { return false }
        address.mScope = kAudioDevicePropertyScopeInput
        address.mSelector = kAudioDevicePropertyMute
        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr, muted != 0 { return true }
        address.mSelector = kAudioDevicePropertyVolumeScalar
        var volume = Float32(1)
        size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr && volume == 0
    }
}
