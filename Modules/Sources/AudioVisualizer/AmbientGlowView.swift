import SwiftUI

/// Audio-reactive soft light rising gently from the lower edge. Decorative only; timeline work stops when its host is inactive.
public struct AmbientGlowView: View {
    private let model: WaveformRenderModel
    private let forceIdle: Bool
    private let isAnimating: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ambientGlowFrameInterval) private var frameInterval

    public init(model: WaveformRenderModel, forceIdle: Bool, isAnimating: Bool) {
        self.model = model
        self.forceIdle = forceIdle
        self.isAnimating = isAnimating
    }

    public var body: some View {
        let schedule = WaveformSchedule.choose(
            isAnimating: isAnimating, reduceMotion: reduceMotion, frameInterval: frameInterval
        )
        Group {
            switch schedule {
            case let .animation(interval):
                TimelineView(.animation(minimumInterval: interval)) { tick in canvas(at: tick.date) }
            case let .periodic(interval):
                TimelineView(.periodic(from: .now, by: interval)) { tick in canvas(at: tick.date) }
            case .paused:
                TimelineView(.animation(paused: true)) { tick in canvas(at: tick.date) }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func canvas(at date: Date) -> some View {
        // Date triggers the timeline; sample and interpolate using the same monotonic clock as input.
        _ = date
        let now = ProcessInfo.processInfo.systemUptime
        let frame = model.glowOutput(at: now, forceIdle: forceIdle)
        return AmbientGlowCanvas(output: frame.spectrum, time: now, reduceMotion: reduceMotion,
                                 opacityLevels: frame.opacityLevels, heightLevels: frame.heightLevels)
    }
}
