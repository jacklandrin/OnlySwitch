@preconcurrency import AVFoundation
import ComposableArchitecture
import ScreenGuide
import Testing
@testable import AppFeature

@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideRemoteAudioTests {
    private func read(_ stream: AsyncStream<Data>) async -> [Data] {
        var chunks: [Data] = []
        for await chunk in stream { chunks.append(chunk) }
        return chunks
    }

    // MARK: Waiting for the recognizer

    @Test func audioWaitsForItsReader() async {
        let audio = ScreenGuideRemoteAudio()
        audio.begin()
        audio.append(Data([1, 0]))
        audio.append(Data([2, 0]))
        audio.finish()
        #expect(await read(audio.stream()) == [Data([1, 0]), Data([2, 0])])
    }

    @Test func aNewUtteranceEndsTheOneBefore() async {
        let audio = ScreenGuideRemoteAudio()
        audio.begin()
        let first = audio.stream()
        audio.append(Data([1, 0]))
        audio.begin()
        audio.append(Data([2, 0]))
        audio.finish()
        #expect(await read(first) == [Data([1, 0])])
        #expect(await read(audio.stream()) == [Data([2, 0])])
    }

    @Test func withoutAnUtteranceTheStreamEnds() async {
        let audio = ScreenGuideRemoteAudio()
        audio.append(Data([1, 0]))
        #expect(await read(audio.stream()).isEmpty)
    }

    @Test func afterDiscardNothingIsLeft() async {
        let audio = ScreenGuideRemoteAudio()
        audio.begin()
        audio.append(Data([1, 0]))
        audio.discard()
        audio.append(Data([2, 0]))
        #expect(await read(audio.stream()).isEmpty)
    }

    // MARK: The recognizer's format

    @Test func bytesBecomeSamples() throws {
        let samples: [Int16] = [1, -2, 300, -400]
        let data = samples.reduce(into: Data()) { data, sample in
            withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
        }
        let buffer = try #require(ScreenGuideRemoteMicrophone.buffer(data))
        #expect(buffer.frameLength == 4 && buffer.format.sampleRate == 16_000 && buffer.format.channelCount == 1)
        let copied = try #require(buffer.int16ChannelData?[0])
        #expect((0..<4).map { copied[$0] } == samples)
    }

    @Test(arguments: [0, 3, 16_002])
    func brokenBytesAreNoBuffer(count: Int) {
        #expect(ScreenGuideRemoteMicrophone.buffer(Data(count: count)) == nil)
    }

    @Test func audioIsConvertedAndEnds() async throws {
        let wanted = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false))
        let audio = ScreenGuideRemoteAudio()
        audio.begin()
        for block in 0..<10 {
            audio.append((0..<1_600).reduce(into: Data()) { data, frame in
                let value = Int16(sin(2 * Double.pi * 400 * Double(block * 1_600 + frame) / 16_000) * 16_000)
                withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
            })
        }
        audio.finish()
        let events = AsyncStream.makeStream(of: Event.self)
        let microphone = makeMicrophone(wanted, audio.stream(), events.continuation)
        microphone.start()
        var frames = 0, peak: Float = 0
        loop: for await event in events.stream {
            switch event {
            case let .buffer(length, highest, rate):
                #expect(rate == 48_000)
                frames += length
                peak = max(peak, highest)
            case let .failed(failure):
                Issue.record("Failed: \(failure)")
                break loop
            case .ended: break loop
            }
        }
        // A second of sound, less what the resampler still holds. The end came after all of it.
        #expect((47_000...48_000).contains(frames) && peak > 0.3)
        await microphone.stop()
        events.continuation.finish()
        for await event in events.stream { Issue.record("After the end: \(event)") }
    }

    @Test func aBrokenChunkFails() async throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
        let audio = ScreenGuideRemoteAudio()
        audio.begin()
        audio.append(Data([1, 2, 3]))
        audio.finish()
        let events = AsyncStream.makeStream(of: Event.self)
        let microphone = makeMicrophone(format, audio.stream(), events.continuation)
        microphone.start()
        var iterator = events.stream.makeAsyncIterator()
        #expect(await iterator.next() == .failed(.recordingFailed))
        await microphone.stop()
        events.continuation.finish()
        #expect(await iterator.next() == nil)
    }

    /// The phone has stopped sending without saying so.
    @Test func stopEndsAWaitingSource() async throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
        let audio = ScreenGuideRemoteAudio()
        audio.begin()
        let events = AsyncStream.makeStream(of: Event.self)
        let microphone = makeMicrophone(format, audio.stream(), events.continuation)
        microphone.start()
        audio.append(Data([1, 0]))
        var iterator = events.stream.makeAsyncIterator()
        #expect(await iterator.next() == .buffer(frames: 1, peak: 0, rate: 16_000))
        await microphone.stop()
    }

    private enum Event: Equatable, Sendable {
        case buffer(frames: Int, peak: Float, rate: Double)
        case failed(ScreenGuideVoiceFailure)
        case ended
    }

    private func makeMicrophone(
        _ format: AVAudioFormat, _ audio: AsyncStream<Data>, _ events: AsyncStream<Event>.Continuation
    ) -> ScreenGuideRemoteMicrophone {
        ScreenGuideRemoteMicrophone(
            format: format, audio: audio,
            onBuffer: { buffer in
                let samples = buffer.floatChannelData.map { data in (0..<Int(buffer.frameLength)).map { data[0][$0] } } ?? []
                events.yield(.buffer(frames: Int(buffer.frameLength), peak: samples.max() ?? 0, rate: buffer.format.sampleRate))
            },
            onFailure: { events.yield(.failed($0)) }, onEnd: { events.yield(.ended) }
        )
    }
}
