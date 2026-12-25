//
//  CustomizeSearchField.swift
//  OnlySwitch
//

import Extensions
import SwiftUI

/// The Customize page's search field, kept in the page instead of the window toolbar.
///
/// Do not replace it with `.searchable(placement: .toolbar)`. Leaving the page then swaps the Settings
/// window's toolbar while its field is still being edited. Ending an input method session (such as Pinyin)
/// spins a nested run loop, SwiftUI re-enters its toolbar update, removes the same observer twice and crashes.
struct CustomizeSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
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
    }

    private func clear() {
        text = ""
    }
}
