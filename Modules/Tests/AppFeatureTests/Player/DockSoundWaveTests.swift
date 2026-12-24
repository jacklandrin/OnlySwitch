import AppKit
import CoreGraphics
import Extensions
import Foundation
import Testing
@testable import AppFeature

struct DockSoundWaveTests {
    @MainActor @Test func panelSitsBelowDockAndAboveNormalWindowsWithoutInterceptingClicks() {
        _ = NSApplication.shared
        let panel = DockSoundWaveController.makePanel()
        #expect(panel.isVisible == false)
        #expect(panel.level.rawValue == Int(CGWindowLevelForKey(.dockWindow)) - 1)
        #expect(panel.level.rawValue > NSWindow.Level.normal.rawValue)
        #expect(panel.ignoresMouseEvents)
    }

    @Test(arguments: [false, true])
    func migratesRadioPreferenceAndRespectsSubsequentGlobalChanges(enabled: Bool) throws {
        let suite = "DockSoundWaveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = UserDefaults.Key.soundWaveEffectDisplay
        #expect(SoundWavePreference.read(in: defaults))
        defaults.set(try JSONEncoder().encode(enabled), forKey: key)
        #expect(SoundWavePreference.read(in: defaults) == enabled)
        #expect(defaults.object(forKey: key) as? Bool == enabled)
        defaults.set(!enabled, forKey: key)
        #expect(SoundWavePreference.read(in: defaults) == !enabled)
    }

    private let primary = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let bottom = CGRect(x: 40, y: 1000, width: 1840, height: 70)
    private let magnifiedBottom = CGRect(x: -109, y: 1000, width: 2138, height: 70)

    @Test func revealedMagnifiedDockClipsToDisplayWidth() throws {
        let placement = try #require(DockSoundWavePlacement.resolve(
            axFrame: magnifiedBottom, screens: [primary], dockHit: true
        ))
        #expect(placement.edge == .bottom)
        #expect(placement.frame == CGRect(x: 0, y: 10, width: 1920, height: 70))
    }

    @Test func hiddenMagnifiedDockStillRequiresAHit() {
        #expect(DockSoundWavePlacement.resolve(
            axFrame: magnifiedBottom, screens: [primary], dockHit: false
        ) == nil)
    }

    @Test(arguments: [10, 1840])
    func magnifiedSideDockClipsToDisplayHeight(x: Int) throws {
        let frame = CGRect(x: x, y: -109, width: 70, height: 1298)
        let placement = try #require(DockSoundWavePlacement.resolve(
            axFrame: frame, screens: [primary], dockHit: true
        ))
        #expect(placement.edge == (x == 10 ? .left : .right))
        #expect(placement.frame == CGRect(x: x, y: 0, width: 70, height: 1080))
    }

    @Test func magnifiedSecondaryDockDoesNotSpillOntoPrimaryDisplay() throws {
        let secondary = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let frame = CGRect(x: -1549, y: 1000, width: 1658, height: 70)
        let placement = try #require(DockSoundWavePlacement.resolve(
            axFrame: frame, screens: [primary, secondary], dockHit: true
        ))
        #expect(placement.edge == .bottom)
        #expect(placement.frame == CGRect(x: -1440, y: 10, width: 1440, height: 70))
    }

    @Test func bottomDockPreservesInsetAndFlipsAccessibilityCoordinates() throws {
        let placement = try #require(DockSoundWavePlacement.resolve(
            axFrame: bottom, screens: [primary], dockHit: true
        ))
        #expect(placement.edge == .bottom)
        #expect(placement.frame == CGRect(x: 40, y: 10, width: 1840, height: 70))
    }

    @Test(arguments: [10, 1840])
    func verticalDockUsesTheMatchingEdge(x: Int) throws {
        let frame = CGRect(x: x, y: 120, width: 70, height: 810)
        let placement = try #require(DockSoundWavePlacement.resolve(
            axFrame: frame, screens: [primary], dockHit: true
        ))
        #expect(placement.edge == (x == 10 ? .left : .right))
        #expect(placement.frame == CGRect(x: x, y: 150, width: 70, height: 810))
    }

    @Test func offsetSecondaryDisplayUsesPrimaryScreenTopAsOrigin() throws {
        let secondary = CGRect(x: -1440, y: -300, width: 1440, height: 900)
        let frame = CGRect(x: -1300, y: 1300, width: 1160, height: 70)
        let placement = try #require(DockSoundWavePlacement.resolve(
            axFrame: frame, screens: [primary, secondary], dockHit: true
        ))
        #expect(placement.edge == .bottom)
        #expect(placement.frame == CGRect(x: -1300, y: -290, width: 1160, height: 70))
    }

    @Test func autoHiddenDockRejectsStaleVisibleBounds() {
        #expect(DockSoundWavePlacement.resolve(axFrame: bottom, screens: [primary], dockHit: false) == nil)
    }

    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 1920, height: 1080),
        CGRect(x: 40, y: 1050, width: 1840, height: 70),
        CGRect(x: -30, y: 120, width: 70, height: 810),
        CGRect(x: 1900, y: 120, width: 70, height: 810),
        CGRect(x: 40, y: 1100, width: 1840, height: 70),
        CGRect(x: 40, y: 500, width: 1840, height: 70),
        CGRect(x: 900, y: 120, width: 70, height: 810),
        CGRect(x: 40, y: 10, width: 1840, height: 70),
        CGRect(x: 40, y: 1000, width: 1840, height: 0),
        CGRect(x: CGFloat.nan, y: 1000, width: 1840, height: 70)
    ])
    func rejectsUnusableBounds(frame: CGRect) {
        #expect(DockSoundWavePlacement.resolve(axFrame: frame, screens: [primary], dockHit: true) == nil)
    }

    @Test func missingScreensCannotProduceAPlacement() {
        #expect(DockSoundWavePlacement.resolve(axFrame: bottom, screens: [], dockHit: true) == nil)
    }
}
