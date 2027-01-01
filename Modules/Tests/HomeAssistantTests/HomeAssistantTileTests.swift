import Extensions
import Foundation
import Testing
@testable import HomeAssistant

/// What a module of Only Control shows and what a click does.
struct HomeAssistantTileTests {
    private func makeState(
        _ entities: HomeAssistantEntity..., phase: HomeAssistantPhase = .connected
    ) throws -> HomeAssistantFeature.State {
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.home.entities = Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0) })
        state.phase = phase
        return state
    }

    private func makeLight(
        state: HomeAssistantStateValue = .on, raw: Int? = 128, modes: [String] = ["brightness"]
    ) throws -> HomeAssistantEntity {
        var light = try makeEntity("light.desk_lamp", name: "Lamp", state: state, colorModes: modes)
        light.attributes.brightness = raw
        return light
    }

    // MARK: - Click

    @Test(arguments: [
        ("light.a", .off, .perform(.turnOn)), ("light.a", .on, .perform(.turnOff)),
        ("switch.a", .off, .perform(.turnOn)), ("switch.a", .on, .perform(.turnOff)),
        ("input_boolean.a", .off, .perform(.turnOn)), ("fan.a", .on, .perform(.turnOff)),
        // A scene that never ran is unknown.
        ("scene.a", .unknown, .perform(.run)), ("script.a", .off, .perform(.run)), ("button.a", .unknown, .perform(.press)),
        ("sensor.a", .other("21"), .openTab), ("lock.a", .other("locked"), .openTab), ("binary_sensor.a", .on, .openTab),
        ("sensor.a", .unavailable, .openTab),
        ("switch.a", .unavailable, .none), ("switch.a", .unknown, .none), ("scene.a", .unavailable, .none),
    ] as [(String, HomeAssistantStateValue, HomeAssistantTile.Tap)])
    func aClickFollowsTheControlAndTheReportedState(
        id: String, state: HomeAssistantStateValue, tap: HomeAssistantTile.Tap
    ) throws {
        let entity = try makeEntity(id, state: state)
        #expect(try makeState(entity).tile(for: entity.id).tap == tap)
    }

    /// A command is never sent later, so there is nothing to click. The tab explains the connection.
    @Test func withoutAConnectionOnlyReadOnlyEntitiesReact() throws {
        let pump = try makeEntity("switch.pump"), sensor = try makeEntity("sensor.signal")
        let state = try makeState(pump, sensor, phase: .waiting(attempt: 2, .unreachable))
        #expect(state.tile(for: sensor.id).tap == .openTab)
        let tile = state.tile(for: pump.id)
        #expect(tile.name == "Name")
        #expect(tile.tap == .none)
        #expect(tile.isEnabled == false)
    }

    @Test(arguments: [HomeAssistantStateValue.on, .off, .unknown, .unavailable], ["switch.a", "scene.a", "sensor.a"])
    func itIsEnabledExactlyIfItCanBeOperated(state: HomeAssistantStateValue, id: String) throws {
        let entity = try makeEntity(id, state: state)
        let session = try makeState(entity)
        #expect(session.tile(for: entity.id).name == "Name")
        #expect(session.tile(for: entity.id).isEnabled == session.canOperate(entity.id))
    }

    // MARK: - Connection

    @Test(arguments: [
        (.connecting, .connecting, "Connecting…"), (.authenticating, .connecting, "Connecting…"),
        (.loading, .connecting, "Connecting…"),
        (.idle, .offline, "Home Assistant is offline"), (.needsToken, .offline, "Home Assistant is offline"),
        (.waiting(attempt: 1, .unreachable), .offline, "Home Assistant is offline"),
        (.authenticationFailed, .offline, "Home Assistant is offline"),
        (.failed(.certificate), .offline, "Home Assistant is offline"),
    ] as [(HomeAssistantPhase, HomeAssistantTile.Status, String)])
    func aKnownEntityStaysDimmedWithoutAConnection(
        phase: HomeAssistantPhase, status: HomeAssistantTile.Status, notice: String
    ) throws {
        let light = try makeLight()
        var state = try makeState(light, phase: phase)
        state.errors = [light.id: .unconfirmed]
        let tile = state.tile(for: light.id)
        #expect(tile.status == status)
        #expect(tile.noticeKey == notice)
        #expect(tile.stateText == nil)
        #expect(tile.name == "Lamp")
        #expect(tile.symbolName == "lightbulb", "An old state is not shown as the present one")
        #expect(tile.isDimmed)
        #expect(tile.isActive == false)
        #expect(tile.percent == 50, "The slider stays, disabled")
    }

    @Test func onlyAConnectedHomeCanMissAnEntity() throws {
        let id = try entityID("light.old_lamp")
        let missing = try makeState().tile(for: id)
        #expect(missing == HomeAssistantTile(
            status: .missing, name: "Old Lamp", symbolName: "lightbulb", noticeKey: "Not found in Home Assistant",
            isActive: false, isDimmed: true, isEnabled: false, isSending: false, tap: .none
        ))
        // After a restart nothing is known yet.
        let offline = try makeState(phase: .waiting(attempt: 1, .unreachable)).tile(for: id)
        #expect(offline.status == .offline)
        #expect(offline.name == "Old Lamp")
        #expect(offline.noticeKey == "Home Assistant is offline")
        #expect(offline.percent == nil)
        #expect(offline.tap == .none)
    }

    @Test func everyNoticeIsATranslatedKey() {
        let keys = ["Connecting…", "Home Assistant is offline", "Not found in Home Assistant"]
        #expect(Set(keys).isSubset(of: HomeAssistantStrings.keys))
    }

    // MARK: - State

    @Test func aConnectedEntityShowsItsState() throws {
        let light = try makeLight()
        #expect(try makeState(light).tile(for: light.id) == HomeAssistantTile(
            status: .connected, name: "Lamp", symbolName: "lightbulb.fill",
            stateText: "Home Assistant State On".localized(), isActive: true, isDimmed: false, isEnabled: true,
            isSending: false, tap: .perform(.turnOff), percent: 50
        ))
        let scene = try makeEntity("scene.movie", name: "Movie", state: .other("2026-12-31T20:00:00+00:00"))
        #expect(try makeState(scene).tile(for: scene.id) == HomeAssistantTile(
            status: .connected, name: "Movie", symbolName: "theatermasks", isActive: false, isDimmed: false,
            isEnabled: true, isSending: false, tap: .perform(.run)
        ))
    }

    @Test func onlyAControlThatIsOnIsActive() throws {
        for (id, isActive) in [("switch.a", true), ("fan.a", true), ("binary_sensor.a", false), ("script.a", false)] {
            let entity = try makeEntity(id, state: .on)
            #expect(try makeState(entity).tile(for: entity.id).isActive == isActive, "\(id)")
        }
    }

    @Test func anUnavailableEntityIsDimmedButNotMissing() throws {
        let pump = try makeEntity("switch.pump", state: .unavailable)
        let tile = try makeState(pump).tile(for: pump.id)
        #expect(tile.status == .connected)
        #expect(tile.isDimmed)
        #expect(tile.stateText == "Unavailable".localized())
        #expect(tile.noticeKey == nil)
    }

    /// As in the tab: the wish is not shown, and another click is allowed.
    @Test func aRunningCommandShowsTheReportedState() throws {
        let pump = try makeEntity("switch.pump", state: .off)
        var state = try makeState(pump)
        state.inFlight = [pump.id]
        let tile = state.tile(for: pump.id)
        #expect(tile.isSending)
        #expect(tile.isActive == false)
        #expect(tile.tap == .perform(.turnOn))
    }

    @Test func aFailedCommandIsExplainedInPlaceOfTheState() throws {
        let pump = try makeEntity("switch.pump", state: .off)
        var state = try makeState(pump)
        state.errors = [pump.id: .unconfirmed]
        let tile = state.tile(for: pump.id)
        #expect(tile.noticeKey == "Not confirmed. Check the device.")
        #expect(tile.stateText == nil)
        #expect(tile.isDimmed == false)
        #expect(tile.isEnabled)
    }

    // MARK: - Brightness

    @Test func theSliderShowsTheDraftThenTheReportedValue() throws {
        let light = try makeLight(raw: 255)
        var state = try makeState(light)
        #expect(state.tile(for: light.id).percent == 100)
        state.drafts = [light.id: .init(percent: 30, isDragging: true)]
        #expect(state.tile(for: light.id).percent == 30)
        let off = try makeLight(state: .off, raw: nil)
        #expect(try makeState(off).tile(for: off.id).percent == 0)
    }

    /// The sizes go by domain, so such a light can be wide. It simply has no slider.
    @Test(arguments: [[], ["onoff"], ["unknown"]])
    func aLightThatCannotBeDimmedHasNoSlider(modes: [String]) throws {
        let light = try makeLight(raw: nil, modes: modes)
        let tile = try makeState(light).tile(for: light.id)
        #expect(tile.percent == nil)
        #expect(tile.tap == .perform(.turnOff))
    }

    // MARK: - Symbols

    @Test(arguments: [
        "light.a", "switch.a", "input_boolean.a", "fan.a", "scene.a", "script.a", "button.a", "lock.a", "sensor.a",
        "binary_sensor.a", "climate.a",
    ])
    func theSymbolOfTheDomainIsTheOneOfAnEntityThatIsOff(id: String) throws {
        let entity = try makeEntity(id, state: .off)
        #expect(entity.id.symbolName == entity.symbolName)
    }
}
