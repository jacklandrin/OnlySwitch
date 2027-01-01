import Testing
@testable import AudioVisualizer

struct WaveformScheduleTests {
    @Test(arguments: [true, false])
    func activeOnlyWhenEnabledPlayingAndVisible(enabled: Bool) {
        for playing in [true, false] {
            for visible in [true, false] {
                let expected = enabled && playing && visible
                #expect(VisualizerActivity.isActive(enabled: enabled, isPlaying: playing, isHostVisible: visible) == expected)
            }
        }
    }

    @Test func animatesAtThirtyHertzNormally() {
        #expect(WaveformSchedule.choose(isAnimating: true, reduceMotion: false)
            == .animation(minimumInterval: WaveformSchedule.frameInterval))
        #expect(WaveformSchedule.frameInterval <= 1.0 / 30 + 1e-9)
    }

    @Test func reduceMotionUsesSlowPeriodicSchedule() throws {
        let schedule = WaveformSchedule.choose(isAnimating: true, reduceMotion: true)
        #expect(schedule == .periodic(interval: WaveformSchedule.reducedMotionInterval))
        #expect(WaveformSchedule.reducedMotionInterval >= 0.5)
    }

    @Test(arguments: [true, false])
    func pausedWhenNotAnimating(reduceMotion: Bool) {
        #expect(WaveformSchedule.choose(isAnimating: false, reduceMotion: reduceMotion) == .paused)
    }

    @Test func aHostCanLowerTheFrameRateWithoutChangingReduceMotionOrPausing() {
        let interval = WaveformSchedule.dockFrameInterval
        #expect(interval == 1.0 / 20)
        #expect(WaveformSchedule.choose(isAnimating: true, reduceMotion: false, frameInterval: interval)
            == .animation(minimumInterval: interval))
        #expect(WaveformSchedule.choose(isAnimating: true, reduceMotion: true, frameInterval: interval)
            == .periodic(interval: WaveformSchedule.reducedMotionInterval))
        #expect(WaveformSchedule.choose(isAnimating: false, reduceMotion: false, frameInterval: interval) == .paused)
    }
}
