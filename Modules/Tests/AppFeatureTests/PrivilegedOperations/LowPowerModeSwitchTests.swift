//
//  LowPowerModeSwitchTests.swift
//  OnlySwitchTests
//

import PrivilegedHelperCore
import Switches
import Testing
@testable import AppFeature

struct LowPowerModeSwitchTests {
    private struct Invocation: Equatable, Sendable {
        let operation: PrivilegedOperation
        let enabled: Bool
    }

    @Test(arguments: [true, false])
    @MainActor
    func changingStateUsesOnlyTheTypedLowPowerOperation(enabled: Bool) async throws {
        let invocations = TestMutex<[Invocation]>([])
        let client = PrivilegedOperationClient(
            status: { .enabled },
            installFromInteractiveUI: {},
            removeFromInteractiveUI: {},
            perform: { operation, enabled in
                invocations.withLock { $0.append(.init(operation: operation, enabled: enabled)) }
            },
            openSystemSettings: {}
        )
        let sut = LowPowerModeSwitch(client: client)

        try await sut.operateSwitch(isOn: enabled)

        #expect(invocations.withLock { $0 } == [.init(operation: .lowPowerMode, enabled: enabled)])
    }

    @Test
    @MainActor
    func statusUsesTheUnprivilegedStatusReader() async {
        let reads = TestMutex(0)
        let sut = LowPowerModeSwitch(
            client: .init(),
            statusReader: {
                reads.withLock { $0 += 1 }
                return true
            }
        )

        let status = await sut.currentStatus()

        #expect(status == true)
        #expect(reads.withLock { $0 } == 1)
        #expect(LowpowerModeCMD.status == "pmset -g")
    }

    @Test(arguments: [
        (" powernap             1\n lowpowermode         0\n womp                 1", false),
        (" powernap             1\n lowpowermode         1\n womp                 1", true),
        (" powernap             1\n powermode            0\n womp                 1", false),
        (" powernap             1\n powermode            1\n womp                 1", true),
        // High Power Mode
        (" powernap             1\n powermode            2\n womp                 1", false),
        // `do shell script` returns carriage returns instead of line feeds.
        (" powernap             1\r powermode            1\r womp                 1", true),
        (" lowpowermode         0\n powermode            1", true),
        (" lowpowermode         1\n powermode            2", false),
        (" powernap             1\n womp                 1", false),
        ("", false),
    ])
    func statusIsReadFromEitherPowerModeKey(pmsetOutput: String, isOn: Bool) {
        #expect(LowPowerModeSwitch.isLowPowerModeOn(pmsetOutput: pmsetOutput) == isOn)
    }

    @Test
    @MainActor
    func authorizationFailureIsPropagatedWithoutReportingSuccess() async {
        let client = PrivilegedOperationClient(
            status: { .notInstalled },
            installFromInteractiveUI: {},
            removeFromInteractiveUI: {},
            perform: { _, _ in throw PrivilegedOperationClientError.notInstalled },
            openSystemSettings: {}
        )
        let sut = LowPowerModeSwitch(client: client)

        await #expect(throws: PrivilegedOperationClientError.notInstalled) {
            try await sut.operateSwitch(isOn: true)
        }
    }
}
