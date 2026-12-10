import Testing
import Foundation
@testable import AppFeature

@MainActor
struct OwnPlaybackSourceTests {
    @Test func noRowWhileNothingPlays() {
        #expect(SoundMixerVM.ownPlaybackRow(isPlaying: false, volume: 80, previous: nil, icon: nil) == nil)
    }

    @Test func playingRowKeepsNativeVolumeAndOmitsRawAudioHandles() throws {
        let row = try #require(SoundMixerVM.ownPlaybackRow(isPlaying: true, volume: 40, previous: nil, icon: nil))
        #expect(row.id == OwnPlaybackSource.rowID)
        #expect(row.name == "OnlySwitch")
        #expect(row.control == .ownPlayer)
        #expect(row.volume == 40)
        #expect(row.isMuted == false)
        #expect(row.volumeBeforeMute == 40)
        #expect(row.pid == nil)
        #expect(row.processObjectIDs.isEmpty)
    }

    @Test func zeroVolumeIsMutedAndKeepsRestoreLevel() throws {
        let previous = try #require(SoundMixerVM.ownPlaybackRow(isPlaying: true, volume: 70, previous: nil, icon: nil))
        let row = try #require(SoundMixerVM.ownPlaybackRow(isPlaying: true, volume: 0, previous: previous, icon: nil))
        #expect(row.isMuted)
        #expect(row.volumeBeforeMute == 70)
    }

    @Test func volumeIsClamped() throws {
        let row = try #require(SoundMixerVM.ownPlaybackRow(isPlaying: true, volume: 140, previous: nil, icon: nil))
        #expect(row.volume == 100)
    }

    @Test(.disabled("Requires the app host after package migration: launches the OnlySwitch executable as the playback helper"))
    func helperProcessesShortCommandsBeforeItsInputPipeCloses() async throws {
        let executable = try #require(Bundle.main.executableURL)
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = [PlaybackHelperProcess.helperArgument]
        process.environment = ProcessInfo.processInfo.environment.filter { key, _ in
            !key.hasPrefix("XCTest") && !key.hasPrefix("XCInject") && !key.hasPrefix("DYLD_")
                && !key.hasPrefix("XCODE") && !key.hasPrefix("__XCODE")
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        defer {
            if process.isRunning { process.terminate() }
            try? input.fileHandleForReading.close()
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            try? output.fileHandleForWriting.close()
        }

        try process.run()
        try input.fileHandleForReading.close()
        try output.fileHandleForWriting.close()
        // Keep stdin open: a short pipe frame must dispatch without waiting for EOF or 16 KiB.
        try input.fileHandleForWriting.write(contentsOf: Data("{\"action\":\"stop\"}\n{\"action\":\"shutdown\"}\n".utf8))
        let deadline = ContinuousClock.now + .seconds(3)
        while process.isRunning, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(process.isRunning == false, "The helper must process short commands while stdin remains open")
        #expect(process.terminationReason == .exit)
        #expect(process.terminationStatus == 0)

        let bytes = try output.fileHandleForReading.readToEnd() ?? Data()
        var framer = PlaybackHelperLineFramer()
        let events = try framer.append(bytes).map { try JSONDecoder().decode(PlaybackHelperEvent.self, from: $0) }
        #expect(events.contains { $0.isReady == true })
        #expect(events.contains { $0.isBuffering == false })
    }

}
