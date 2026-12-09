import Foundation
import Testing
import Extensions
@testable import OnlyControl

struct OnlyControlLayoutClientTests {
    private func makeDefaults() throws -> UserDefaults {
        let suite = "OnlyControlLayoutClientTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func keyIsStable() {
        #expect(UserDefaults.Key.onlyControlLayout == "onlyControlLayoutKey")
    }

    @Test func missingKeyLoadsAsMissing() throws {
        #expect(OnlyControlLayoutClient.userDefaults(try makeDefaults()).load() == .missing)
    }

    @Test func savedLayoutRoundTrips() throws {
        let defaults = try makeDefaults()
        let client = OnlyControlLayoutClient.userDefaults(defaults)
        let layout = OnlyControlLayout(entries: [.init(id: "brightness", size: .banner)], removedIDs: ["control.switch.1"])
        client.save(layout)
        #expect(client.load() == .loaded(layout))
        #expect(defaults.data(forKey: UserDefaults.Key.onlyControlLayout) != nil)
    }

    @Test func customKeysAreHonoured() throws {
        let defaults = try makeDefaults()
        defaults.set(["switch-1": 4], forKey: "legacy")
        let client = OnlyControlLayoutClient.userDefaults(defaults, key: "layout", legacyKey: "legacy")
        client.save(OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)]))
        #expect(defaults.data(forKey: "layout") != nil)
        #expect(defaults.object(forKey: UserDefaults.Key.onlyControlLayout) == nil)
        #expect(client.legacyOrderWeights() == ["switch-1": 4])
    }

    // Swift Testing arguments must be Sendable, so each unreadable shape is its own test.

    @Test func corruptJSONIsUnreadableAndUntouched() throws {
        let defaults = try makeDefaults()
        let payload = Data("not json".utf8)
        defaults.set(payload, forKey: UserDefaults.Key.onlyControlLayout)
        #expect(OnlyControlLayoutClient.userDefaults(defaults).load() == .unreadable)
        #expect(defaults.data(forKey: UserDefaults.Key.onlyControlLayout) == payload)
    }

    @Test func newerVersionIsUnreadableAndUntouched() throws {
        let defaults = try makeDefaults()
        let payload = Data(#"{"version":2,"entries":[],"removedIDs":[]}"#.utf8)
        defaults.set(payload, forKey: UserDefaults.Key.onlyControlLayout)
        #expect(OnlyControlLayoutClient.userDefaults(defaults).load() == .unreadable)
        #expect(defaults.data(forKey: UserDefaults.Key.onlyControlLayout) == payload)
    }

    @Test func wrongTypeIsUnreadableAndUntouched() throws {
        let defaults = try makeDefaults()
        defaults.set("a string", forKey: UserDefaults.Key.onlyControlLayout)
        #expect(OnlyControlLayoutClient.userDefaults(defaults).load() == .unreadable)
        #expect(defaults.string(forKey: UserDefaults.Key.onlyControlLayout) == "a string")
    }

    @Test func legacyOrderWeightsAreRead() throws {
        let defaults = try makeDefaults()
        defaults.set(["switch-1": 2, "shortcuts-A": 0], forKey: UserDefaults.Key.onlyControlOrderWeight)
        #expect(OnlyControlLayoutClient.userDefaults(defaults).legacyOrderWeights() == ["switch-1": 2, "shortcuts-A": 0])
    }

    @Test func legacyOrderWeightsAreNeverWritten() throws {
        let defaults = try makeDefaults()
        let client = OnlyControlLayoutClient.userDefaults(defaults)
        _ = client.legacyOrderWeights()
        client.save(OnlyControlLayout())
        #expect(defaults.object(forKey: UserDefaults.Key.onlyControlOrderWeight) == nil)
    }

    @Test func missingLegacyOrderWeightsReadAsEmpty() throws {
        #expect(OnlyControlLayoutClient.userDefaults(try makeDefaults()).legacyOrderWeights().isEmpty)
    }

    @Test func malformedLegacyOrderWeightsReadAsEmpty() throws {
        let defaults = try makeDefaults()
        defaults.set("garbage", forKey: UserDefaults.Key.onlyControlOrderWeight)
        #expect(OnlyControlLayoutClient.userDefaults(defaults).legacyOrderWeights().isEmpty)
    }

    @Test func testValueIsInert() {
        let client = OnlyControlLayoutClient.testValue
        #expect(client.load() == .missing)
        #expect(client.legacyOrderWeights().isEmpty)
        client.save(OnlyControlLayout())
    }
}
