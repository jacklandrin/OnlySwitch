import Combine
import Extensions
import Foundation
import Testing
@testable import AppFeature

/// `Preferences` is a class, so `@Published` does not notice changes to its properties.
/// Each settings page must announce them itself, or its controls keep showing the old value (issue #245).
@MainActor
@Suite(.serialized)
struct PreferenceSettingsRefreshTests {
    @Test("Keep Awake settings refresh the page when changed")
    func keepAwake() {
        let vm = KeepAwakeSettingVM()

        expectRefresh(vm, \.currentDuration, key: UserDefaults.Key.autoStopKeepAwakeTime, to: vm.currentDuration == 5 ? 10 : 5)
        expectRefresh(vm, \.scheduleMode, key: UserDefaults.Key.autoStopKeepAwakeMode, to: !vm.scheduleMode)
        expectRefresh(vm, \.afterMode, key: UserDefaults.Key.autoStopKeepAwakeMode, to: !vm.afterMode)
        expectRefresh(vm, \.startDate, key: UserDefaults.Key.autoStopKeepAwakeStartDate, to: vm.startDate.addingTimeInterval(60))
        expectRefresh(vm, \.endDate, key: UserDefaults.Key.autoStopKeepAwakeEndDate, to: vm.endDate.addingTimeInterval(60))
        expectRefresh(vm, \.stopOnSleep, key: UserDefaults.Key.autoStopKeepAwakeOnSleep, to: !vm.stopOnSleep)
    }

    @Test("Dim Screen settings refresh the page when changed")
    func dimScreen() {
        let vm = DimScreenSettingVM()

        expectRefresh(vm, \.currentDuration, key: UserDefaults.Key.autoDimScreenTime, to: vm.currentDuration == 5 ? 10 : 5)
        expectRefresh(vm, \.syncExternalBrightness, key: UserDefaults.Key.syncExternalBrightness, to: !vm.syncExternalBrightness)
    }

    @Test("Night Shift settings refresh the page when changed")
    func nightShift() {
        let vm = NightShiftSettingsVM()

        expectRefresh(vm, \.sliderValue, key: UserDefaults.Key.nightShiftStrength, to: vm.sliderValue == 0.5 ? 0.6 : 0.5)
        expectRefresh(vm, \.isScheduleOn, key: UserDefaults.Key.isNightShiftScheduleOn, to: !vm.isScheduleOn)
        expectRefresh(vm, \.startDate, key: UserDefaults.Key.nightShiftStartDate, to: vm.startDate.addingTimeInterval(60))
        expectRefresh(vm, \.endDate, key: UserDefaults.Key.nightShiftEndDate, to: vm.endDate.addingTimeInterval(60))
    }

    @Test("Back Noises settings refresh the page when changed")
    func backNoises() {
        let vm = BackNoisesSettingVM()

        expectRefresh(vm, \.automaticallyStopPlayNoise, key: UserDefaults.Key.automaticallyStopPlayNoiseTime, to: vm.automaticallyStopPlayNoise == 5 ? 10 : 5)
    }

    @Test("Radio settings refresh the page when changed")
    func radio() {
        let vm = RadioSettingVM()

        expectRefresh(vm, \.allowNotificationChangingStation, key: UserDefaults.Key.allowNotificationChangingStation, to: !vm.allowNotificationChangingStation)
        expectRefresh(vm, \.allowNotificationTrack, key: UserDefaults.Key.allowNotificationTrack, to: !vm.allowNotificationTrack)
    }

    @Test("Pomodoro Timer settings refresh the page when changed")
    func pomodoroTimer() {
        let vm = PomodoroTimerSettingVM()

        expectRefresh(vm, \.restAlert, key: UserDefaults.Key.RestAlert, to: "test")
        expectRefresh(vm, \.workAlert, key: UserDefaults.Key.WorkAlert, to: "test")
        expectRefresh(
            vm, \.allowNotificationAlert, key: UserDefaults.Key.AllowNotificationAlert, to: !vm.allowNotificationAlert
        )
        expectRefresh(vm, \.cycleCount, key: UserDefaults.Key.PTimerCycleCount, to: vm.cycleCount + 1)
    }

    @Test("General settings refresh the page when changed")
    func general() {
        let vm = GeneralVM()

        expectRefresh(vm, \.currentMenubarIcon, key: UserDefaults.Key.menubarIcon, to: "test")
        expectRefresh(vm, \.showDesktopPet, key: UserDefaults.Key.showDesktopPet, to: !vm.showDesktopPet)
        expectRefresh(
            vm, \.checkIfUpdateOnlaunch, key: UserDefaults.Key.checkUpdateOnLaunch, to: !vm.checkIfUpdateOnlaunch
        )
    }

    /// Changes one setting, checks the announcement and the value, then restores what was stored.
    /// Volume, ads and Pomodoro durations are left out: their global notifications reach the live players and
    /// remote hosts of tests running in parallel.
    private func expectRefresh<VM: ObservableObject, Value: Equatable>(
        _ vm: VM,
        _ setting: ReferenceWritableKeyPath<VM, Value>,
        key: String,
        to newValue: Value,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved {
                UserDefaults.standard.set(saved, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        var refreshes = 0
        let observation = vm.objectWillChange.sink { _ in refreshes += 1 }
        defer { observation.cancel() }

        vm[keyPath: setting] = newValue

        #expect(refreshes > 0, sourceLocation: sourceLocation)
        #expect(vm[keyPath: setting] == newValue, sourceLocation: sourceLocation)
    }
}
