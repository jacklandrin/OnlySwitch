import AudioToolbox
import os
import ScreenGuide

/// Samples between an audio thread and the rest. Memory is taken once, because an audio thread must not wait for it.
final class ScreenGuideSampleRing: @unchecked Sendable {
    // Safe: everything is read and written with the lock held, and only for the time of a copy.
    private let lock = OSAllocatedUnfairLock()
    private let samples: UnsafeMutableBufferPointer<Float>
    private var start = 0, length = 0
    private var energy: Float = 0, counted = 0

    init(capacity: Int) {
        samples = .allocate(capacity: capacity)
        samples.initialize(repeating: 0)
    }

    deinit { samples.deallocate() }

    var count: Int { lock.withLockUnchecked { length } }

    func clear() { lock.withLockUnchecked { start = 0; length = 0 } }

    /// Returns how many fitted in.
    @discardableResult func write(_ source: UnsafePointer<Float>, count: Int) -> Int {
        lock.withLockUnchecked {
            let count = min(count, samples.count - length)
            for index in 0..<count { samples[(start + length + index) % samples.count] = source[index] }
            length += count
            return count
        }
    }

    /// Fills what is missing with silence. Returns how many there were.
    @discardableResult func read(_ target: UnsafeMutablePointer<Float>, count: Int) -> Int {
        lock.withLockUnchecked {
            let available = min(count, length)
            for index in 0..<count {
                let value = index < available ? samples[(start + index) % samples.count] : 0
                target[index] = value
                energy += value * value
            }
            counted += count
            start = (start + available) % samples.count
            length -= available
            return available
        }
    }

    /// Of all that was read since the last call.
    func takeLevel() -> Float {
        lock.withLockUnchecked {
            defer { energy = 0; counted = 0 }
            return ScreenGuideEchoMeter.level(energy: energy, count: counted)
        }
    }
}

/// The system's voice processing: it plays Skywalk's voice and takes that out of what the default microphone hears.
///
/// The audio unit itself rather than `AVAudioEngine`, whose taps raise Objective-C exceptions when a device changes.
final class ScreenGuideDuplexUnit: @unchecked Sendable {
    // Safe: `unit` and `scratch` are set in `init`; afterwards only the input thread uses `scratch`. `isStopped` has its lock.
    static let sampleRate: Double = 24_000
    let played = ScreenGuideSampleRing(capacity: Int(sampleRate) * 2)
    let heard = ScreenGuideSampleRing(capacity: Int(sampleRate) * 2)
    private let unit: AudioUnit
    private static let maximumFrames = 8192
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: maximumFrames)
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    init() throws {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_VoiceProcessingIO,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
        )
        var instance: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &description), AudioComponentInstanceNew(component, &instance) == noErr,
              let instance else {
            scratch.deallocate()
            throw ScreenGuideVoiceFailure.recordingFailed
        }
        unit = instance
        // From here on `deinit` cleans up.
        try configure()
    }

    deinit {
        stop()
        scratch.deallocate()
    }

    /// Closes the microphone, whoever still holds this object. Call it before letting go, so that it never ends on an audio thread.
    func stop() {
        guard isStopped.withLock({ isStopped in defer { isStopped = true }; return !isStopped }) else { return }
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
    }

    private func configure() throws {
        let microphone: AudioUnitElement = 1, speaker: AudioUnitElement = 0
        var format = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagsNativeFloatPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0
        )
        let formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, microphone, &format, formatSize))
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, speaker, &format, formatSize))
        // Both are the default of this unit, which the system does not document. Whoever hears nothing is not trusted anyway.
        var isOn: UInt32 = 1
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, microphone, &isOn, 4)
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, speaker, &isOn, 4)
        var frames = UInt32(Self.maximumFrames)
        try check(AudioUnitSetProperty(
            unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &frames, UInt32(MemoryLayout<UInt32>.size)
        ))
        // Music goes on as loud as the system allows. Without this it is merely quieter, so a failure is none.
        var ducking = AUVoiceIOOtherAudioDuckingConfiguration(mEnableAdvancedDucking: false, mDuckingLevel: .min)
        AudioUnitSetProperty(
            unit, kAUVoiceIOProperty_OtherAudioDuckingConfiguration, kAudioUnitScope_Global, 0, &ducking,
            UInt32(MemoryLayout<AUVoiceIOOtherAudioDuckingConfiguration>.size)
        )
        // Not retained: the unit is stopped in `deinit`, before this object is gone.
        let me = Unmanaged.passUnretained(self).toOpaque()
        let callbackSize = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        var input = AURenderCallbackStruct(inputProc: screenGuideDuplexHeard, inputProcRefCon: me)
        try check(AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, microphone, &input, callbackSize
        ))
        var output = AURenderCallbackStruct(inputProc: screenGuideDuplexPlays, inputProcRefCon: me)
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, speaker, &output, callbackSize))
    }

    func start() throws {
        try check(AudioUnitInitialize(unit))
        try check(AudioOutputUnitStart(unit))
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else {
            Logger.screenGuide.warning("Voice processing failed: \(status, privacy: .public)")
            throw ScreenGuideVoiceFailure.recordingFailed
        }
    }

    fileprivate func hear(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        guard Int(frames) <= Self.maximumFrames else { return kAudioUnitErr_TooManyFramesToProcess }
        var list = AudioBufferList(
            mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 4, mData: scratch)
        )
        let status = AudioUnitRender(unit, flags, time, bus, frames, &list)
        if status == noErr { heard.write(scratch, count: Int(frames)) }
        return status
    }

    fileprivate func play(_ frames: UInt32, into list: UnsafeMutablePointer<AudioBufferList>) {
        for buffer in UnsafeMutableAudioBufferListPointer(list) {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            played.read(data, count: min(Int(frames), Int(buffer.mDataByteSize) / 4))
        }
    }
}

private func screenGuideDuplexHeard(
    _ me: UnsafeMutableRawPointer, _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>,
    _ bus: UInt32, _ frames: UInt32, _: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
    Unmanaged<ScreenGuideDuplexUnit>.fromOpaque(me)._withUnsafeGuaranteedRef { $0.hear(flags, time, bus, frames) }
}

private func screenGuideDuplexPlays(
    _ me: UnsafeMutableRawPointer, _: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _: UnsafePointer<AudioTimeStamp>,
    _: UInt32, _ frames: UInt32, _ list: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
    if let list { Unmanaged<ScreenGuideDuplexUnit>.fromOpaque(me)._withUnsafeGuaranteedRef { $0.play(frames, into: list) } }
    return noErr
}
