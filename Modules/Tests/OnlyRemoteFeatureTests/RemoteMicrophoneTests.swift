@preconcurrency import AVFAudio
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteMicrophoneTests {
    @Test func aRecordingFormatBecomesPhoneAudio() throws {
        let recorded = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false))
        var converter: AVAudioConverter?
        var data = Data()
        for block in 0..<50 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: recorded, frameCapacity: 480))
            buffer.frameLength = 480
            let channels = try #require(buffer.floatChannelData)
            for frame in 0..<480 {
                let value = Float(sin(2 * Double.pi * 400 * Double(block * 480 + frame) / 48_000)) * 0.5
                channels[0][frame] = value
                channels[1][frame] = value
            }
            data += try #require(RemoteMicrophoneTap.pcm(buffer, using: &converter))
        }
        let samples = stride(from: 0, to: data.count - 1, by: 2).map { Int16(bitPattern: UInt16(data[$0]) | UInt16(data[$0 + 1]) << 8) }
        // Half a second of a 400 Hz tone, less what the resampler still holds.
        #expect((7_800...8_000).contains(samples.count) && data.count.isMultiple(of: 2))
        #expect((samples.max() ?? 0) > 10_000)
        // A gap or repeat between buffers would show as a jump.
        let steady = samples[200..<7_600]
        #expect(zip(steady, steady.dropFirst()).allSatisfy { abs(Int($0) - Int($1)) < 3_200 })
    }

    @Test func reviewDemoNeverOpensTheMicrophone() async throws {
        let microphone = RemoteMicrophoneClient.reviewDemo
        #expect(microphone.permission() == .denied)
        #expect(await microphone.requestPermission() == false)
        for try await _ in microphone.record() { Issue.record("Must stay silent") }
        await microphone.finish()
    }

    /// Without it iOS ends the app at the first recording.
    @Test func theMicrophoneTextIsTranslated() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // OnlyRemoteFeatureTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // Modules
            .deletingLastPathComponent()   // repo root
            .appendingPathComponent("OnlySwitchRemote")
        let info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: folder.appendingPathComponent("Info.plist")), format: nil
        ) as? [String: Any]
        let text = try #require(info?["NSMicrophoneUsageDescription"] as? String)
        #expect(!text.isEmpty)

        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("InfoPlist.xcstrings"))) as? [String: Any]
        let strings = try #require(json?["strings"] as? [String: Any])
        let entry = try #require(strings["NSMicrophoneUsageDescription"] as? [String: Any])
        #expect(entry["extractionState"] as? String == "manual")
        let localizations = try #require(entry["localizations"] as? [String: Any])
        for language in RemoteCustomizeLocalizationTests.languages {
            let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value = unit?["value"] as? String ?? ""
            #expect(unit?["state"] as? String == "translated" && value.contains("OnlyRemote") && value.contains("Skywalk"), "\(language)")
            if language == "en" { #expect(value == text) }
        }
    }
}
