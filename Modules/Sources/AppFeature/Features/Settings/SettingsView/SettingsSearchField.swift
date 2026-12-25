//
//  SettingsSearchField.swift
//  OnlySwitch
//

import Extensions
import SwiftUI

/// The search field of the Settings sidebar and the Customize page, kept in the content instead of the
/// window toolbar.
///
/// Do not replace it with `.searchable(placement: .toolbar)`. Leaving the page then swaps the Settings
/// window's toolbar while its field is still being edited. Ending an input method session (such as Pinyin)
/// spins a nested run loop, SwiftUI re-enters its toolbar update, removes the same observer twice and crashes.
struct SettingsSearchField: View {
    let prompt: String
    @Binding var text: String
    /// Whether ⌘F focuses this field. Turn it off where ⌘F belongs to something else.
    var respondsToFindShortcut = false
    /// Return in the field. It doesn't fire while an input method is composing.
    var onSubmit: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit(onSubmit)
                .onExitCommand(perform: clear)
            if !text.isEmpty {
                Button("Clear".localized(), systemImage: "xmark.circle.fill", action: clear)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: .capsule)
        .background {
            if respondsToFindShortcut {
                Button(prompt, action: focus)
                    .keyboardShortcut("f", modifiers: .command)
                    .focusable(false)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    private func clear() {
        text = ""
    }

    private func focus() {
        isFocused = true
    }
}
