import Foundation
@testable import AppFeature

/// Records commands instead of spawning the helper; tests drive events and crashes by hand.
@MainActor
final class FakePlaybackHelperTransport: PlaybackHelperTransport {
    var identity: OwnPlaybackSource.HelperIdentity?
    var startSucceeds = true
    private(set) var startCount = 0
    private(set) var terminateCount = 0
    var commands: [PlaybackHelperCommand] = []
    private var onEvent: (@MainActor (PlaybackHelperEvent) -> Void)?
    private var onTerminate: (@MainActor () -> Void)?

    var actions: [PlaybackHelperCommand.Action] { commands.map(\.action) }
    var playCommands: [PlaybackHelperCommand] { commands.filter { $0.action == .play } }
    var visibilityCommands: [Bool?] { commands.filter { $0.action == .visible }.map(\.isVisible) }

    func start(onEvent: @escaping @MainActor (PlaybackHelperEvent) -> Void,
               onTerminate: @escaping @MainActor () -> Void) -> Bool {
        startCount += 1
        guard startSucceeds else { return false }
        self.onEvent = onEvent
        self.onTerminate = onTerminate
        if identity == nil { identity = .init(pid: 4_242, generation: UUID()) }
        return true
    }

    func send(_ command: PlaybackHelperCommand) {
        commands.append(command)
    }

    func terminate() {
        terminateCount += 1
    }

    /// Delivers a helper event as the line reader would.
    func emit(_ event: PlaybackHelperEvent) {
        onEvent?(event)
    }

    /// Simulates the helper process exiting unexpectedly.
    func simulateCrash() {
        identity = nil
        let handler = onTerminate
        onEvent = nil
        onTerminate = nil
        handler?()
    }
}
