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
        let buffer = try #require(ScreenGuideMicrophone.pcmBuffer(recorded, format: format))
        #expect(buffer.frameLength == 4)
        #expect((0..<4).map { buffer.int16ChannelData![0][$0] } == samples)
        let other = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 1, interleaved: true))
        #expect(ScreenGuideMicrophone.pcmBuffer(recorded, format: other) == nil)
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
