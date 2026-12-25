//
//  KeepAwakeSettingVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/8/12.
//

import Foundation

@MainActor
class KeepAwakeSettingVM: ObservableObject {
    var durationSet = [0, 1, 5, 10, 15, 30, 45, 60]
    private var preferencesPublisher = PreferencesObserver.shared
    @Published private var preferences = PreferencesObserver.shared.preferences
    let timeZoneDifference = TimeInterval(TimeZone.current.secondsFromGMT()) - TimeZone.current.daylightSavingTimeOffset()
   
    var scheduleMode:Bool {
        get {
            preferences.autoStopKeepAwakeMode.boolValue
        }
        set {
            // Preferences is a class, so changing its property doesn't fire @Published.
            objectWillChange.send()
            preferences.autoStopKeepAwakeMode = newValue.intValue
        }
    }
    
    var afterMode:Bool {
        get {
            !scheduleMode
        }
        set {
            scheduleMode = !newValue
        }
    }
    
    var currentDuration:Int {
        get {
            preferences.autoStopKeepAwakeTime
        }
        set {
            objectWillChange.send()
            preferences.autoStopKeepAwakeTime = newValue
        }
    }
    
    
    var startDate:Date {
        get {
            let timestamp = preferences.autoStopKeepAwakeStartDate - timeZoneDifference
            return Date(timeIntervalSince1970: timestamp)
        }
        set {
            objectWillChange.send()
            preferences.autoStopKeepAwakeStartDate = newValue.timeIntervalSince1970 + timeZoneDifference
        }
    }
    
    var endDate:Date {
        get {
            let timestamp = preferences.autoStopKeepAwakeEndDate - timeZoneDifference
            return Date(timeIntervalSince1970: timestamp)
        }
        
        set {
            objectWillChange.send()
            preferences.autoStopKeepAwakeEndDate = newValue.timeIntervalSince1970 + timeZoneDifference
        }
    }
    
    var stopOnSleep:Bool {
        get {
            preferences.autoStopKeepAwakeOnSleep
        }
        set {
            objectWillChange.send()
            preferences.autoStopKeepAwakeOnSleep = newValue
        }
    }
    
    var isTomorrow:Bool {
        endDate.timeIntervalSince1970 <= startDate.timeIntervalSince1970
    }
    
    func converTimeDescription(duration:Int) -> String {
        if duration == 0 {
            return "never".localized()
        } else if duration == 1 {
            return "1 minute".localized()
        } else if duration == 60 {
            return "1 hour".localized()
        } else {
            return "\(duration) " + "minutes".localized()
        }
    }
    
    
}
