@preconcurrency import AVFoundation
import ScreenGuide
import Testing
@testable import AppFeature

struct ScreenGuideVoiceLiveTests {
    @Test func samplesAreCopiedInTheRecognizersFormat() throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
        let samples: [Int16] = [1, -2, 300, -400]
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: 8, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: 8, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        let data = try #require(block)
        CMBlockBufferReplaceDataBytes(with: samples, blockBuffer: data, offsetIntoDestination: 0, dataLength: 8)
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: data, formatDescription: format.formatDescription, sampleCount: 4,
            presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &sample
        )
        let recorded = try #require(sample)
        let buffer = try #require(ScreenGuideMicrophone.pcmBuffer(recorded))
        #expect(buffer.frameLength == 4)
        #expect((0..<4).map { buffer.int16ChannelData![0][$0] } == samples)
        var converter: AVAudioConverter?
        #expect(ScreenGuideMicrophone.convert(buffer, to: buffer.format, using: &converter) === buffer)
        #expect(converter == nil)
    }

    @Test func anotherRecordingFormatIsConvertedWithoutGaps() throws {
        let recorded = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false))
        let wanted = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
        var converter: AVAudioConverter?
        var output: [Int16] = []
        for block in 0..<50 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: recorded, frameCapacity: 480))
            buffer.frameLength = 480
            for frame in 0..<480 {
                let value = Float(sin(2 * Double.pi * 400 * Double(block * 480 + frame) / 48_000)) * 0.5
                buffer.floatChannelData![0][frame] = value
                buffer.floatChannelData![1][frame] = value
            }
            let result = try #require(ScreenGuideMicrophone.convert(buffer, to: wanted, using: &converter))
            output += (0..<Int(result.frameLength)).map { result.int16ChannelData![0][$0] }
        }
        // Half a second of a 400 Hz tone, less what the resampler still holds.
        #expect((7_800...8_000).contains(output.count))
        let steady = output[200..<7_600]
        #expect((14_000...18_500).contains(Int(steady.max() ?? 0)))
        let rises = zip(steady, steady.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
        #expect((184...186).contains(rises))
        // A gap or repeat between buffers would show as a jump.
        #expect(zip(steady, steady.dropFirst()).allSatisfy { abs(Int($0) - Int($1)) < 3_200 })
    }

    @Test func aBareLanguageGetsTheUsualRegion() {
        let voices = ["fr-CA", "fr-FR", "en-GB", "en-US", "zh-CN", "zh-TW"]
        func voice(_ language: String, _ region: String?) -> String? {
            ScreenGuideSpeaker.voiceLanguage(language, macRegion: region, voices: voices)
        }
        #expect(voice("fr", "DE") == "fr-FR" && voice("fr", "CA") == "fr-CA")
        #expect(voice("en", nil) == "en-US" && voice("zh-TW", "CN") == "zh-TW")
        #expect(voice("so", nil) == nil)
    }

    @Test func theVoiceFollowsTheLanguageOfTheAnswer() {
        #expect(ScreenGuideSpeaker.language(of: "Öffne die Systemeinstellungen und wähle Tastatur.") == "de")
        #expect(ScreenGuideSpeaker.language(of: "打开系统设置，然后选择键盘。") == "zh-CN")
        #expect(ScreenGuideSpeaker.language(of: "") == nil)
    }
}
