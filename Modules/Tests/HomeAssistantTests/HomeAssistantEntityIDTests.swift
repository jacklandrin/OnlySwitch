import Testing
@testable import HomeAssistant

struct HomeAssistantEntityIDTests {
    @Test(arguments: [
        ("light.desk_lamp", "light", "Desk Lamp"),
        ("sensor.temperature_2", "sensor", "Temperature 2"),
        ("input_boolean.guests", "input_boolean", "Guests"),
    ])
    func splitsValidIDs(text: String, domain: String, name: String) throws {
        let id = try entityID(text)
        #expect(id.rawValue == text)
        #expect(id.domain == domain)
        #expect(id.readableName == name)
    }

    @Test(arguments: [
        "", "light", ".desk", "light.", "light.desk.lamp", "Light.Desk", "light.desk lamp", "light.desk/../lamp",
        "light.desk\n", "light.lämpchen", #"light."desk"#, " light.desk",
    ])
    func rejectsInvalidIDs(text: String) {
        #expect(HomeAssistantEntityID(text) == nil)
    }

    @Test func limitsLength() {
        let longest = "light." + String(repeating: "a", count: 249)
        #expect(HomeAssistantEntityID(longest)?.rawValue == longest)
        #expect(HomeAssistantEntityID(longest + "a") == nil)
    }
}
