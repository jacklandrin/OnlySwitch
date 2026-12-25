import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

/// Holds something up until the test lets it go on.
final class SkywalkGate: Sendable {
    private let stream = AsyncStream.makeStream(of: Void.self)
    func wait() async { for await _ in stream.stream { break } }
    func open() { stream.continuation.finish() }
}

/// A made-up iPhone: its microphone, and what it has sent to the Mac.
final class SkywalkPhone: Sendable {
    let clock = TestClock()
    let sent = LockIsolated<[RemoteSkywalkVoiceMessage]>([])
    /// What sending fails with.
    let sendError = LockIsolated<(any Error)?>(nil)
    /// Every message waits here.
    let network = LockIsolated<SkywalkGate?>(nil)
    let permission = LockIsolated(RemoteMicrophonePermission.granted)
    let grants = LockIsolated(true)
    let permissionRequests = LockIsolated(0)
    let settingsOpened = LockIsolated(0)
    let recordings = LockIsolated<[AsyncThrowingStream<Data, any Error>.Continuation]>([])
    let finishes = LockIsolated(0)
    /// Recordings that were dropped instead of finished, which turns the microphone off at once.
    let dropped = LockIsolated(0)

    var contents: [RemoteSkywalkVoiceMessage.Content] { sent.value.map(\.content) }

    func install(in values: inout DependencyValues) {
        values.uuid = .incrementing
        values.continuousClock = clock
        values.remoteConnection.sendSkywalkVoice = { message in
            await self.network.value?.wait()
            if let error = self.sendError.value { throw error }
            self.sent.withValue { $0.append(message) }
        }
        values.remoteMicrophone.permission = { self.permission.value }
        values.remoteMicrophone.requestPermission = {
            self.permissionRequests.withValue { $0 += 1 }
            return self.grants.value
        }
        values.remoteMicrophone.record = {
            let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self)
            continuation.onTermination = { termination in
                if case .cancelled = termination { self.dropped.withValue { $0 += 1 } }
            }
            self.recordings.withValue { $0.append(continuation) }
            return stream
        }
        values.remoteMicrophone.finish = {
            self.finishes.withValue { $0 += 1 }
            self.recordings.value.last?.finish()
        }
        values.remoteSystemSettings.openAppSettings = { self.settingsOpened.withValue { $0 += 1 } }
    }

    func hears(_ data: Data) { recordings.value.last?.yield(data) }
}

extension UserDefaults {
    /// A throwaway suite, so that no test sees the choices of another.
    static func skywalkTest() -> UserDefaults { UserDefaults(suiteName: "skywalk-tests-\(UUID().uuidString)")! }
}

extension TestStore {
    /// Lets everything happen that can happen without more time.
    func settleSkywalk() async {
        for _ in 0..<5 {
            await Task.megaYield()
            await skipReceivedActions(strict: false)
        }
    }

    /// Waits with a limit, so a wrong implementation fails instead of hanging.
    func until(_ what: String, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        repeat {
            await skipReceivedActions(strict: false)
            if condition() { return }
            await Task.yield()
        } while ContinuousClock.now < deadline
        Issue.record("Not reached: \(what)", sourceLocation: sourceLocation)
    }
}
