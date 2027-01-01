import AppKit
import ComposableArchitecture
import Extensions
import SwiftUI

struct MenuBarOverflowView: View {
    struct AppArtwork {
        let image: NSImage
        let needsTint: Bool
    }

    let store: StoreOf<MenuBarOverflowFeature>
    private var items: [MenuBarRowItem] { store.orderedItems }
    let collapsed: Bool
    let previews: MenuBarIconPreviews
    let icons: [String: AppArtwork]
    let systemSymbols: [MenuBarRowItem: String]
    let maximumWidth: CGFloat
    let resize: @MainActor (CGFloat) -> Void
    let send: @MainActor (MenuBarOverflowFeature.Action) -> Void
    var iconViews: MenuBarIconViews? = nil

    private static let panelPadding: CGFloat = 12
    private static let rowSpacing: CGFloat = 10
    private static let stripPadding: CGFloat = 5
    private static let itemPadding: CGFloat = 4
    private static let itemSpacing: CGFloat = 0
    private static let buttonWidth: CGFloat = 40
    private static let iconSize: CGFloat = 26

    private enum Target: Hashable {
        case item(MenuBarRowItem)
        case edit, earlier, later, reset, expand
    }

    @FocusState private var focus: Target?
    @State private var selection: MenuBarRowItem?
    @State private var claimedInitialFocus = false
    @Environment(\.layoutDirection) private var layoutDirection

    var fittedWidth: CGFloat {
        Self.panelWidth(
            iconWidths: items.map { iconWidth(for: $0) }, collapsed: collapsed, maximum: maximumWidth,
            canEdit: store.canEdit, editing: store.editing
        )
    }

    static func panelWidth(
        iconWidths: [CGFloat], collapsed: Bool, maximum: CGFloat,
        canEdit: Bool = false, editing: Bool = false
    ) -> CGFloat {
        let count = editing ? 4 : (canEdit ? 1 : 0) + (collapsed ? 1 : 0)
        let controls = CGFloat(count) * (rowSpacing + buttonWidth)
        guard !iconWidths.isEmpty else {
            // Preserve the message's wrapping when resetting a saved layout with no visible items.
            let messageWidth: CGFloat = collapsed ? 360 - rowSpacing - buttonWidth : 320
            return min(maximum, messageWidth + controls)
        }
        let strip = iconWidths.reduce(0, +) + 2 * itemPadding * CGFloat(iconWidths.count)
            + itemSpacing * CGFloat(iconWidths.count - 1) + 2 * stripPadding
        return min(maximum, ceil(strip + controls + 2 * panelPadding))
    }

