import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteReviewDemoMediaTests {
    @Test func demoCatalogHasAPlayingRadioWithMedia() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let catalog = try #require(await runtime.catalogs[RemoteReviewDemoRuntime.studioMacID])
        #expect(catalog.controls.contains { $0.id == .radioPlayer && $0.behavior == .player })
        let status = try #require(await runtime.statuses[RemoteReviewDemoRuntime.studioMacID]?.first { $0.id == .radioPlayer })
        let media = try #require(status.media)
        #expect(media.title == RemoteReviewDemoRuntime.demoStations[0])
        #expect(media.commands == [.playPause, .next, .previous])
        #expect(media.artwork == nil)   // the demo never ships image bytes; the control icon shows instead
    }

    @Test func demoMediaCommandsChangeStationAndPlayback() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let mac = RemoteReviewDemoRuntime.studioMacID
        let session = try #require(await runtime.connectionSnapshot().authenticatedSessionID)
        func send(_ action: RemoteControlAction) async throws -> RemoteControlStatus {
            let result = try await runtime.send(.init(macID: mac, sessionID: session,
                                                      request: .init(requestID: UUID(), controlID: .radioPlayer, action: action)))
            guard case let .success(status?) = result.result else { throw CancellationError() }
            return status
        }
        let next = try await send(.media(.next))
        #expect(next.media?.title == RemoteReviewDemoRuntime.demoStations[1])
        #expect(next.isOn == true)
        let paused = try await send(.media(.playPause))
        #expect(paused.isOn == false)
        #expect(paused.media?.isPlaying == false)
        let previous = try await send(.media(.previous))
        #expect(previous.media?.title == RemoteReviewDemoRuntime.demoStations[0])
        let toggled = try await send(.setState(true))   // the legacy toggle keeps working
        #expect(toggled.media?.isPlaying == true)
    }
}
