import AudioVisualizer
import Dependencies
import Extensions
import SwiftUI

/// Holds a spectrum subscription only while the radio visualizer is visible, enabled and playing.
struct RadioVisualizerHost: View {
    let isHostVisible: Bool
    @ObservedObject private var radio = RadioStationSwitch.shared.radio
    @Dependency(\.ownPlayback) private var playback
    @AppStorage(UserDefaults.Key.soundWaveEffectDisplay) private var enabled = true
    @State private var model = WaveformRenderModel()

    private struct SubscriptionID: Equatable {
        var active: Bool
        var stationID: UUID
    }

    private var isActive: Bool {
        VisualizerActivity.isActive(enabled: enabled, isPlaying: radio.item.isPlaying, isHostVisible: isHostVisible)
    }

    var body: some View {
        AmbientGlowView(model: model, forceIdle: radio.item.phase != .playing, isAnimating: isActive)
            .task(id: SubscriptionID(active: isActive, stationID: radio.item.id)) {
                model.reset()
                guard isActive else { return }
                for await frame in playback.spectrum() {
                    guard !Task.isCancelled else { break }
                    model.receive(frame)
                }
            }
            .isHidden(!enabled || !radio.item.isPlaying, remove: true)
    }
}
