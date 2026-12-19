import Foundation
import RemoteCore
import Switches
import Testing
@testable import AppFeature

@MainActor
struct ScreenTestSwitchTests {
    private let id = RemoteControlID(kind: .builtIn, value: "67108864")

    @Test(.bug(id: 242))
    func repeatedStartsKeepTheOriginalCloseButtonWorking() async throws {
        let display = TestDisplay()
        let control = display.makeSwitch()
        try await control.operateSwitch(isOn: true)
        let close = try #require(display.closeButtons.first)

        try await control.operateSwitch(isOn: true)
        #expect(display.closeButtons.count == 1)
        #expect(await control.currentStatus())

        display.hasAccess = false
        close()
        #expect(await control.currentStatus() == false)
        #expect(display.dismissals == 1)
        #expect(display.accessChecks == 1)
    }

    @Test func stoppingAfterPermissionRevocationDismissesOnceWithoutPrompting() async throws {
        let display = TestDisplay()
        let control = display.makeSwitch()
        try await control.operateSwitch(isOn: true)
        display.hasAccess = false

        try await control.operateSwitch(isOn: false)
        try await control.operateSwitch(isOn: false)

        #expect(display.accessChecks == 1)
        #expect(display.dismissals == 1)
        #expect(await control.currentStatus() == false)
    }

    @Test func staleCloseButtonCannotDismissANewSession() async throws {
        let display = TestDisplay()
        let control = display.makeSwitch()
        try await control.operateSwitch(isOn: true)
        let oldClose = try #require(display.closeButtons.first)
        try await control.operateSwitch(isOn: false)
        try await control.operateSwitch(isOn: true)

        oldClose()

        #expect(await control.currentStatus())
        #expect(display.dismissals == 1)
        let currentClose = try #require(display.closeButtons.last)
        currentClose()
        #expect(display.dismissals == 2)
        #expect(await control.currentStatus() == false)
    }

    @Test func deniedAccessAndFailedPresentationLeaveTheSwitchReadyToRetry() async throws {
        let display = TestDisplay()
        let control = display.makeSwitch()
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control })
        display.hasAccess = false
        let denied = await router.perform(.init(requestID: UUID(), controlID: id, action: .setState(true)))
        #expect(denied.error?.code == .executionFailed)
        #expect(display.presentationAttempts == 0)
        #expect(await control.currentStatus() == false)

        display.hasAccess = true
        display.canPresent = false
        let failed = await router.perform(.init(requestID: UUID(), controlID: id, action: .setState(true)))
        #expect(failed.error?.code == .executionFailed)
        #expect(display.presentationAttempts == 1)
        #expect(await control.currentStatus() == false)

        display.canPresent = true
        try await control.operateSwitch(isOn: true)
        #expect(display.presentationAttempts == 2)
        #expect(await control.currentStatus())
    }

    @Test func localButtonAppearsAsASwitchWithLiveStatusOnOnlyRemote() async throws {
        let control = FakeSwitch(type: .screenTest, visible: true)
        let provider = RemoteCatalogProvider(
            builtIns: { [.screenTest] },
            makeBuiltIn: { _ in control },
            shortcutNames: { [] },
            evolutions: { [] }
        )
        #expect(SwitchType.screenTest.barInfo().controlType == .Button)
        let catalog = try await provider.catalog()
        let descriptor = try #require(catalog[id: id])
        #expect(descriptor.behavior == .switch)
        #expect(descriptor.supportsStatus)
        #expect(try await provider.status(id, 1).isOn == false)
        control.status = true
        #expect(try await provider.status(id, 2).isOn == true)
    }

    @Test func remoteStateChangesAndLegacyTriggersReturnTheActualState() async throws {
        let display = TestDisplay()
        let control = display.makeSwitch()
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control })
        let commands: [(RemoteControlAction, Bool)] = [
            (.setState(true), true), (.trigger, true), (.trigger, true),
            (.setState(false), false)
        ]
        for (action, expectedState) in commands {
            let response = await router.perform(.init(requestID: UUID(), controlID: id, action: action))
            let status = try response.result.get()
            #expect(status?.isOn == expectedState)
            #expect(await control.currentStatus() == expectedState)
        }
        #expect(display.presentationAttempts == 1)
        #expect(display.dismissals == 1)
    }
}

@MainActor
private final class TestDisplay {
    var hasAccess = true
    var canPresent = true
    var accessChecks = 0
    var presentationAttempts = 0
    var closeButtons: [@MainActor () -> Void] = []
    var dismissals = 0

    func makeSwitch() -> ScreenTestSwitch {
        ScreenTestSwitch(
            hasAccess: {
                self.accessChecks += 1
                return self.hasAccess
            },
            present: { onClose in
                self.presentationAttempts += 1
                guard self.canPresent else { return nil }
                self.closeButtons.append(onClose)
                return { self.dismissals += 1 }
            }
        )
    }
}
