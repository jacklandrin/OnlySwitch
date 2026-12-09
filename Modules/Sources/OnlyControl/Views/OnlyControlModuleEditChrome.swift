import ComposableArchitecture
import Extensions
import SwiftUI

/// Edit-mode decoration for one module: remove badge, size menu, wiggle and accessibility actions.
struct OnlyControlModuleEditChrome: ViewModifier {
    let module: OnlyControlResolvedModule
    let isEditing: Bool
    let send: (OnlyControlLayoutFeature.Action) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wiggle = false

    func body(content: Content) -> some View {
        content
            .overlay {
                // Absorbs taps so controls and sliders do not fire while arranging, and keeps a hit area for dragging.
                if isEditing { Color.clear.contentShape(.rect) }
            }
            .rotationEffect(.degrees(isEditing && !reduceMotion ? (wiggle ? wiggleAngle : -wiggleAngle) : 0))
            .overlay(alignment: .topLeading) {
                if isEditing {
                    Button("Remove".localized(), systemImage: "minus.circle.fill") {
                        send(.removeTapped(id: module.id))
                    }
                    .labelStyle(.iconOnly)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .secondary)
                    .font(.title3)
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                    .help("Remove".localized())
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isEditing, module.kind.allowedSizes.count > 1 {
                    OnlyControlSizeMenu(module: module, send: send)
                        .offset(x: 4, y: 4)
                }
            }
            .accessibilityActions {
                if isEditing {
                    Button("Remove".localized()) { send(.removeTapped(id: module.id)) }
                    Button("Move Earlier".localized()) { send(.moveByOne(id: module.id, forward: false)) }
                    Button("Move Later".localized()) { send(.moveByOne(id: module.id, forward: true)) }
                    ForEach(module.kind.allowedSizes, id: \.self) { size in
                        Button(size.titleKey.localized()) { send(.resizeTapped(id: module.id, size: size)) }
                    }
                }
            }
            .onChange(of: isEditing) { _, editing in updateWiggle(editing) }
            // A module added while editing appears mid-edit, so it never sees `isEditing` change.
            .onAppear { if isEditing { updateWiggle(true) } }
    }

    /// Wider modules travel further at their corners, so they tilt less to look equally calm.
    private var wiggleAngle: Double {
        0.6 / Double(max(module.size.span.columns, module.size.span.rows))
    }

    /// A slow, gentle sway. Each module starts at a slightly different moment so the grid does not move in lockstep.
    private func updateWiggle(_ editing: Bool) {
        guard !reduceMotion, editing else {
            withAnimation(.easeOut(duration: 0.2)) { wiggle = false }
            return
        }
        let phase = Double(abs(module.id.hashValue) % 5) * 0.06
        withAnimation(.easeInOut(duration: 0.32).repeatForever(autoreverses: true).delay(phase)) {
            wiggle = true
        }
    }
}
