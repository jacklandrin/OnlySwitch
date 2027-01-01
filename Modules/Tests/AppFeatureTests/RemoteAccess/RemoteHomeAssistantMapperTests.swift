import Foundation
@testable import HomeAssistant
import RemoteCore
import Testing
@testable import AppFeature

/// What a phone sees of the Mac's session.
@MainActor
struct RemoteHomeAssistantMapperTests {
    private func snapshot(
        _ fixture: RemoteHomeAssistantFixture, _ scope: RemoteHomeAssistantScope
    ) -> RemoteHomeAssistantSnapshot {
        RemoteHomeAssistantMapper.snapshot(of: fixture.store.state, for: .init(id: UUID(), scope: scope))
    }

    // MARK: - Scope

    @Test func theScopeDecidesWhatIsSent() throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["light.ticked", "sensor.hidden", "switch.gone"])
        fixture.connect([
            try haEntity("light.ticked", "A"), try haEntity("sensor.hidden", "B", hidden: true),
            try haEntity("switch.unticked", "C"),
        ])
        func ids(_ scope: RemoteHomeAssistantScope) -> Set<String> { Set(snapshot(fixture, scope).entities.map(\.id)) }

        #expect(ids(.all) == ["light.ticked", "sensor.hidden"], "Ticked ones, also hidden ones")
        #expect(ids(.entities(["switch.unticked", "light.ticked"])) == ["switch.unticked", "light.ticked"])
        #expect(ids(.all(and: ["switch.unticked", "light.ticked"])) == ["light.ticked", "sensor.hidden", "switch.unticked"])
        #expect(ids(.entities(["switch.gone", "light.never", "no id", ""])).isEmpty)
        #expect(ids(.none).isEmpty)
        #expect(snapshot(fixture, .all).status == .connected)

        // The gallery offers only the ticked ones.
        let marks = snapshot(fixture, .all(and: ["switch.unticked"])).entities.filter(\.isSelected).map(\.id)
        #expect(Set(marks) == ["light.ticked", "sensor.hidden"])
    }

    @Test func aSnapshotNamesItsSubscription() throws {
        let fixture = try RemoteHomeAssistantFixture()
        let id = UUID()
        #expect(RemoteHomeAssistantMapper.snapshot(of: fixture.store.state, for: .init(id: id, scope: .all)) == .init(
            subscriptionID: id, status: .connecting, entities: []
        ))
    }

    @Test func entitiesComeInTheOrderAndPlacesOfTheTab() throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["light.b", "light.a", "switch.pump", "sensor.loose"])
        let registry = HomeAssistantRegistry.fixture
        fixture.connect([
            try haEntity("light.b", "B", area: "office"), try haEntity("light.a", "A", area: "office"),
            try haEntity("switch.pump", "Pump", device: "dev"), try haEntity("sensor.loose", "Loose"),
            try haEntity("light.extra", "AA", area: "office"),
        ], registry: registry)
        let entities = snapshot(fixture, .all(and: ["light.extra"])).entities
        #expect(entities.map(\.id) == ["switch.pump", "light.a", "light.extra", "light.b", "sensor.loose"])
        #expect(entities.map(\.section) == ["Cellar", "Office", "Office", "Office", nil])
        #expect(entities.map(\.device) == ["Pump Station", nil, nil, nil, nil])
        let tab = fixture.store.tabSections.flatMap(\.groups).flatMap(\.entities).map(\.id.rawValue)
        #expect(entities.map(\.id).filter { $0 != "light.extra" } == tab)
    }

    /// What a module asks for by id is never the part that is left out.
    @Test func withTooManyEntitiesTheRequestedOnesStay() throws {
        let ticked = (100..<700).map { "light.l\($0)" }
        let fixture = try RemoteHomeAssistantFixture(ticked: ticked)
        let placed = (0..<10).map { "switch.z\($0)" }
        fixture.connect(try (ticked + placed).map { try haEntity($0, $0) })
        let entities = snapshot(fixture, .all(and: placed + ["light.l699"])).entities
        #expect(entities.count == 500)
        #expect(Set(placed + ["light.l699"]).isSubset(of: entities.map(\.id)))
        #expect(snapshot(fixture, .all).entities.map(\.id) == Array(ticked.prefix(500)))
    }

    // MARK: - Connection

    @Test(arguments: [
        (.connecting, .connecting), (.authenticating, .connecting), (.loading, .connecting), (.connected, .connected),
        (.waiting(attempt: 3, .unreachable), .offline), (.waiting(attempt: 1, .certificate), .offline),
        (.needsToken, .needsAttention), (.authenticationFailed, .needsAttention), (.failed(.certificate), .needsAttention),
    ] as [(HomeAssistantPhase, RemoteHomeAssistantSnapshot.Status)])
    func thePhaseBecomesAStatus(phase: HomeAssistantPhase, status: RemoteHomeAssistantSnapshot.Status) throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["switch.pump"])
        fixture.connect([try haEntity("switch.pump", "Pump", state: .on)])
        fixture.report(.phase(phase))
        let sent = snapshot(fixture, .all)
        #expect(sent.status == status)
        // The last known values stay, but nothing can be operated.
        #expect(sent.entities.map(\.name) == ["Pump"])
        #expect(sent.entities.map(\.canOperate) == [status == .connected])
    }

    @Test func withoutAServerThereIsNothing() throws {
        #expect(snapshot(try RemoteHomeAssistantFixture(isConfigured: false), .all).status == .notConfigured)
        let fixture = try RemoteHomeAssistantFixture(ticked: ["switch.pump"])
        fixture.connect([try haEntity("switch.pump")])
        fixture.store.send(.settings(.delegate(.serverChanged(nil))))
        let removed = snapshot(fixture, .entities(["switch.pump"]))
        #expect(removed.status == .notConfigured)
        #expect(removed.entities.isEmpty)
    }

    @Test func aMissingEntityDiffersFromAnUnreachableOne() throws {
        let fixture = try RemoteHomeAssistantFixture()
        fixture.connect([try haEntity("switch.pump")])
        let scope = RemoteHomeAssistantScope.entities(["switch.pump", "light.gone"])
        let connected = snapshot(fixture, scope)
        #expect(connected.status == .connected)
        #expect(connected.entities.map(\.id) == ["switch.pump"])
        fixture.report(.phase(.waiting(attempt: 1, .unreachable)))
        #expect(snapshot(fixture, scope).status == .offline)
        #expect(snapshot(fixture, scope).entities.map(\.id) == ["switch.pump"])
    }

    // MARK: - Entities

    @Test(arguments: [
        ("light.lamp", .dimmableLight), ("light.plain", .toggle), ("switch.a", .toggle), ("input_boolean.a", .toggle),
        ("fan.a", .toggle), ("scene.a", .run), ("script.a", .run), ("button.a", .press),
        ("lock.a", .readOnly), ("cover.a", .readOnly), ("sensor.a", .readOnly),
    ] as [(String, RemoteHomeAssistantEntity.Control)])
    func controlsFollowTheMac(id: String, control: RemoteHomeAssistantEntity.Control) throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: [id])
        fixture.connect([try haEntity(id, state: .off)])
        let entity = try #require(snapshot(fixture, .all).entities.first)
        #expect(entity.control == control)
        #expect(entity.canOperate == (control != .readOnly))
        #expect(entity.brightness == (control == .dimmableLight ? 0 : nil))
    }

    @Test(arguments: [
        (.on, "on", true), (.off, "off", true), (.unavailable, "unavailable", false), (.unknown, "unknown", false),
        (.other("idle"), "idle", true),
    ] as [(HomeAssistantStateValue, String, Bool)])
    func statesAreSentAsReported(state: HomeAssistantStateValue, text: String, canOperate: Bool) throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["switch.pump"])
        fixture.connect([try haEntity("switch.pump", state: state)])
        let entity = try #require(snapshot(fixture, .all).entities.first)
        #expect(entity.state == text)
        #expect(entity.canOperate == canOperate)
    }

    @Test func aSensorKeepsWhatThePhoneNeedsToFormatIt() throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["sensor.warmth"])
        var sensor = try haEntity("sensor.warmth", "Warmth", state: .other("21.5"))
        sensor.attributes.unit = "°C"
        sensor.attributes.deviceClass = "temperature"
        fixture.connect([sensor])
        #expect(snapshot(fixture, .all).entities == [.init(
            id: "sensor.warmth", name: "Warmth", state: "21.5", unit: "°C", deviceClass: "temperature",
            section: "Sensor", symbol: "sensor", control: .readOnly, isSelected: true, canOperate: false
        )])
    }

    /// A phone sees what the slider of the Mac shows, not the values a lamp passes through.
    @Test func brightnessIsThatOfTheMacsSlider() throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["light.lamp"])
        let lamp = try haID("light.lamp")
        fixture.connect([try haEntity("light.lamp", state: .on, raw: 128)])
        #expect(snapshot(fixture, .all).entities.first?.brightness == 50)
        fixture.store.send(.brightnessChanged(lamp, 80))
        fixture.change(try haEntity("light.lamp", state: .on, raw: 140))
        #expect(snapshot(fixture, .all).entities.first?.brightness == 80)
    }

    // MARK: - Security

    @Test(arguments: [
        HomeAssistantPhase.waiting(attempt: 7, .certificate), .failed(.notHomeAssistant), .authenticationFailed, .connected,
    ])
    func neitherAddressNorErrorsAreSent(phase: HomeAssistantPhase) throws {
        let fixture = try RemoteHomeAssistantFixture(ticked: ["switch.pump"])
        fixture.connect([try haEntity("switch.pump")])
        fixture.report(.phase(phase))
        var state = fixture.store.state
        state.errors = [try haID("switch.pump"): .rejected(code: "secret-code")]
        // Fixed, because a random one could contain the port.
        let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        let sent = RemoteHomeAssistantMapper.snapshot(of: state, for: .init(id: id, scope: .all))
        #expect(sent.entities.count == 1)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sent)) as? [String: Any])
        #expect(Set(object.keys) == ["subscriptionID", "status", "entities"])
        let text = String(describing: object)
        for secret in ["secret", "8123", "certificate", "notHomeAssistant", "authentication"] {
            #expect(text.contains(secret) == false)
        }
    }
}

extension HomeAssistantRegistry {
    static let fixture = HomeAssistantRegistry(
        devices: ["dev": .init(id: "dev", name: "Pump Station", areaID: "cellar")],
        areas: ["office": .init(id: "office", name: "Office"), "cellar": .init(id: "cellar", name: "Cellar")]
    )
}
