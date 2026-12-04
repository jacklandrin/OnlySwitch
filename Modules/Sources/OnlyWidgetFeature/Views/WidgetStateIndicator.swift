import Extensions
import SwiftUI
import WidgetKit

struct WidgetStateIndicator: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    let state: WidgetSwitchState

    var body: some View {
        Label {
            Text(state.widgetLabel)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(symbolColor)
                .widgetAccentable(state == .on)
        }
        .accessibilityHidden(true)
    }

    private var symbol: String {
        switch state {
        case .on: "checkmark.circle.fill"
        case .off: "circle"
        case .unknown: "questionmark.circle"
        }
    }

    private var symbolColor: Color {
        if state == .on, renderingMode == .fullColor {
            return Color(red: 0.12, green: 0.64, blue: 0.39)
        }
        return state == .on ? .primary : .secondary
    }
}

extension WidgetSwitchState {
    var widgetLabel: String {
        switch self {
        case .on: "On".localized()
        case .off: "Off".localized()
        case .unknown: "State unknown".localized()
        }
    }
}
