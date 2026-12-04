//
//  SmallWidget.swift
//  OnlyWidgetExtension
//
//  Created by Jacklandrin on 2024/2/5.
//

import Defines
import Extensions
import SwiftUI

struct SmallWidget: View {
    private let unitType: UnitType
    private let id: String
    private let title: String
    private let image: NSImage?
    private let switchState: WidgetSwitchState?

    init(
        type: UnitType = .builtIn,
        id: String,
        title: String,
        image: NSImage? = nil,
        switchState: WidgetSwitchState? = nil
    ) {
        self.unitType = type
        self.id = id
        self.title = title
        self.image = image
        self.switchState = switchState
    }

    var body: some View {
        Link(destination: URL(string: "onlyswitch://run?type=\(unitType.rawValue)&id=\(id)")!) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let icon = image ?? NSImage(named: "logo") {
                        Image(nsImage: icon)
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                    } else {
                        Image(systemName: "lightswitch")
                            .font(.title3)
                    }
                }
                .frame(width: 23, height: 23)
                .frame(width: 38, height: 38)
                .background(.primary.opacity(0.08), in: Circle())
                .accessibilityHidden(true)

                Spacer(minLength: 4)

                Text(title.localized())
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                if let switchState {
                    WidgetStateIndicator(state: switchState)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title.localized()))
        .accessibilityValue(Text(switchState?.widgetLabel ?? ""))
    }
}
