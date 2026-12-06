import SwiftUI

/// Small "Plus" capsule shown next to settings that need OnlyRemote Plus.
struct RemotePlusBadge: View {
    var body: some View {
        Text("Plus")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
            .foregroundStyle(Color.accentColor)
            .accessibilityLabel("Requires OnlyRemote Plus")
    }
}
