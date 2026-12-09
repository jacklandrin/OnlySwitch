//
//  ControlItemReducer.swift
//
//
//  Created by Jacklandrin on 2024/8/24.
//

import AppKit
import Foundation
import Switches
import Defines

public struct ControlItemViewState: Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var copyableSubtitle: Bool
    public var detail: ControlItemDetail?
    public var weight: Int
    public var unitType: UnitType
    public var status: Bool
    public var iconData: Data
    var controlType: ControlType
    public var opacity: Double = 1

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        copyableSubtitle: Bool = false,
        detail: ControlItemDetail? = nil,
        iconData: Data,
        controlType: ControlType,
        status: Bool = false,
        weight: Int = 0,
        unitType: UnitType = .builtIn
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.copyableSubtitle = copyableSubtitle
        self.detail = detail
        self.iconData = iconData
        self.controlType = controlType
        self.status = status
        self.weight = weight
        self.unitType = unitType
    }

    public var interaction: ControlItemInteraction {
        detail.map(ControlItemInteraction.presentDetail) ?? .performControl
    }

    /// Shortcut icons are user-provided artwork, rather than glyphs. Preserve their
    /// original colors instead of applying the tile tint as a template image.
    public var usesTemplateIconRendering: Bool {
        unitType != .shortcuts
    }
}

public extension ControlItemViewState {
    static func preview(id: String = "") -> Self {
        .init(
            id: id,
            title: "Long Long Control Item",
            iconData: NSImage(systemSymbolName: "gear")
                .resizeMaintainingAspectRatio(withSize: NSSize(width: 50, height: 50))!
                .pngData!,
            controlType: .Switch
        )
    }
}
