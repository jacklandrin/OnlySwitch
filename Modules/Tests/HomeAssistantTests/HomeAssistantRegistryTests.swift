import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantRegistryTests {
    @Test func readsEntityList() throws {
        let entries = try #require(HomeAssistantRegistry.parseEntries(Data(Fixtures.entityRegistry.utf8)))
        #expect(entries == [
            try entityID("light.desk_lamp"): HomeAssistantRegistryEntry(name: "Registry Lamp", areaID: "office", deviceID: "dev-lamp"),
            try entityID("sensor.lamp_signal"): HomeAssistantRegistryEntry(deviceID: "dev-lamp", isHiddenByDefault: true),
            try entityID("number.lamp_fade"): HomeAssistantRegistryEntry(deviceID: "dev-lamp", isHiddenByDefault: true),
            try entityID("switch.pump"): HomeAssistantRegistryEntry(isHiddenByDefault: true),
            try entityID("scene.movie"): HomeAssistantRegistryEntry(),
        ])
    }

    /// The number only has a meaning through `entity_categories`.
    @Test func categoryNumberIsLookedUp() throws {
        let entries = HomeAssistantRegistry.parseEntries(Data(#"""
        {"entity_categories":{"0":"something_new","4":"diagnostic"},
         "entities":[{"ei":"sensor.a","ec":0},{"ei":"sensor.b","ec":4},{"ei":"sensor.c","ec":9}]}
        """#.utf8))
        #expect(entries?[try entityID("sensor.a")]?.isHiddenByDefault == false)
        #expect(entries?[try entityID("sensor.b")]?.isHiddenByDefault == true)
        #expect(entries?[try entityID("sensor.c")]?.isHiddenByDefault == false)
    }

    @Test func readsDevicesAndAreas() {
        #expect(HomeAssistantRegistry.parseDevices(Data(Fixtures.deviceRegistry.utf8)) == [
            "dev-lamp": HomeAssistantDevice(id: "dev-lamp", name: "Lamp by the Window", areaID: "living_room"),
            "dev-pump": HomeAssistantDevice(id: "dev-pump", name: "Pump"),
        ])
        #expect(HomeAssistantRegistry.parseAreas(Data(Fixtures.areaRegistry.utf8)) == [
            "living_room": HomeAssistantArea(id: "living_room", name: "Living Room"),
            "office": HomeAssistantArea(id: "office", name: "Office"),
        ])
    }

    @Test func oneBadItemDoesNotSpoilTheList() throws {
        let entries = HomeAssistantRegistry.parseEntries(Data(#"{"entities":[{"ei":5},"x",{"ei":"light.ok","ai":7}]}"#.utf8))
        #expect(entries == [try entityID("light.ok"): HomeAssistantRegistryEntry()])
        #expect(HomeAssistantRegistry.parseDevices(Data(#"[{"name":"No id"},{"id":"d","area_id":"a"}]"#.utf8))
            == ["d": HomeAssistantDevice(id: "d", name: nil, areaID: "a")])
        #expect(HomeAssistantRegistry.parseAreas(Data(#"[null,{"area_id":"a","name":"A"}]"#.utf8))
            == ["a": HomeAssistantArea(id: "a", name: "A")])
    }

    @Test(arguments: ["null", "{}", #""text""#, "{", #"{"entities":{}}"#])
    func malformedListsAreNil(payload: String) {
        let data = Data(payload.utf8)
        #expect(HomeAssistantRegistry.parseEntries(data) == nil)
        #expect(HomeAssistantRegistry.parseDevices(data) == nil)
        #expect(HomeAssistantRegistry.parseAreas(data) == nil)
    }

    @Test(arguments: [
        ("Friendly", "Registry", "Friendly"),
        (nil, "Registry", "Registry"),
        ("", "Registry", "Registry"),
        (nil, nil, "Desk Lamp"),
    ] as [(String?, String?, String)])
    func choosesName(friendly: String?, registry: String?, expected: String) throws {
        let id = try entityID("light.desk_lamp")
        let sut = HomeAssistantRegistry(entries: [id: HomeAssistantRegistryEntry(name: registry)])
        let state = HomeAssistantEntityState(state: .on, attributes: HomeAssistantAttributes(friendlyName: friendly))
        #expect(sut.entity(id, state: state).name == expected)
    }

    @Test func joinsStateAndEntry() throws {
        let id = try entityID("light.desk_lamp")
        let sut = HomeAssistantRegistry(entries: [
            id: HomeAssistantRegistryEntry(areaID: "office", deviceID: "dev", isHiddenByDefault: true),
        ])
        let attributes = HomeAssistantAttributes(friendlyName: "Lamp", brightness: 3)
        #expect(sut.entity(id, state: HomeAssistantEntityState(state: .on, attributes: attributes)) == HomeAssistantEntity(
            id: id, name: "Lamp", state: .on, attributes: attributes, areaID: "office", deviceID: "dev", isHiddenByDefault: true
        ))
    }

    @Test func namesAreUntrustedText() throws {
        let id = try entityID("light.desk_lamp")
        func name(_ text: String) -> String {
            let state = HomeAssistantEntityState(state: .on, attributes: HomeAssistantAttributes(friendlyName: text))
            return HomeAssistantRegistry().entity(id, state: state).name
        }
        #expect(name("Desk\u{0} \u{1B}Lamp\u{7}") == "Desk Lamp")
        #expect((1...255).contains(name(String(repeating: "x", count: 10_000)).count))
    }
}
