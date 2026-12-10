//
//  RadioStationSwitch.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/12/9.
//

import AppKit
import CoreData
import Switches
import OnlySwitchPersistence
import OSLog
import Extensions

let defaultRadioStations = [
    ["title":"Country Radio", "url":"https://live.leanstream.co/CKRYFM"],
    ["title":"Dance UK", "url":"http://uk2.internet-radio.com:8024/stream"],
    ["title":"Box UK", "url":"http://51.75.170.46:6191/stream"]
]

final class RadioStationSwitch:SwitchProvider, @unchecked Sendable {
    static let shared = RadioStationSwitch()
    var type: SwitchType = .radioStation
    weak var delegate: SwitchDelegate?
    private var managedObjectContext:NSManagedObjectContext?
    
    let radio: RadioPlaybackController

    init() {
        self.managedObjectContext = PersistenceController.shared.container.viewContext
        // The app creates this switch on the main thread, like every other playback singleton.
        self.radio = MainActor.assumeIsolated {
            RadioPlaybackController(playback: .liveValue, catalog: .live)
        }
    }

    @MainActor
    func operateSwitch(isOn: Bool) async throws {
        guard Preferences.shared.radioEnable else {return}
        if isOn {
            radio.play()
        } else {
            radio.pause()
        }
    }

    @MainActor
    func currentStatus() async -> Bool {
        return radio.isPlaying
    }

    @MainActor
    func currentInfo() async -> String {
        return radio.item.title
    }
    
    func isVisible() -> Bool {
        return Preferences.shared.radioEnable
    }
    
    private func firstRadioRun() -> Bool {
//        RadioStations.fetchResult.forEach{ station in
//            managedObjectContext?.delete(station)
//            PersistenceController.shared.saveContext()
//        }
        let hasRun = UserDefaults.standard.bool(forKey: UserDefaults.Key.hasRunRadio)
        if !hasRun {
            UserDefaults.standard.set(true, forKey: UserDefaults.Key.hasRunRadio)
            UserDefaults.standard.synchronize()
        }
        return !hasRun
    }
    
    func setDefaultRadioStations() {
        do {
            try PersistenceController.shared.requireStore()
        } catch {
            Logger.persistence.error("OnlySwitch default radio stations could not be saved: \(error)")
            return
        }
        if firstRadioRun() {
            guard let managedObjectContext = managedObjectContext else {
                fatalError("No Managed Object Context Available")
            }
            for radioDic in defaultRadioStations {
                let radio = RadioStations(context:managedObjectContext)
                radio.title = radioDic["title"]!
                radio.url = radioDic["url"]!
                radio.id = UUID()
                radio.timestamp = Date()
            }
            PersistenceController.shared.saveContext()
        }
    }
}
