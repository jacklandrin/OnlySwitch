//
//  OnlyControlReducer+Dashboard.swift
//  OnlySwitch
//

import AppKit
import ComposableArchitecture
import Defines
import Extensions
import OnlyControl
import Switches

extension OnlyControlReducer {
    func refreshDashboard() -> EffectOf<Self> {
        .run { @MainActor send in
            let switches = client.fetchSwitchList()
            for switchControl in switches {
                if switchControl.switchType == .tailscale {
                    await switchControl.refresh()
                } else {
                    let isOn = await switchControl.switchOperator.currentStatus()
                    switchControl.isOn = isOn
                }
            }
            let shortcuts = client.fetchShortcutsList()
            let evolutions = client.fetchEvolutionList()
            for evolutionControl in evolutions {
                await evolutionControl.refresh()
            }

            let allUnits: [BarProvider] = switches + shortcuts + evolutions

            let orderDic = UserDefaults.standard.dictionary(forKey: UserDefaults.Key.onlyControlOrderWeight) as? [String: Int] ?? [String: Int]()

            let items: [ControlItemViewState] = allUnits.compactMap { (unit: BarProvider) -> ControlItemViewState? in
                if let switchVM = unit as? SwitchBarVM {
                    guard !switchVM.isHidden else {
                        return nil
                    }

                    let key = "switch-" + switchVM.id
                    let weight = orderDic[key] ?? switchVM.weight
                    let image = (switchVM.isOn ? switchVM.onImage : switchVM.offImage) ?? NSImage(named: "shortcuts_icon")!

                    return ControlItemViewState(
                        id: switchVM.id,
                        title: switchVM.barName.localized(),
                        detail: switchVM.switchType == .authenticator ? .authenticator : nil,
                        iconData: image
                            .resizeMaintainingAspectRatio(withSize: NSSize(width: 60, height: 60))!
                            .pngData!,
                        controlType: switchVM.controlType,
                        status: switchVM.isOn,
                        weight: weight,
                        unitType: .builtIn
                    )
                } else if let shortcutVM = unit as? ShortcutsBarVM {
                    guard !shortcutVM.isHidden else {
                        return nil
                    }

                    let key = "shortcuts-" + shortcutVM.id
                    let weight = orderDic[key] ?? shortcutVM.weight
                    let image = shortcutVM.iconPNGData.flatMap(NSImage.init(data:)) ?? NSImage(named: "shortcuts_icon")!

                    return ControlItemViewState(
                        id: shortcutVM.id,
                        title: shortcutVM.barName,
                        iconData: image
                            .resizeMaintainingAspectRatio(withSize: NSSize(width: 60, height: 60))!
                            .pngData!,
                        controlType: .Button,
                        status: false,
                        weight: weight,
                        unitType: .shortcuts
                    )
                } else if let evolutionVM = unit as? EvolutionBarVM {
                    let key = "evolution-" + evolutionVM.id
                    let weight = orderDic[key] ?? evolutionVM.weight
                    let imageName = evolutionVM.iconName ??
                    (
                        evolutionVM.controlType == .Switch
                        ? "lightswitch.on.square"
                        : "button.programmable.square.fill"
                    )
                    let image = NSImage(systemSymbolName: imageName)

                    return ControlItemViewState(
                        id: evolutionVM.id,
                        title: evolutionVM.barName,
                        iconData: image
                            .resizeMaintainingAspectRatio(withSize: NSSize(width: 60, height: 60))!
                            .pngData!,
                        controlType: evolutionVM.controlType,
                        status: evolutionVM.isOn,
                        weight: weight,
                        unitType: .evolution
                    )
                } else {
                    return nil
                }
            }

           await send(.updateItems(allUnits, items, switches))
        }
    }
}

struct SecondaryInformationRequest: Sendable {
    let id: String
    let provider: any SwitchProvider
}
