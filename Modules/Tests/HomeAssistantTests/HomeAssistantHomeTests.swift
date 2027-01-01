import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantHomeTests {
    private let areas = [
        "office": HomeAssistantArea(id: "office", name: "Office"),
        "kitchen": HomeAssistantArea(id: "kitchen", name: "Kitchen"),
    ]
    private let devices = ["dev": HomeAssistantDevice(id: "dev", name: "Lamp", areaID: "kitchen")]

    private func home(
        _ entities: [HomeAssistantEntity],
        devices: [String: HomeAssistantDevice] = [:],
        areas: [String: HomeAssistantArea] = [:]
    ) -> HomeAssistantHome {
        HomeAssistantHome(entities: Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0) }), devices: devices, areas: areas)
    }

    private func ids(_ sections: [HomeAssistantSection]) -> [String] {
        sections.flatMap(\.groups).flatMap(\.entities).map(\.id.rawValue)
    }

    @Test func ownAreaComesBeforeDeviceArea() throws {
        let sections = home([
            try makeEntity("light.own", area: "office", device: "dev"),
            try makeEntity("light.inherited", device: "dev"),
            try makeEntity("light.none"),
        ], devices: devices, areas: areas).sections(query: "", showsHidden: false)
        #expect(sections.map(\.kind) == [.area(id: "kitchen"), .area(id: "office"), .other])
        #expect(sections.map(\.title) == ["Kitchen", "Office", nil])
        #expect(ids(sections) == ["light.inherited", "light.own", "light.none"])
    }

    @Test func groupsByDeviceWithLooseEntitiesLast() throws {
        let devices = [
            "b": HomeAssistantDevice(id: "b", name: "Blind"),
            "a": HomeAssistantDevice(id: "a", name: "Air Sensor"),
            "nameless": HomeAssistantDevice(id: "nameless", name: nil),
        ]
        let section = try #require(home([
            try makeEntity("sensor.blind", name: "1", area: "office", device: "b"),
            try makeEntity("sensor.air", name: "2", area: "office", device: "a"),
            try makeEntity("sensor.loose", name: "3", area: "office"),
            try makeEntity("sensor.unlisted", name: "4", area: "office", device: "gone"),
            try makeEntity("sensor.nameless", name: "5", area: "office", device: "nameless"),
        ], devices: devices, areas: areas).sections(query: "", showsHidden: false).first)
        #expect(section.groups.map(\.title) == ["Air Sensor", "Blind", nil])
        #expect(section.groups.map(\.deviceID) == ["a", "b", nil])
        #expect(section.groups.last?.entities.map(\.name) == ["3", "4", "5"])
    }

    @Test func withoutDeviceListThereAreNoDeviceHeaders() throws {
        let sections = home([try makeEntity("light.a", area: "office", device: "dev")], areas: areas)
            .sections(query: "", showsHidden: false)
        #expect(sections.map(\.title) == ["Office"])
        #expect(sections.flatMap(\.groups).map(\.title) == [nil])
    }

    @Test func withoutAreaNamesTheIDIsMadeReadable() throws {
        let sections = home([try makeEntity("light.a", area: "living_room")]).sections(query: "", showsHidden: false)
        #expect(sections.map(\.kind) == [.area(id: "living_room")])
        #expect(sections.map(\.title) == ["Living Room"])
    }

    @Test func withoutAnyAreaEntitiesAreGroupedByDomain() throws {
        let sections = home([
            try makeEntity("switch.a"), try makeEntity("light.b"), try makeEntity("light.a"),
        ]).sections(query: "", showsHidden: false)
        #expect(sections.map(\.kind) == [.domain("light"), .domain("switch")])
        #expect(ids(sections) == ["light.a", "light.b", "switch.a"])
    }

    @Test func hiddenEntitiesAppearOnRequestOrInSearch() throws {
        let sut = home([
            try makeEntity("light.lamp", name: "Lamp"),
            try makeEntity("sensor.lamp_signal", name: "Lamp Signal", hidden: true),
        ])
        #expect(ids(sut.sections(query: "", showsHidden: false)) == ["light.lamp"])
        #expect(ids(sut.sections(query: "  ", showsHidden: false)) == ["light.lamp"])
        #expect(ids(sut.sections(query: "", showsHidden: true)) == ["light.lamp", "sensor.lamp_signal"])
        #expect(ids(sut.sections(query: "signal", showsHidden: false)) == ["sensor.lamp_signal"])
    }

    @Test(arguments: ["cafe", "CAFÉ", " café ", "switch.boiler"])
    func searchIgnoresCaseAndDiacriticsAndMatchesIDs(query: String) throws {
        let sut = home([try makeEntity("switch.boiler", name: "Café Boiler"), try makeEntity("light.desk", name: "Desk")])
        #expect(ids(sut.sections(query: query, showsHidden: false)) == ["switch.boiler"])
        #expect(sut.sections(query: "garage", showsHidden: true).isEmpty)
    }

    /// Dictionaries have no order, so equal names need the id to decide.
    @Test func orderIsStableForEqualNames() throws {
        let numbers = Array(10...40)
        let entities = try numbers.map { try makeEntity("light.lamp_\($0)", name: "Lamp", area: "office") }
        let expected = numbers.map { "light.lamp_\($0)" }
        #expect(ids(home(entities, areas: areas).sections(query: "", showsHidden: false)) == expected)
        #expect(ids(home(entities.reversed(), areas: areas).sections(query: "", showsHidden: false)) == expected)
    }

    @Test func areasWithEqualNamesStaySeparate() throws {
        let areas = ["a1": HomeAssistantArea(id: "a1", name: "Hall"), "a2": HomeAssistantArea(id: "a2", name: "Hall")]
        let sections = home([try makeEntity("light.y", area: "a2"), try makeEntity("light.x", area: "a1")], areas: areas)
            .sections(query: "", showsHidden: false)
        #expect(sections.map(\.id) == [.area(id: "a1"), .area(id: "a2")])
    }

    // MARK: - Selection

    @Test func selectedHiddenEntitiesAreListedWithoutTheOption() throws {
        let ticked = try makeEntity("sensor.ticked", name: "Signal A", hidden: true)
        let sut = home([
            try makeEntity("light.lamp", name: "Lamp"), ticked, try makeEntity("sensor.other", name: "Signal B", hidden: true),
        ])
        #expect(ids(sut.sections(query: "", showsHidden: false, selected: [ticked.id])) == ["light.lamp", "sensor.ticked"])
        #expect(ids(sut.sections(query: "lamp", showsHidden: false, selected: [ticked.id])) == ["light.lamp"])
        #expect(
            ids(sut.sections(query: "signal", showsHidden: false, selected: [ticked.id])) == ["sensor.ticked", "sensor.other"]
        )
    }

    @Test func aSelectionListsExactlyItsKnownEntities() throws {
        let lamp = try makeEntity("light.lamp", name: "Lamp", area: "office")
        let signal = try makeEntity("sensor.signal", name: "Signal", device: "dev", hidden: true)
        let sut = home([lamp, signal, try makeEntity("switch.pump", area: "office")], devices: devices, areas: areas)
        let sections = sut.sections(of: [lamp.id, signal.id, try entityID("light.gone")])
        #expect(sections.map(\.title) == ["Kitchen", "Office"])
        #expect(sections.first?.groups.map(\.title) == ["Lamp"])
        #expect(ids(sections) == ["sensor.signal", "light.lamp"])
        #expect(sut.sections(of: []).isEmpty)
    }

    /// The tab and the settings page must not group the same entity differently.
    @Test func aSelectionWithoutAreasIsGroupedLikeTheCompleteList() throws {
        let loose = try makeEntity("light.loose")
        let sut = home([loose, try makeEntity("light.lamp", area: "office")], areas: areas)
        #expect(sut.sections(of: [loose.id]).map(\.kind) == [.other])
    }
}
