import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantDisplayValueTests {
    private let german = Locale(identifier: "de_DE")

    private func shown(_ value: String, unit: String? = nil, deviceClass: String? = nil) throws -> String {
        var sensor = try makeEntity("sensor.a")
        sensor.attributes.unit = unit
        sensor.attributes.deviceClass = deviceClass
        return sensor.displayValue(value, locale: german, timeZone: .gmt)
    }

    @Test(arguments: [
        ("21.5", "21,5 °C"), ("-3.50", "-3,50 °C"), ("1234", "1.234 °C"), ("nan", "nan °C"), ("0x1A", "0x1A °C"),
    ])
    func numbersWithAUnitUseTheLocale(value: String, expected: String) throws {
        #expect(try shown(value, unit: "°C") == expected)
    }

    @Test func textWithoutAUnitStaysAsSent() throws {
        #expect(try shown("0012") == "0012")
        #expect(try shown("heat_cool") == "heat_cool")
    }

    @Test(arguments: ["2027-01-02T13:45:00+00:00", "2027-01-02T13:45:00.123456+00:00"])
    func timestampsAreShownAsDates(value: String) throws {
        let text = try shown(value, deviceClass: "timestamp")
        #expect(text != value)
        #expect(text.contains("13:45"))
        #expect(text.contains("2027"))
    }
}