    private func iconWidth(for item: MenuBarRowItem) -> CGFloat {
        guard let image = previews.images[item] else { return Self.iconSize }
        let aspect = CGFloat(image.width) / CGFloat(image.height)
        return min(154, max(Self.iconSize, Self.iconSize * aspect))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        if #available(macOS 26, *) {
            row.glassEffect(.regular, in: shape)
        } else {
            row.background(.regularMaterial, in: shape)
        }
    }

    private var row: some View {
        HStack(spacing: Self.rowSpacing) {
            if items.isEmpty {
                Text((collapsed
                    ? "Expand the menu bar and hide the icons again to refresh this list."
                    : "No hidden icons. Right-click the divider to hide icons.").localized())
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                iconStrip
            }
            if store.editing {
                tool(.earlier, "Move Earlier".localized(), "arrow.backward")
                tool(.later, "Move Later".localized(), "arrow.forward")
                tool(.reset, "Reset Layout".localized(), "arrow.counterclockwise")
                tool(.edit, "Done".localized(), "checkmark")
            } else {
                if store.canEdit {
                    tool(.edit, "Edit".localized(), "pencil")
                }
                if collapsed {
                    tool(.expand, "Show in Menu Bar".localized(), "arrow.left.and.right")
                }
            }
        }
        .padding(Self.panelPadding)
        .frame(width: fittedWidth)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            // Reordering the window must not reset the focus.
            guard !claimedInitialFocus else { return }
            claimedInitialFocus = true
            focus = items.first.map(Target.item) ?? (collapsed ? .expand : nil)
        }
        .onChange(of: focus) { _, target in
            if !store.editing, case let .item(item) = target { selection = item }
        }
        .onChange(of: fittedWidth) { _, width in resize(width) }
        .onKeyPress(.leftArrow) { moveFocus(by: layoutDirection == .leftToRight ? -1 : 1) }
        .onKeyPress(.rightArrow) { moveFocus(by: layoutDirection == .leftToRight ? 1 : -1) }
        .onKeyPress(.return) {
            guard let focus else { return .ignored }
            perform(focus)
            return .handled
        }
        .onExitCommand {
            if store.editing { perform(.edit) } else { send(.dismiss) }
        }
    }

    private func tool(_ target: Target, _ title: String, _ symbol: String) -> some View {
        Button {
            perform(target)
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 20, height: 20)
        }
        .controlSize(.small)
        .frame(width: Self.buttonWidth)
        .help(title)
        .focused($focus, equals: target)
        .disabled(!enabled(target))
        .layoutPriority(1)
    }

    private var iconStrip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: Self.itemSpacing) {
                    ForEach(items, id: \.self) { item in
                        Button {
                            perform(.item(item))
                        } label: {
                            Label {
                                Text(verbatim: item.name)
                            } icon: {
                                statusImage(for: item)
                            }
                            .labelStyle(.iconOnly)
                            .padding(Self.itemPadding)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .focused($focus, equals: .item(item))
                        .overlay {
                            if store.editing {
                                if selection == item {
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(Color.accentColor, lineWidth: 2)
                                        .allowsHitTesting(false)
                                }
                            } else {
                                SecondaryClickTarget(
                                    action: { send(.showMenu(item)) },
                                    register: { iconViews?.register($0, for: item) }
                                )
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel(Text(verbatim: item.name))
                        .accessibilityAddTraits(store.editing && selection == item ? .isSelected : [])
                        .accessibilityActions {
                            if store.editing {
                                if MenuBarRowLayout.canMove(item, direction: -1, in: items) {
                                    Button("Move Earlier".localized()) { move(item, by: -1) }
                                }
                                if MenuBarRowLayout.canMove(item, direction: 1, in: items) {
                                    Button("Move Later".localized()) { move(item, by: 1) }
                                }
                            } else {
                                Button("Menu".localized()) { send(.showMenu(item)) }
                            }
                        }
                        .help(item.name)
                        .id(item)
                    }
                }
                .padding(Self.stripPadding)
            }
            .onChange(of: focus) { _, target in
                if case let .item(item) = target { reader.scrollTo(item) }
            }
            .onChange(of: items) { _, _ in
                if let selection { reader.scrollTo(selection) }
            }
        }
        .frame(height: 50)
    }

    @ViewBuilder
    private func statusImage(for item: MenuBarRowItem) -> some View {
        if let layers = previews.layers[item] {
            ZStack {
                Image(decorative: layers.outline, scale: 1)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.primary)
                Image(decorative: layers.accents, scale: 1)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
            }
            .frame(width: iconWidth(for: item), height: Self.iconSize)
        } else if let image = previews.images[item] {
            Image(decorative: image, scale: 1)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: iconWidth(for: item), height: Self.iconSize)
        } else if let artwork = icons[item.bundle] {
            Image(nsImage: artwork.image)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .colorMultiply(artwork.needsTint ? Color(red: 0.45, green: 0.74, blue: 1) : .white)
        } else {
            Image(systemName: systemSymbols[item]
                ?? (item.bundle == MenuBarRowProcess.inputMenuBundle ? "keyboard" : "app.dashed"))
                .resizable()
                .scaledToFit()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .foregroundStyle(.blue)
        }
    }

    private func moveFocus(by offset: Int) -> KeyPress.Result {
        var targets = items.map(Target.item)
        if store.editing {
            targets += [Target.earlier, .later, .reset, .edit].filter { enabled($0) }
        } else {
            if store.canEdit { targets.append(.edit) }
            if collapsed { targets.append(.expand) }
        }
        guard !targets.isEmpty else { return .ignored }
        let index = focus.flatMap { targets.firstIndex(of: $0) } ?? 0
        focus = targets[min(max(index + offset, 0), targets.count - 1)]
        return .handled
    }

    private func enabled(_ target: Target) -> Bool {
        switch target {
        case .earlier, .later:
            guard let selection else { return false }
            return MenuBarRowLayout.canMove(selection, direction: target == .earlier ? -1 : 1, in: items)
        case .reset: return store.canReset
        default: return true
        }
    }

    private func perform(_ target: Target) {
        guard enabled(target) else { return }
        switch target {
        case let .item(item):
            if store.editing {
                selection = item
                focus = target
            } else {
                send(.select(item))
            }
        case .edit:
            selection = selection ?? items.first
            send(store.editing ? .finishEditing : .beginEditing)
            focus = selection.map(Target.item) ?? (store.editing ? .reset : (collapsed ? .expand : nil))
        case .earlier, .later:
            if let selection { move(selection, by: target == .earlier ? -1 : 1) }
        case .reset:
            send(.resetLayout)
            focus = selection.map(Target.item) ?? .edit
        case .expand:
            send(.expand)
        }
    }

    private func move(_ item: MenuBarRowItem, by direction: Int) {
        selection = item
        send(.move(item, direction))
        focus = .item(item)
    }

    /// Only claim secondary presses. SwiftUI handles normal clicks, focus and keyboard input.
    struct SecondaryClickTarget: NSViewRepresentable {
        let action: @MainActor () -> Void
        /// Reports the view that marks the icon's position.
        let register: @MainActor (NSView) -> Void

        func makeNSView(context: Context) -> Target {
            let target = Target()
            target.action = action
            register(target)
            return target
        }

        func updateNSView(_ target: Target, context: Context) {
            target.action = action
            register(target)
        }

        final class Target: NSView {
            var action: (@MainActor () -> Void)?

            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

            override func hitTest(_ point: NSPoint) -> NSView? {
                guard let event = NSApp.currentEvent,
                      event.type == .rightMouseDown ||
                      (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
                else { return nil }
                return super.hitTest(point)
            }

            override func rightMouseDown(with event: NSEvent) {
                action?()
            }

            override func mouseDown(with event: NSEvent) {
                if event.modifierFlags.contains(.control) { action?() }
            }
        }
    }
}
