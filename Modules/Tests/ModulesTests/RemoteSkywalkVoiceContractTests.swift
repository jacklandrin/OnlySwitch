import Foundation
import Testing
@testable import RemoteCore

struct RemoteSkywalkVoiceContractTests {
    private static let id = UUID(uuidString: "00000000-0000-0000-0000-000000000014")!

    @Test(arguments: [RemoteSkywalkVoiceMessage.Content.begin, .audio(Data([1, 0, 255, 127])), .end, .cancel])
    func clientMessagesRoundTrip(content: RemoteSkywalkVoiceMessage.Content) throws {
        let message = RemoteMessage.skywalkVoice(.init(utteranceID: Self.id, content: content))
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test(arguments: [RemoteSkywalkVoiceState.listening, .transcribing, .finished]
        + RemoteSkywalkVoiceFailure.allCases.map(RemoteSkywalkVoiceState.failed))
    func statusesRoundTrip(state: RemoteSkywalkVoiceState) throws {
        let message = RemoteMessage.skywalkVoiceStatus(.init(utteranceID: Self.id, state: state))
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test func aReasonFromANewerMacIsAFailure() throws {
        #expect(try JSONDecoder().decode([RemoteSkywalkVoiceFailure].self, from: Data(#"["somethingNew"]"#.utf8)) == [.failed])
    }

    /// The whole message, as it arrives: an error here would close the session.
    @Test func aStatusWithAReasonFromANewerMacIsStillAStatus() throws {
        let known = RemoteMessage.skywalkVoiceStatus(.init(utteranceID: Self.id, state: .failed(.notReady)))
        let json = try #require(String(data: JSONEncoder().encode(known), encoding: .utf8))
        try #require(json.contains(#""notReady""#))
        let newer = json.replacingOccurrences(of: #""notReady""#, with: #""somethingNew""#)
        let decoded = try JSONDecoder().decode(RemoteMessage.self, from: Data(newer.utf8))
        #expect(decoded == .skywalkVoiceStatus(.init(utteranceID: Self.id, state: .failed(.failed))))
    }

    @Test func versionGate() {
        #expect(RemoteProtocolVersion.current == .init(major: 1, minor: 14))
        #expect(RemoteProtocolVersion(major: 1, minor: 13).supportsSkywalkVoiceRemote == false)
        #expect(RemoteProtocolVersion(major: 1, minor: 14).supportsSkywalkVoiceRemote)
    }

    /// Whichever side is older decides.
    @Test func anOlderPeerOnEitherSideHasNoSkywalkMicrophone() throws {
        let old = RemoteProtocolVersion(major: 1, minor: 13)
        #expect(try #require(RemoteProtocolVersion.current.negotiated(with: old)).supportsSkywalkVoiceRemote == false)
        #expect(try #require(old.negotiated(with: .current)).supportsSkywalkVoiceRemote == false)
    }

    @Test(arguments: [(0, false), (1, false), (2, true), (3_200, true), (16_000, true), (16_002, false)])
    func chunkSizes(count: Int, isValid: Bool) {
        #expect(RemoteSkywalkVoiceLimits.isValidChunk(Data(count: count)) == isValid)
    }

    @Test func limits() {
        #expect(RemoteSkywalkVoiceLimits.chunkBytes == 3_200)
        #expect(RemoteSkywalkVoiceLimits.maximumUtteranceBytes == 1_920_000)
        // The phone ends first, so its last words are not cut off by the Mac.
        #expect(RemoteSkywalkVoiceLimits.maximumSeconds * RemoteSkywalkVoiceLimits.bytesPerSecond < RemoteSkywalkVoiceLimits.maximumUtteranceBytes)
    }
}
