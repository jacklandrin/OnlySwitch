//
//  EvolutionWidgetModel.swift
//  OnlyWidgetExtension
//
//  Created by Jacklandrin on 2024/6/9.
//

import Foundation
import OnlySwitchPersistence
import Switches

struct EvolutionWidgetModel: Identifiable {
    let id: UUID
    let title: String
    let imageName: String?
    var supportsStatus = false

    init(id: UUID, title: String, imageName: String?, supportsStatus: Bool = false) {
        self.id = id
        self.title = title
        self.imageName = imageName
        self.supportsStatus = supportsStatus
    }

    @MainActor
    init?(entity: EvolutionCommandEntity) {
        guard let id = entity.id, let name = entity.name else { return nil }
        self.init(
            id: id,
            title: name,
            imageName: entity.iconName,
            supportsStatus: entity.itemType == ControlType.Switch.rawValue &&
                entity.statusCommand?.isEmpty == false && entity.trueCondition != nil
        )
    }
}
