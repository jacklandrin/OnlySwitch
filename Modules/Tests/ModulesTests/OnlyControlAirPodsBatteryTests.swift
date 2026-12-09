import Testing
@testable import OnlyControl

struct OnlyControlAirPodsBatteryTests {
    @Test func parsesCaseLeftRightAndOrdersLeftRightCase() {
        #expect(OnlyControlAirPodsBattery.parse("45 80 75") == [
            .init(component: .left, fraction: 0.8), .init(component: .right, fraction: 0.75), .init(component: .case, fraction: 0.45),
        ])
    }

    @Test func negativeValuesMeanUnavailableAndAreDropped() {
        #expect(OnlyControlAirPodsBattery.parse("-1 100 -1") == [.init(component: .left, fraction: 1.0)])
    }

    @Test func allUnavailableIsEmpty() {
        #expect(OnlyControlAirPodsBattery.parse("-1 -1 -1") == [])
    }

    @Test func zeroIsAValidLevelNotUnavailable() {
        #expect(OnlyControlAirPodsBattery.parse("0 0 -1") == [
            .init(component: .left, fraction: 0), .init(component: .case, fraction: 0),
        ])
    }

    @Test func clampsAndIgnoresExtraOrMissingValues() {
        #expect(OnlyControlAirPodsBattery.parse("") == [])
        #expect(OnlyControlAirPodsBattery.parse("130") == [.init(component: .case, fraction: 1.0)])
        #expect(OnlyControlAirPodsBattery.parse("10 20 30 40").count == 3)
        #expect(OnlyControlAirPodsBattery.parse("50 60") == [
            .init(component: .left, fraction: 0.6), .init(component: .case, fraction: 0.5),
        ])
    }

    @Test(arguments: ["45 80 75", "45,80,75", "Case: 45% Left: 80% Right: 75%", " 45  80  75 "])
    func toleratesSeparatorsAndLabels(info: String) {
        #expect(OnlyControlAirPodsBattery.parse(info).map(\.component) == [.left, .right, .case])
    }

    @Test func levelIdentityIsTheComponent() {
        #expect(OnlyControlAirPodsBattery.Level(component: .right, fraction: 0.3).id == .right)
    }
}
