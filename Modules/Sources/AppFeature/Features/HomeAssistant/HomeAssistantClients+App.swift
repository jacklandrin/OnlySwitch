import AppKit
import ComposableArchitecture
import Defines
import Extensions
import Foundation
import HomeAssistant
import Network

extension HomeAssistantSettingsClient {
    /// The origin, the option and the selection in `defaults`. Posts `.changeSettings` when the origin changed,
    /// because the tab appears and disappears with it. Removing the origin removes the key.
    ///
    /// The selection is a sorted array of entity ids. Reading skips invalid ids; an empty one removes the key.
    static func app(defaults: UserDefaults, notificationCenter: NotificationCenter) -> Self {
        // UserDefaults is thread-safe.
        nonisolated(unsafe) let defaults = defaults
        return Self(
            serverOrigin: { defaults.string(forKey: UserDefaults.Key.homeAssistantServerURL) },
            setServerOrigin: { origin in
                let key = UserDefaults.Key.homeAssistantServerURL
                guard origin != defaults.string(forKey: key) else { return }
                if let origin {
                    defaults.set(origin, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
                // The observers update views.
                if Thread.isMainThread {
                    notificationCenter.post(name: .changeSettings, object: nil)
                } else {
                    DispatchQueue.main.async {
                        notificationCenter.post(name: .changeSettings, object: nil)
                    }
                }
            },
            showsHidden: { defaults.bool(forKey: UserDefaults.Key.homeAssistantShowsHidden) },
            setShowsHidden: { defaults.set($0, forKey: UserDefaults.Key.homeAssistantShowsHidden) },
            selectedEntities: {
                let stored = defaults.stringArray(forKey: UserDefaults.Key.homeAssistantSelectedEntities) ?? []
                return Set(stored.compactMap { HomeAssistantEntityID($0) })
            },
            setSelectedEntities: { ids in
                let key = UserDefaults.Key.homeAssistantSelectedEntities
                if ids.isEmpty {
                    defaults.removeObject(forKey: key)
                } else {
                    defaults.set(ids.map(\.rawValue).sorted(), forKey: key)
                }
            }
        )
    }
}

extension HomeAssistantSystemEventsClient {
    /// `.didWake` for each wake, `.networkAvailable` when `isNetworkAvailable` turns from false to true. Its
    /// first value only tells the current state. Observers are removed when the stream ends.
    static func app(
        workspaceCenter: NotificationCenter,
        isNetworkAvailable: @escaping @Sendable () -> AsyncStream<Bool>
    ) -> Self {
        return Self(events: {
            AsyncStream { continuation in
                let wake = HomeAssistantWakeObserver(center: workspaceCenter) {
                    continuation.yield(.didWake)
                }
                let availability = isNetworkAvailable()
                let network = Task {
                    var wasAvailable: Bool?
                    for await isAvailable in availability {
                        if wasAvailable == false, isAvailable { continuation.yield(.networkAvailable) }
                        wasAvailable = isAvailable
                    }
                }
                continuation.onTermination = { _ in
                    network.cancel()
                    wake.remove()
                }
            }
        })
    }

    static let app = app(
        workspaceCenter: NSWorkspace.shared.notificationCenter,
        isNetworkAvailable: {
            AsyncStream { continuation in
                let monitor = NWPathMonitor()
                monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
                continuation.onTermination = { _ in monitor.cancel() }
                monitor.start(queue: DispatchQueue(label: "jacklandrin.OnlySwitch.home-assistant.network"))
            }
        }
    )
}

/// Owns one observer token. It is only read in `remove()`, which `NotificationCenter` allows from any thread.
private final class HomeAssistantWakeObserver: @unchecked Sendable {
    private let center: NotificationCenter
    private let token: NSObjectProtocol

    init(center: NotificationCenter, onWake: @escaping @Sendable () -> Void) {
        self.center = center
        token = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { _ in onWake() }
    }

    func remove() {
        center.removeObserver(token)
    }
}

extension HomeAssistantFeature {
    /// The one session of the app, with the preferences, the Keychain and the system's events.
    @MainActor
    static func appStore() -> StoreOf<HomeAssistantFeature> {
        let settings = HomeAssistantSettingsClient.app(defaults: .standard, notificationCenter: .default)
        let credentials = HomeAssistantCredentialClient.app
        let systemEvents = HomeAssistantSystemEventsClient.app
        let state = HomeAssistantFeature.State(
            server: .stored(settings.serverOrigin()), showsHidden: settings.showsHidden(),
            selected: settings.selectedEntities()
        )
        return Store(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: {
            $0.homeAssistantSettingsClient = settings
            $0.homeAssistantCredentialClient = credentials
            $0.homeAssistantSystemEventsClient = systemEvents
            $0.homeAssistantClient = .live(credentials: credentials, systemEvents: systemEvents)
        }
    }
}
