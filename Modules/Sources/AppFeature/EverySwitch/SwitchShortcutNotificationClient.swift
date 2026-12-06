import Dependencies
import Extensions
import Foundation
import OSLog
import UserNotifications

struct SwitchShortcutNotificationClient: Sendable, DependencyKey {
    var deliver: @Sendable (_ title: String, _ subtitle: String) async -> Void

    static let liveValue = Self { title, subtitle in
        let center = UNUserNotificationCenter.current()
        do {
            let settings = await center.notificationSettings()
            switch settings.authorizationStatus {
            case .notDetermined:
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
            case .authorized, .provisional:
                break
            case .denied:
                return
            @unknown default:
                return
            }

            let content = UNMutableNotificationContent()
            content.title = title
            content.subtitle = subtitle
            try await center.add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            )
        } catch {
            Logger.internalSwitch.error("Shortcut notification failed: \(error.localizedDescription)")
        }
    }

    static let testValue = Self { _, _ in }
}

extension DependencyValues {
    var switchShortcutNotification: SwitchShortcutNotificationClient {
        get { self[SwitchShortcutNotificationClient.self] }
        set { self[SwitchShortcutNotificationClient.self] = newValue }
    }
}
