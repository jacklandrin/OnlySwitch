import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantStateMergeTests {
    private var merge = HomeAssistantStateMerge()
    private let lamp: HomeAssistantEntityID
    private let pump: HomeAssistantEntityID

    init() throws {
        lamp = try entityID("light.desk_lamp")
        pump = try entityID("switch.pump")
    }

    /// Applies one compressed event the way it arrives from the server.
    @discardableResult
    private mutating func apply(_ event: String) throws -> HomeAssistantStateChange {
        let messages = try HomeAssistantMessage.parse(Data(Fixtures.event(id: 1, event).utf8))
        guard case let .event(_, stateEvent) = try #require(messages.first) else {
            Issue.record("Expected an event, got \(messages)")
            return HomeAssistantStateChange()
        }
        return merge.apply(stateEvent)
    }

    @Test mutating func addedEntitiesKeepKnownAttributesOnly() throws {
        let change = try apply(Fixtures.added(#"""
        {"light.desk_lamp":{"s":"on","a":{"friendly_name":"Desk Lamp","brightness":128,"icon":"mdi:lamp",
          "supported_color_modes":["color_temp","hs"],"effect_list":["rainbow"]},"c":"x","lc":1.5},
         "sensor.power":{"s":"12.5","a":{"device_class":"power","unit_of_measurement":"W"}}}
        """#))
        let sensor = try entityID("sensor.power")
        #expect(change == HomeAssistantStateChange(updated: [lamp, sensor]))
        #expect(merge.states == [
            lamp: HomeAssistantEntityState(state: .on, attributes: HomeAssistantAttributes(
                friendlyName: "Desk Lamp", icon: "mdi:lamp", brightness: 128, supportedColorModes: ["color_temp", "hs"]
            )),
            sensor: HomeAssistantEntityState(state: .other("12.5"), attributes: HomeAssistantAttributes(
                deviceClass: "power", unit: "W"
            )),
        ])
    }

    @Test(arguments: [
        ("on", HomeAssistantStateValue.on), ("off", .off), ("unavailable", .unavailable), ("unknown", .unknown),
        ("2026-12-31T10:00:00+00:00", .other("2026-12-31T10:00:00+00:00")),
    ])
    func mapsStates(raw: String, value: HomeAssistantStateValue) {
        #expect(HomeAssistantStateValue(rawValue: raw) == value)
    }

    @Test mutating func changeKeepsOtherValues() throws {
        try apply(Fixtures.added(Fixtures.initialStates))
        let change = try apply(Fixtures.brightnessChange(200))
        #expect(change == HomeAssistantStateChange(updated: [lamp]))
        let state = try #require(merge.states[lamp])
        #expect(state.state == .on)
        #expect(state.attributes == HomeAssistantAttributes(
            friendlyName: "Desk Lamp", brightness: 200, supportedColorModes: ["brightness"]
        ))
        #expect(merge.states[pump]?.state == .off)
    }

    /// Home Assistant either lists the attribute as removed or sends `null`.
    @Test(arguments: [
        #"{"c":{"light.desk_lamp":{"+":{"s":"off"},"-":{"a":["brightness","color_temp"]}}}}"#,
        #"{"c":{"light.desk_lamp":{"+":{"s":"off","a":{"brightness":null}}}}}"#,
    ])
    mutating func turningOffRemovesBrightness(event: String) throws {
        try apply(Fixtures.added(Fixtures.initialStates))
        try apply(event)
        #expect(merge.states[lamp] == HomeAssistantEntityState(state: .off, attributes: HomeAssistantAttributes(
            friendlyName: "Desk Lamp", supportedColorModes: ["brightness"]
        )))
    }

    @Test mutating func addedAgainReplacesTheWholeEntity() throws {
        try apply(Fixtures.added(Fixtures.initialStates))
        try apply(Fixtures.added(#"{"light.desk_lamp":{"s":"unavailable","a":{}}}"#))
        #expect(merge.states[lamp] == HomeAssistantEntityState(state: .unavailable, attributes: HomeAssistantAttributes()))
        #expect(merge.states.count == 2)
    }

    @Test mutating func removes() throws {
        try apply(Fixtures.added(Fixtures.initialStates))
        #expect(try apply(#"{"r":["light.desk_lamp","light.never_seen"]}"#) == HomeAssistantStateChange(removed: [lamp]))
        #expect(Set(merge.states.keys) == [pump])
    }

    @Test mutating func changeOfUnknownEntityIsIgnored() throws {
        try apply(Fixtures.added(#"{"switch.pump":{"s":"off","a":{}}}"#))
        #expect(try apply(Fixtures.brightnessChange(10)) == HomeAssistantStateChange())
        #expect(Set(merge.states.keys) == [pump])
    }

    @Test mutating func badEntitiesAreSkippedAndCounted() throws {
        try apply(Fixtures.added(#"""
        {"light.desk_lamp":{"s":"on","a":{}},"light.no_state":{"a":{}},"light.text":"on","Not An ID":{"s":"on","a":{}}}
        """#))
        #expect(Set(merge.states.keys) == [lamp])
        #expect(merge.skippedCount == 3)
    }

    @Test mutating func unexpectedAttributeTypesAreDropped() throws {
        try apply(Fixtures.added(#"""
        {"light.desk_lamp":{"s":"on","a":{"friendly_name":7,"brightness":"bright","supported_color_modes":null,"icon":"mdi:lamp"}},
         "switch.pump":{"s":"off","a":[]}}
        """#))
        #expect(merge.states[lamp]?.attributes == HomeAssistantAttributes(icon: "mdi:lamp"))
        #expect(merge.states[pump]?.attributes == HomeAssistantAttributes())
        #expect(merge.skippedCount == 0)
    }
}
