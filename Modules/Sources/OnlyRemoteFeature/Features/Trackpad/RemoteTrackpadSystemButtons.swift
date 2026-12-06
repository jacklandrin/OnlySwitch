import RemoteCore
import SwiftUI

/// iPad shortcuts for the four-finger system gestures, which iPadOS often claims before the trackpad sees them.
struct RemoteTrackpadSystemButtons: View {
    let isEnabled: Bool
    let onTap: (RemoteTrackpadSystemGesture) -> Void

    private static let gestures: [RemoteTrackpadSystemGesture] = [
        .previousSpace, .missionControl, .appExpose, .nextSpace,
    ]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Self.gestures, id: \.self) { gesture in
                button(for: gesture)
            }
        }
        .disabled(isEnabled == false)
    }

    @ViewBuilder
    private func button(for gesture: RemoteTrackpadSystemGesture) -> some View {
        let button = Button {
            onTap(gesture)
        } label: {
            Label(Self.title(for: gesture), systemImage: Self.symbol(for: gesture))
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        if #available(iOS 26, *) {
            button.buttonStyle(.glass)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private static func title(for gesture: RemoteTrackpadSystemGesture) -> LocalizedStringKey {
        switch gesture {
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .previousSpace: "Previous Space"
        case .nextSpace: "Next Space"
        }
    }

    private static func symbol(for gesture: RemoteTrackpadSystemGesture) -> String {
        switch gesture {
        case .missionControl: "rectangle.3.group"
        case .appExpose: "rectangle.stack"
        case .previousSpace: "chevron.left.square"
        case .nextSpace: "chevron.right.square"
        }
    }
}
