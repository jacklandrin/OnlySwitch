import Testing
@testable import AppFeature

@MainActor
struct TopNotchSwitchTests {
    final class Box: @unchecked Sendable { var enabled = false; var calls: [Bool] = [] }

    private func makeSwitch(_ box: Box, coverable: Bool = true) -> TopNotchSwitch {
        TopNotchSwitch(
            isEnabled: { box.enabled },
            setEnabled: { box.enabled = $0; box.calls.append($0) },
            hasCoverableScreen: { coverable }
        )
    }

    @Test("Status reflects the stored preference")
    func status() async {
        let box = Box()
        let sut = makeSwitch(box)
        #expect(await sut.currentStatus() == false)
        box.enabled = true
        #expect(await sut.currentStatus() == true)
    }

    @Test("Operating the switch forwards to the controller")
    func operate() async throws {
        let box = Box()
        let sut = makeSwitch(box)
        try await sut.operateSwitch(isOn: true)
        try await sut.operateSwitch(isOn: false)
        #expect(box.calls == [true, false])
    }

    @Test("Visibility follows screen eligibility")
    func visibility() {
        #expect(makeSwitch(Box(), coverable: true).isVisible())
        #expect(!makeSwitch(Box(), coverable: false).isVisible())
    }
}
