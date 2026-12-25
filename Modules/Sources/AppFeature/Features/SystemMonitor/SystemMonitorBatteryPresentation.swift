import Extensions
import Foundation
import SystemMonitor

enum SystemMonitorBatteryPresentation {
    static var appLocale: Locale { Locale(identifier: Bundle.currentLanguage()) }

    /// For example "Charging · 1h 20m until full".
    static func detail(_ battery: SystemMonitorBattery, locale: Locale = appLocale) -> String? {
        let time = battery.durationText(locale: locale).map {
            (battery.state == .charging ? "%@ until full" : "%@ remaining").localizedFormat($0)
        }
        let parts = [battery.stateTitleKey?.localized(), time].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// One short fact for narrow rows: the time if known, otherwise the state.
    static func compactDetail(_ battery: SystemMonitorBattery, locale: Locale = appLocale) -> String? {
        battery.durationText(locale: locale) ?? battery.stateTitleKey?.localized()
    }
}
