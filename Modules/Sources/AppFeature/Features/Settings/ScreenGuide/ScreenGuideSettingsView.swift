import AppKit
import ComposableArchitecture
import KeyboardShortcuts
import ScreenGuide
import SwiftUI

struct ScreenGuideSettingsView: View {
    @Bindable var store: StoreOf<ScreenGuideSettingsFeature>
    let onChooseModel: @MainActor () -> Void

    var body: some View {
        Form {
            Section {
                LabeledContent(text("Screen Guide Shortcut")) {
                    KeyboardShortcuts.Recorder(for: .askAboutScreen)
                        .accessibilityLabel(Text(text("Screen Guide Shortcut")))
                }
                Picker(text("Screen Guide Capture"), selection: $store.captureScope) {
                    Text(text("Screen Guide Window")).tag(ScreenGuideScope.window)
                    Text(text("Screen Guide Display")).tag(ScreenGuideScope.display)
                }
            } footer: { footer("Screen Guide Shortcut Footer") }

            Section {
                LabeledContent(text("Screen Guide Model")) {
                    HStack {
                        if let destination = store.destination { Text(verbatim: destination.displayName) }
                        Button(text("Screen Guide Choose Model"), action: onChooseModel)
                    }
                }
                Button(text("Screen Guide Reset Consent")) { store.send(.resetConsentTapped) }
                    .disabled(!store.hasConsent)
            } footer: { footer("Screen Guide Consent Footer") }

            Section {
                permission("Screen Guide Screen Recording", store.hasScreenRecording, .allowScreenRecordingTapped)
                permission("Screen Guide Accessibility", store.hasAccessibility, .allowAccessibilityTapped)
            } header: { Text(text("Screen Guide Permissions")) } footer: { footer("Screen Guide Permissions Footer") }
        }
        .formStyle(.grouped)
        .onAppear { store.send(.refresh) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.send(.refresh)
        }
    }

    private func permission(_ key: String, _ isAllowed: Bool, _ action: ScreenGuideSettingsFeature.Action) -> some View {
        LabeledContent(text(key)) {
            if isAllowed {
                Label(text("Screen Guide Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(text("Screen Guide Allow")) { store.send(action) }
            }
        }
    }

    private func footer(_ key: String) -> some View {
        Text(text(key)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
