import Foundation
import RemoteCore

extension RemoteReviewDemoRuntime {
    nonisolated static let demoStations = ["Lo-Fi Beats", "Jazz Café", "Morning Classical"]
    nonisolated static let demoStationSubtitle = "Demo Radio"

    nonisolated static var radioDescriptor: RemoteControlDescriptor {
        makeDescriptor(id: .radioPlayer, title: "Radio Player", behavior: .player, icon: "radio", supportsStatus: true)
    }

    nonisolated static func makeRadioStatus(stationIndex: Int, isPlaying: Bool, revision: UInt64, updatedAt: Date) -> RemoteControlStatus {
        let station = demoStations[stationIndex % demoStations.count]
        return RemoteControlStatus(
            id: .radioPlayer, isAvailable: true, unavailableReason: nil, isOn: isPlaying,
            secondaryInformation: station, isProcessing: false, revision: revision, updatedAt: updatedAt,
            media: .init(title: station, subtitle: demoStationSubtitle, isPlaying: isPlaying,
                         commands: [.playPause, .next, .previous], access: .notRequired, artwork: nil)
        )
    }

    /// The radio state after a demo action, starting from the current status.
    nonisolated static func demoRadio(after action: RemoteControlAction, current: RemoteControlStatus?, revision: UInt64,
                                      updatedAt: Date) -> RemoteControlStatus {
        let index = current?.media?.title.flatMap(demoStations.firstIndex(of:)) ?? 0
        let playing = current?.isOn ?? false
        switch action {
        case let .setState(value): return makeRadioStatus(stationIndex: index, isPlaying: value, revision: revision, updatedAt: updatedAt)
        case .trigger, .media(.playPause):
            return makeRadioStatus(stationIndex: index, isPlaying: action == .trigger ? playing : !playing,
                                   revision: revision, updatedAt: updatedAt)
        case .media(.next):
            return makeRadioStatus(stationIndex: index + 1, isPlaying: true, revision: revision, updatedAt: updatedAt)
        case .media(.previous):
            return makeRadioStatus(stationIndex: index + demoStations.count - 1, isPlaying: true, revision: revision, updatedAt: updatedAt)
        }
    }
}
