//
//  RefreshNotification.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2024/9/22.
//
import ComposableArchitecture
import Switches
import Foundation

extension Effect {
    static func onSwitchListChanged(perform action: @escaping @autoclosure () -> Action) -> Self {
        @Dependency(\.switchNotificationCenter) var center
        return .publisher {
            center.publisher(for: .changeSettings)
                .map { _ in action()}
        }
    }

    static func singleItemChanged(perform action: @escaping (SwitchType) -> Action) -> Self {
        @Dependency(\.switchNotificationCenter) var center
        return .publisher {
            center.publisher(for: .refreshSingleSwitchStatus)
                .compactMap {
                    if let type = $0.object as? SwitchType {
                        return action(type)
                    } else {
                        return nil
                    }
                }
        }
    }
}

/// Carries the changes of the switches. Tests get a center of their own, so that the ones
/// running at the same time do not refresh each other's stores.
private enum SwitchNotificationCenterKey: DependencyKey {
    static var liveValue: NotificationCenter { .default }
    static var testValue: NotificationCenter { NotificationCenter() }
}

extension DependencyValues {
    var switchNotificationCenter: NotificationCenter {
        get { self[SwitchNotificationCenterKey.self] }
        set { self[SwitchNotificationCenterKey.self] = newValue }
    }
}
