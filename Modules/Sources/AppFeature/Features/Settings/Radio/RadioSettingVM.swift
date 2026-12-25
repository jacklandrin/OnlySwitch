//
//  RadioSettingVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/12/9.
//

import Combine
import Extensions

/// Playback preferences shown above the station lists. Stations themselves live in `RadioStationsFeature`.
@MainActor
class RadioSettingVM: ObservableObject {
    private var preferencesPublisher = PreferencesObserver.shared
    @Published private var preferences = PreferencesObserver.shared.preferences
    private var cancellables = Set<AnyCancellable>()

    var sliderValue: Float {
        get {
            preferences.volume
        }
        set {
            // Preferences is a class, so changing its property doesn't fire @Published.
            objectWillChange.send()
            preferences.volume = newValue
        }
    }

    var allowNotificationChangingStation: Bool {
        get {
            preferences.allNotificationChangingStation
        }
        set {
            objectWillChange.send()
            preferences.allNotificationChangingStation = newValue
        }
    }

    var allowNotificationTrack: Bool {
        get {
            preferences.allNotificationTrack
        }
        set {
            objectWillChange.send()
            preferences.allNotificationTrack = newValue
        }
    }

    init() {
        preferencesPublisher.$preferences.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        .store(in: &cancellables)
    }
}
