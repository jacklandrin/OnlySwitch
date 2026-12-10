import CoreGraphics
import Testing
@testable import AudioVisualizer

struct AmbientGlowGeometryTests {
    static let size = CGSize(width: 440, height: 140)
    static func fields(_ levels: [Float], energy: Float = 0.5, time: Double = 0,
                       idle: Bool = false, reduced: Bool = false, size: CGSize = size) -> [AmbientGlow] {
        AmbientGlowGeometry.fields(levels: levels, energy: energy, time: time, size: size,
                                   isIdle: idle, reduceMotion: reduced)
    }

    @Test func atmosphereStaysCloseToBottomEvenAtFullLevel() throws {
        let fields = Self.fields(.init(repeating: 1, count: 24), energy: 1, time: 23)
        try #require(fields.count == 3)
        for field in fields {
            #expect(field.center.y >= Self.size.height)
            #expect(field.center.y - field.radii.height >= Self.size.height * 0.62)
            #expect(field.radii.width > Self.size.width * 0.3)
            #expect(field.opacity > 0 && field.opacity < 0.5)
        }
    }

    @Test func audioLocallyLiftsAndBrightensTheHaze() throws {
        let low = Self.fields((0..<24).map { $0 < 8 ? 1 : 0 })
        let high = Self.fields((0..<24).map { $0 >= 16 ? 1 : 0 })
        try #require(low.count == 3 && high.count == 3)
        #expect(low[0].radii.height > high[0].radii.height)
        #expect(low[0].opacity > high[0].opacity)
        #expect(high[2].radii.height > low[2].radii.height)
        #expect(high[2].opacity > low[2].opacity)
    }

    @Test func idleAndSilenceDoNotInventMotion() throws {
        let idle = Self.fields(.init(repeating: 1, count: 24), energy: 1, idle: true)
        try #require(idle.count == 3)
        #expect(idle == Self.fields([], energy: 0, time: 100, idle: true))
        #expect(idle.allSatisfy { $0.opacity <= 0.05 })
        #expect(Self.fields(.init(repeating: 0, count: 24), energy: 0)
            == Self.fields(.init(repeating: 0, count: 24), energy: 0, time: 100))
    }

    @Test func reduceMotionKeepsGeometryAndOnlyChangesOpacity() throws {
        let quiet = Self.fields(.init(repeating: 0, count: 24), energy: 0, reduced: true)
        let loud = Self.fields(.init(repeating: 1, count: 24), energy: 1, time: 100, reduced: true)
        try #require(quiet.count == 3 && loud.count == 3)
        #expect(quiet.map(\.center) == loud.map(\.center))
        #expect(quiet.map(\.radii) == loud.map(\.radii))
        #expect(quiet.map(\.opacity).reduce(0,+) < loud.map(\.opacity).reduce(0,+))
    }

    @Test func outerFieldsRiseLessThanTheCenterAtTheSameAudioLevel() throws {
        let fields = Self.fields(.init(repeating: 0.5, count: 24))
        try #require(fields.count == 3)
        let centerRise = Self.size.height - (fields[1].center.y - fields[1].radii.height)
        for index in [0, 2] {
            let edgeRise = Self.size.height - (fields[index].center.y - fields[index].radii.height)
            #expect(edgeRise < centerRise * 0.7)
        }
    }

    @Test func centerKeepsItsExistingHeightCurve() throws {
        for level: Float in [0, 0.25, 0.5, 1] {
            let fields = Self.fields(.init(repeating: level, count: 24), time: 12)
            let center = try #require(fields.count == 3 ? fields[1] : nil)
            let radius = Self.size.height * (0.11 + 0.29 * Double(level))
            let motion = sin(12 * 0.22 + 2.1) * Double(level)
            #expect(abs(center.radii.height - radius) < 0.0001)
            #expect(abs(center.center.y - (Self.size.height + radius * 0.1 + motion * Self.size.height * 0.004)) < 0.0001)
        }
    }

    @Test func malformedSamplesStayFiniteAndInvalidSizesAreEmpty() throws {
        let fields = Self.fields([.nan, .infinity, -.infinity, -1, 5], energy: .nan, time: .infinity)
        try #require(fields.count == 3)
        #expect(fields.allSatisfy { $0.center.x.isFinite && $0.center.y.isFinite && $0.opacity.isFinite })
        #expect(Self.fields([1], size: .zero).isEmpty)
        #expect(Self.fields([1], size: CGSize(width: CGFloat.infinity, height: 140)).isEmpty)
    }
}
