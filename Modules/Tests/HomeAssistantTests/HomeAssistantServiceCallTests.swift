import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantServiceCallTests {
    private static let allActions: [HomeAssistantAction] = [.turnOn, .turnOff, .setBrightness(percent: 50), .run, .press]

    @Test(arguments: [
        ("light.a", HomeAssistantAction.turnOn, "turn_on"), ("light.a", .turnOff, "turn_off"),
        ("switch.a", .turnOn, "turn_on"), ("switch.a", .turnOff, "turn_off"),
        ("input_boolean.a", .turnOn, "turn_on"), ("input_boolean.a", .turnOff, "turn_off"),
        ("fan.a", .turnOn, "turn_on"), ("fan.a", .turnOff, "turn_off"),
        ("scene.a", .run, "turn_on"), ("script.a", .run, "turn_on"),
        ("button.a", .press, "press"),
    ])
    func allowedCalls(id: String, action: HomeAssistantAction, service: String) throws {
        let entity = try makeEntity(id)
        let call = try HomeAssistantServiceCall.make(action, for: entity)
        #expect(call.domain == id.split(separator: ".").first.map(String.init))
        #expect(call.service == service)
        #expect(call.entityID == entity.id)
        #expect(call.brightness == nil)
    }

    @Test(arguments: [
        "lock", "alarm_control_panel", "cover", "climate", "media_player", "input_button", "sensor", "binary_sensor",
        "valve", "siren", "automation", "homeassistant", "shell_command", "lights",
    ])
    func otherDomainsAreReadOnly(domain: String) throws {
        let entity = try makeEntity("\(domain).a", colorModes: ["brightness"])
        #expect(entity.control == .readOnly)
        for action in Self.allActions {
            #expect(throws: HomeAssistantCommandError.notSupported) { try HomeAssistantServiceCall.make(action, for: entity) }
        }
    }

    @Test(arguments: [
        ("switch.a", [HomeAssistantAction.run, .press, .setBrightness(percent: 50)]),
        ("fan.a", [.run, .press, .setBrightness(percent: 50)]),
        ("light.a", [.run, .press]),
        ("scene.a", [.turnOn, .turnOff, .press, .setBrightness(percent: 50)]),
        ("script.a", [.turnOn, .turnOff, .press]),
        ("button.a", [.turnOn, .turnOff, .run]),
    ])
    func actionsThatDoNotFitThrow(id: String, actions: [HomeAssistantAction]) throws {
        let entity = try makeEntity(id, colorModes: ["brightness"])
        for action in actions {
            #expect(throws: HomeAssistantCommandError.notSupported) { try HomeAssistantServiceCall.make(action, for: entity) }
        }
    }

    @Test(arguments: [
        ("light.a", ["brightness"], HomeAssistantControl.light(dimmable: true)),
        ("light.a", ["onoff", "color_temp"], .light(dimmable: true)),
        ("light.a", ["onoff"], .light(dimmable: false)),
        ("light.a", ["unknown"], .light(dimmable: false)),
        ("light.a", [], .light(dimmable: false)),
        ("switch.a", ["brightness"], .toggle),
        ("input_boolean.a", [], .toggle),
        ("fan.a", [], .toggle),
        ("scene.a", [], .run),
        ("script.a", [], .run),
        ("button.a", [], .press),
    ])
    func controlOfEntity(id: String, modes: [String], control: HomeAssistantControl) throws {
        #expect(try makeEntity(id, colorModes: modes).control == control)
    }

    @Test(arguments: [(1, "turn_on", 3), (50, "turn_on", 128), (100, "turn_on", 255), (0, "turn_off", nil)] as [(Int, String, Int?)])
    func brightnessCalls(percent: Int, service: String, raw: Int?) throws {
        // The lamp is off: moving the slider turns it on.
        let lamp = try makeEntity("light.a", state: .off, colorModes: ["brightness"])
        let call = try HomeAssistantServiceCall.make(.setBrightness(percent: percent), for: lamp)
        #expect(call.service == service)
        #expect(call.brightness == raw)
    }

    @Test func brightnessNeedsADimmableLight() throws {
        let lamp = try makeEntity("light.a", colorModes: ["onoff"])
        #expect(throws: HomeAssistantCommandError.notSupported) {
            try HomeAssistantServiceCall.make(.setBrightness(percent: 50), for: lamp)
        }
    }

    @Test(arguments: [-1, 101, Int.min, Int.max])
    func brightnessOutsideItsRangeThrows(percent: Int) throws {
        let lamp = try makeEntity("light.a", colorModes: ["brightness"])
        #expect(throws: HomeAssistantCommandError.invalidValue) {
            try HomeAssistantServiceCall.make(.setBrightness(percent: percent), for: lamp)
        }
    }

    /// A scene that never ran is `unknown`, which must not block it.
    @Test(arguments: [("scene.a", HomeAssistantAction.run), ("script.a", .run), ("button.a", .press)])
    func unknownStateOnlyBlocksSwitching(id: String, action: HomeAssistantAction) throws {
        let call = try HomeAssistantServiceCall.make(action, for: makeEntity(id, state: .unknown))
        #expect(call.entityID.rawValue == id)
        #expect(call.service.isEmpty == false)
        #expect(throws: HomeAssistantCommandError.unavailable) {
            try HomeAssistantServiceCall.make(.turnOn, for: makeEntity("switch.a", state: .unknown))
        }
    }

    @Test(arguments: [("light.a", HomeAssistantAction.turnOn), ("switch.a", .turnOff), ("scene.a", .run), ("button.a", .press)])
    func unavailableBlocksEverything(id: String, action: HomeAssistantAction) throws {
        let entity = try makeEntity(id, state: .unavailable)
        #expect(throws: HomeAssistantCommandError.unavailable) { try HomeAssistantServiceCall.make(action, for: entity) }
    }

    @Test func encodesTheWholeCall() throws {
        let lamp = try makeEntity("light.a", state: .on, colorModes: ["brightness"])
        let dim = try HomeAssistantServiceCall.make(.setBrightness(percent: 50), for: lamp)
        #expect(try json(HomeAssistantRequest.call(dim).json(id: 12)) == json(#"""
        {"id":12,"type":"call_service","domain":"light","service":"turn_on","service_data":{"brightness":128},"target":{"entity_id":"light.a"}}
        """#))
        let run = try HomeAssistantServiceCall.make(.run, for: makeEntity("scene.movie"))
        #expect(try json(HomeAssistantRequest.call(run).json(id: 13)) == json(#"""
        {"id":13,"type":"call_service","domain":"scene","service":"turn_on","target":{"entity_id":"scene.movie"}}
        """#))
    }

    @Test(arguments: [(1, 1), (2, 1), (3, 1), (127, 50), (128, 50), (254, 100), (255, 100)])
    func percentFromRaw(raw: Int, percent: Int) {
        #expect(HomeAssistantBrightness.percent(fromRaw: raw) == percent)
    }

    @Test func everyPercentSurvivesTheRoundTrip() {
        let percents = Array(1...100)
        #expect(percents.map { HomeAssistantBrightness.percent(fromRaw: HomeAssistantBrightness.raw(fromPercent: $0)) } == percents)
    }
}
