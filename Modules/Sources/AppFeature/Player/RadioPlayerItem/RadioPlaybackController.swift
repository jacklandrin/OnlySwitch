import Combine
import Foundation
import Switches

/// Radio state for the UI: the selected station and its playback phase. It talks to playback only through
/// `OwnPlaybackClient` and to persistence only through `RadioStationCatalog`.
@MainActor
final class RadioPlaybackController: ObservableObject {
    /// Used until the first station exists (a fresh install adds its default stations after launch).
    static let placeholderStation = RadioStationRecord(
        id: UUID(), title: "Country Radio", url: "http://uk2.internet-radio.com:8024/stream"
    )

    @Published private(set) var item: RadioPlayerItem
    private let playback: OwnPlaybackClient
    private let catalog: RadioStationCatalog
    private var observation: Task<Void, Never>?

    init(playback: OwnPlaybackClient, catalog: RadioStationCatalog) {
        self.playback = playback
        self.catalog = catalog
        let stations = catalog.stations()
        let selected = catalog.selectedID().flatMap { id in stations.first { $0.id == id } }
        let station = selected ?? stations.first ?? Self.placeholderStation
        self.item = RadioPlayerItem(id: station.id, title: station.title, streamURL: station.url, streamInfo: "")
        let snapshots = playback.snapshots()
        observation = Task { [weak self] in
            for await _ in snapshots {
                guard let self else { return }
                apply(playback.snapshot())
            }
        }
    }

    deinit { observation?.cancel() }

    var isPlaying: Bool { item.isPlaying }

    // MARK: - Transport

    func play() {
        guard let url = URL(string: item.streamURL) else { return }
        playback.play(OwnPlaybackRequest(owner: .radio(stationID: item.id), url: url, title: item.title))
        apply(playback.snapshot())
    }

    /// Stops playback only while radio owns it, so pausing never silences background noise.
    func pause() {
        guard case .radio = playback.snapshot().owner else { return }
        playback.stop()
        apply(playback.snapshot())
    }

    func toggle() {
        isRadioActive ? pause() : play()
    }

    func next() { changeStation(.next) }
    func previous() { changeStation(.previous) }

    // MARK: - Selection

    /// Persists the selection only when `persistSelection` (false for browser previews).
    func select(id: UUID, title: String, url: String, persistSelection: Bool) {
        if isRadioActive { pause() }
        item = RadioPlayerItem(id: id, title: title, streamURL: url, streamInfo: "")
        if persistSelection { catalog.setSelectedID(id) }
        postStatusRefresh()
    }

    /// Renames or re-addresses the current station without interrupting playback.
    func updateCurrent(title: String, url: String) {
        item.title = title
        item.streamURL = url
    }

    /// Media keys target the radio when it is the last owner of playback.
    func handleRemote(_ command: OwnPlaybackRemoteCommand) {
        switch command {
        case .play: play()
        case .pause: pause()
        case .toggle: toggle()
        case .next: next()
        case .previous: previous()
        }
    }

    // MARK: - Private

    /// Moves to the neighbouring station, and keeps playing when radio was playing.
    private func changeStation(_ direction: ChangeTrackAction) {
        let stations = catalog.stations()
        guard let station = RadioStationCycler.station(after: item.id, in: stations, direction: direction) else { return }
        let wasPlaying = isRadioActive
        item = RadioPlayerItem(id: station.id, title: station.title, streamURL: station.url,
                               streamInfo: "", phase: item.phase)
        catalog.setSelectedID(station.id)
        postStatusRefresh()
        if wasPlaying { play() }
    }

    private func apply(_ snapshot: OwnPlaybackSnapshot) {
        var updated = item
        if case let .radio(stationID) = snapshot.owner, stationID == item.id {
            updated.phase = snapshot.phase
            updated.streamInfo = snapshot.trackInfo
        } else {
            updated.phase = .idle
            updated.streamInfo = ""
        }
        guard updated != item else { return }
        let phaseChanged = updated.phase != item.phase
        item = updated
        if phaseChanged { postStatusRefresh() }
    }

    /// Command decisions use current transport state, even before its stream reaches the UI.
    private var isRadioActive: Bool {
        let current = playback.snapshot()
        guard case .radio = current.owner else { return false }
        return current.isActive
    }

    private func postStatusRefresh() {
        NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.radioStation)
    }
}
