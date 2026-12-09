import ApplicationServices
import Foundation
import Testing
import OnlyControl
@testable import AppFeature

struct NowPlayingAutomationTests {
    @Test func osStatusMapping() {
        #expect(NowPlayingAutomation.access(for: noErr) == .granted)
        #expect(NowPlayingAutomation.access(for: OSStatus(errAEEventNotPermitted)) == .denied) // -1743
        #expect(NowPlayingAutomation.access(for: -1744) == .notDetermined) // errAEEventWouldRequireUserConsent
        #expect(NowPlayingAutomation.access(for: OSStatus(procNotFound)) == .appNotRunning) // -600
        #expect(NowPlayingAutomation.access(for: -50) == .unavailable)
    }

    @Test func automationErrorCodesMatchTheirDocumentedValues() {
        #expect(OSStatus(errAEEventNotPermitted) == -1743)
        #expect(OSStatus(procNotFound) == -600)
    }

    @Test(arguments: [
        "https://i.scdn.co/image/ab67616d0000b273",
        "HTTPS://I.SCDN.CO/image/ab67616d0000b273",
        "https://mosaic.scdn.co/640/abc",
        "https://scdn.co/image/x",
    ])
    func spotifyArtworkAcceptsHTTPSFromSpotifyCDN(raw: String) {
        #expect(NowPlayingAutomation.spotifyArtworkURL(raw) != nil)
    }

    @Test(arguments: [
        "http://i.scdn.co/image/x",
        "https://evil.example/x.png",
        "https://i.scdn.co.evil.example/x",
        "https://evilscdn.co/x",
        "file:///etc/passwd",
        "ftp://i.scdn.co/x",
        "not a url",
        "",
    ])
    func spotifyArtworkRejectsEverythingElse(raw: String) {
        #expect(NowPlayingAutomation.spotifyArtworkURL(raw) == nil)
    }

    @Test func spotifyArtworkRejectsNil() {
        #expect(NowPlayingAutomation.spotifyArtworkURL(nil) == nil)
    }

    @Test(arguments: [
        "White Noise", "Pink Noise", "Brownian", "Meadow Birds", "Forest Walking", "Soft Rain",
        "Motor Boat", "Harbor Wave", "Crowd Urban", "Meditation", "Fireplace",
    ])
    func everyNoiseTrackHasASymbol(track: String) {
        #expect(NowPlayingAutomation.noiseSymbol(for: track) != "ear.and.waveform")
    }

    @Test func noiseTrackNamesMatchTheTrackManagerRawValues() {
        let tracks: [BackNoisesTrackManager.Tracks] = [
            .WhiteNoise, .PinkNoise, .Brownian, .MeadowBirds, .ForestWalking, .SoftRain,
            .MotorBoat, .HarborWave, .CrowdUrban, .Meditation, .Fireplace,
        ]
        for track in tracks {
            #expect(NowPlayingAutomation.noiseSymbol(for: track.rawValue) != "ear.and.waveform", "No symbol for \(track.rawValue)")
        }
    }

    @Test func unknownNoiseTrackFallsBackToTheGenericSymbol() {
        #expect(NowPlayingAutomation.noiseSymbol(for: "Unknown") == "ear.and.waveform")
    }
}
