import Foundation
import RemoteCore

extension SystemMonitorBattery {
    /// For example "Charging · 1h 20m until full".
    func detailText(locale: Locale = .autoupdatingCurrent) -> String? {
        let time = durationText(locale: locale).map {
            state == .charging ? String(localized: "\($0) until full") : String(localized: "\($0) remaining")
        }
        let title = stateTitleKey.map { String(localized: String.LocalizationValue($0)) }
        let parts = [title, time].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
