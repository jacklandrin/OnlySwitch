import CoreGraphics
import Testing
@testable import AudioVisualizer

struct AmbientGlowFrameTests {
    static let size = CGSize(width: 440, height: 140)
    static let raw = SpectrumInterpolator.Output(levels: .init(repeating: 0.4, count: 24), energy: 0.1, isIdle: false)

    @Test func opacityIsGentlerWhileFullResponseRemainsAvailableForHeight() {
        let response: [Float] = [0.05, 0.2, 0.6]
        let frame = AmbientGlowFrame(spectrum: Self.raw, responseLevels: response)
        #expect(frame.heightLevels == response)
        #expect(frame.opacityLevels[1] == 0.2)
        for index in [0, 2] {
            #expect(abs((frame.opacityLevels[index] - 0.2) / (response[index] - 0.2) - 0.8) < 0.001)
        }
        let silent = AmbientGlowFrame(spectrum: Self.raw, responseLevels: [0, 0, 0])
        #expect(silent.opacityLevels == [0, 0, 0])
    }

    @Test func theSameAudioSpectrumCanUndulateMoreWithoutChangingItsBrightness() throws {
        let nominal = AmbientGlowGeometry.fields(levels: Self.raw.levels, energy: 0.1, time: 0,
            size: Self.size, isIdle: false, reduceMotion: false, opacityLevels: [0.2, 0.2, 0.2], heightLevels: [0.2, 0.2, 0.2])
        let stronger = AmbientGlowGeometry.fields(levels: Self.raw.levels, energy: 0.1, time: 0,
            size: Self.size, isIdle: false, reduceMotion: false, opacityLevels: [0.2, 0.2, 0.2], heightLevels: [0.7, 0.7, 0.7])
        try #require(nominal.count == 3 && stronger.count == 3)
        #expect(stronger[1].radii.height > nominal[1].radii.height + 5)
        #expect(nominal.map(\.opacity) == stronger.map(\.opacity))
        let original = AmbientGlowGeometry.fields(levels: Self.raw.levels, energy: 0.1, time: 0,
            size: Self.size, isIdle: false, reduceMotion: false)
        #expect(nominal.map(\.radii) == original.map(\.radii))
        #expect(nominal.map(\.center) == original.map(\.center))
    }

    @Test func addedHeightResponseKeepsTheCapTaperAndReducedMotionBehavior() throws {
        let full = AmbientGlowGeometry.fields(levels: .init(repeating: 1, count: 24), energy: 1, time: 0,
            size: Self.size, isIdle: false, reduceMotion: false, heightLevels: [1, 1, 1])
        try #require(full.count == 3)
        #expect(full.allSatisfy { $0.center.y - $0.radii.height >= Self.size.height * 0.62 })
        #expect(full[0].radii.height < full[1].radii.height * 0.7)
        for idle in [false, true] {
            let quiet = AmbientGlowGeometry.fields(levels: Self.raw.levels, energy: 0.1, time: 0,
                size: Self.size, isIdle: idle, reduceMotion: true, heightLevels: [0.2, 0.2, 0.2])
            let loud = AmbientGlowGeometry.fields(levels: Self.raw.levels, energy: 0.1, time: 10,
                size: Self.size, isIdle: idle, reduceMotion: true, heightLevels: [1, 1, 1])
            #expect(quiet.map(\.radii) == loud.map(\.radii))
            #expect(quiet.map(\.center) == loud.map(\.center))
        }
    }
}
