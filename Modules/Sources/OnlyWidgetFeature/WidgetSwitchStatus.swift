import Extensions
import Foundation
import Switches
import WidgetKit

@MainActor
public enum WidgetSwitchStatus {
    public static let builtInKind = "OnlyWidget-BuiltIn"
    public static let evolutionKind = "OnlyWidget-Evolution"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: "\(Bundle.appIdentifier)OnlySwitch.shared")
    }

    private static func key(_ kind: String) -> String {
        "widgetSwitchStatus.v1.\(kind)"
    }

    public static func read(_ kind: String) -> WidgetSwitchStatusSnapshot? {
        guard let data = defaults?.data(forKey: key(kind)) else { return nil }
        return try? JSONDecoder().decode(WidgetSwitchStatusSnapshot.self, from: data)
    }

    public static func publish(_ snapshot: WidgetSwitchStatusSnapshot, kind: String) {
        let previous = read(kind)
        guard previous?.states != snapshot.states ||
                snapshot.updatedAt.timeIntervalSince(previous?.updatedAt ?? .distantPast) >= 60,
              let data = try? JSONEncoder().encode(snapshot)
        else { return }
        defaults?.set(data, forKey: key(kind))
        if previous?.states != snapshot.states ||
            (previous?.expiresAt ?? .distantPast) <= snapshot.updatedAt {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    public static func clear() {
        for kind in [builtInKind, evolutionKind] {
            guard defaults?.object(forKey: key(kind)) != nil else { continue }
            defaults?.removeObject(forKey: key(kind))
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    public static func configuredControls() async throws -> (builtIns: Set<SwitchType>, evolutions: Set<UUID>) {
        let widgets: [WidgetInfo]
        if #available(macOS 15, *) {
            widgets = try await WidgetCenter.shared.currentConfigurations()
        } else {
            widgets = try await withCheckedThrowingContinuation { continuation in
                WidgetCenter.shared.getCurrentConfigurations { result in
                    continuation.resume(with: result)
                }
            }
        }

        var builtIns = Set<SwitchType>()
        var evolutions = Set<UUID>()
        for widget in widgets {
            switch widget.kind {
            case builtInKind:
                if let type = widget.widgetConfigurationIntent(of: SelectBuiltInSwitchesIntent.self)?.builtInSwitch?.type {
                    builtIns.insert(type)
                }
            case evolutionKind:
                if let evolution = widget.widgetConfigurationIntent(of: SelectEvolutionIntent.self)?.evolution,
                   evolution.supportsStatus {
                    evolutions.insert(evolution.id)
                }
            default:
                continue
            }
        }
        return (builtIns, evolutions)
    }
}
