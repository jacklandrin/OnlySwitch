import CoreAudio
import Dispatch
import Foundation
import Testing
@testable import AppFeature

struct AudioPropertyListenerTests {
    private static let isAlive = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDeviceIsAlive, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )

    /// Private and empty; only this test sees it.
    private static func makeDevice() throws -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown)
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "OnlySwitch Test", kAudioAggregateDeviceUIDKey: "onlyswitch.test.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: 1,
        ]
        try #require(AudioHardwareCreateAggregateDevice(description as CFDictionary, &device) == noErr)
        return device
    }

    /// CoreAudio waits for the listeners of a device that disappears. Needing the main thread there hangs the app.
    @MainActor @Test func aDisappearingDeviceIsReportedWhileTheMainThreadIsBusy() throws {
        let device = try Self.makeDevice()
        let reported = DispatchSemaphore(value: 0)
        let listener = AudioPropertyListener(device, [Self.isAlive]) { reported.signal() }
        DispatchQueue.global().async { AudioHardwareDestroyAggregateDevice(device) }
        // Blocks the main thread on purpose.
        #expect(reported.wait(timeout: .now() + 5) == .success)
        withExtendedLifetime(listener) {}
    }

    @Test func aReleasedListenerHearsNothing() throws {
        let device = try Self.makeDevice()
        let released = DispatchSemaphore(value: 0)
        let kept = DispatchSemaphore(value: 0)
        var listener: AudioPropertyListener? = AudioPropertyListener(device, [Self.isAlive]) { released.signal() }
        let other = AudioPropertyListener(device, [Self.isAlive]) { kept.signal() }
        withExtendedLifetime(listener) {}
        listener = nil
        DispatchQueue.global().async { AudioHardwareDestroyAggregateDevice(device) }
        #expect(kept.wait(timeout: .now() + 5) == .success)
        #expect(released.wait(timeout: .now() + 0.5) == .timedOut)
        withExtendedLifetime(other) {}
    }
}
