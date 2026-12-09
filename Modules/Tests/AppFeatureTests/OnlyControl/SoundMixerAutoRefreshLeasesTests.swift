import Foundation
import Testing
@testable import AppFeature

struct SoundMixerAutoRefreshLeasesTests {
    @Test func startsEmpty() {
        #expect(SoundMixerAutoRefreshLeases().isEmpty)
    }

    @Test func firstLeaseStartsAndLastReleaseStops() {
        var leases = SoundMixerAutoRefreshLeases()
        let a = UUID(), b = UUID()
        #expect(leases.set(a, active: true) == .start)
        #expect(!leases.isEmpty)
        #expect(leases.set(b, active: true) == .none)
        #expect(leases.set(a, active: false) == .none)
        #expect(leases.set(b, active: false) == .stop)
        #expect(leases.isEmpty)
    }

    @Test func duplicateAndUnknownReleasesAreIgnored() {
        var leases = SoundMixerAutoRefreshLeases()
        let a = UUID()
        #expect(leases.set(a, active: false) == .none)
        #expect(leases.set(a, active: true) == .start)
        #expect(leases.set(a, active: true) == .none)
        #expect(leases.set(UUID(), active: false) == .none)
        #expect(leases.set(a, active: false) == .stop)
        #expect(leases.set(a, active: false) == .none)
    }

    @Test func leasesCanRestartAfterStopping() {
        var leases = SoundMixerAutoRefreshLeases()
        let panel = UUID(), onlyControl = UUID()
        #expect(leases.set(panel, active: true) == .start)
        #expect(leases.set(panel, active: false) == .stop)
        #expect(leases.set(onlyControl, active: true) == .start)
        #expect(leases.set(panel, active: true) == .none)
        #expect(leases.set(onlyControl, active: false) == .none)
        #expect(leases.set(panel, active: false) == .stop)
    }
}
