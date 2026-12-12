import SwiftUI

/// Edit-mode decoration for one module: remove badge, size menu, wiggle and accessibility actions.
struct RemoteCustomizeEditChrome: ViewModifier {
    let module: RemoteCustomizeModule
    let isEditing: Bool
    let send: (RemoteCustomizeFeature.Action) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wiggle = false

    func body(content: Content) -> some View {
        content
            .overlay {
                // Absorbs taps so switches and sliders do not fire while arranging; also the drag handle.
                if isEditing {
                    Color.clear.contentShape(.rect).onTapGesture { }
                }
            }
            .overlay(alignment: .topLeading) {
                if isEditing {
                    RemoteCustomizeRemoveButton { send(.removeTapped(id: module.id)) }
                        .offset(x: -16, y: -16)
                        // The module's own accessibility actions offer Remove.
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isEditing, module.kind.allowedSizes.count > 1 {
                    RemoteCustomizeSizeMenu(module: module, send: send)
                        .offset(x: 10, y: 10)
                        .accessibilityHidden(true)
                }
            }
            // Move the resolved card and its edit controls together, including their separate glass surfaces.
            .compositingGroup()
            .rotationEffect(.degrees(isEditing && !reduceMotion ? (wiggle ? wiggleAngle : -wiggleAngle) : 0))
            // One focusable element while arranging, so the actions below reach slider modules too
            // (a container never receives VoiceOver focus); operating is off in edit mode anyway.
            .accessibilityElement(children: isEditing ? .combine : .contain)
            .accessibilityActions {
                if isEditing {
                    Button("Done") { send(.backgroundTapped) }
                    Button("Remove") { send(.removeTapped(id: module.id)) }
                    Button("Move Earlier") { send(.moveByOne(id: module.id, forward: false)) }
                    Button("Move Later") { send(.moveByOne(id: module.id, forward: true)) }
                    ForEach(module.kind.allowedSizes, id: \.self) { size in
                        Button(size.title) { send(.resizeTapped(id: module.id, size: size)) }
                    }
                } else {
                    Button("Edit") { send(.longPressRecognized) }
                }
            }
            .accessibilityAction(.escape) { send(.backgroundTapped) }
            .onChange(of: isEditing) { _, editing in updateWiggle(editing) }
            // A module added mid-edit never sees `isEditing` change.
            .onAppear { if isEditing { updateWiggle(true) } }
    }

    /// Wider modules travel further at their corners, so they tilt less.
    private var wiggleAngle: Double {
        0.8 / Double(max(module.size.span.columns, module.size.span.rows))
    }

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

/// Lists the sizes a module allows and marks the current one.
struct RemoteCustomizeSizeMenu: View {
    let module: RemoteCustomizeModule
    let send: (RemoteCustomizeFeature.Action) -> Void

    var body: some View {
        Menu {
            ForEach(module.kind.allowedSizes, id: \.self) { size in
                Button {
                    send(.resizeTapped(id: module.id, size: size))
                } label: {
                    if size == module.size {
                        Label(size.title, systemImage: "checkmark")
                    } else {
                        Text(size.title)
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.caption.bold())
                .frame(width: 28, height: 28)
                .background(.thinMaterial, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text("Size"))
    }
}
