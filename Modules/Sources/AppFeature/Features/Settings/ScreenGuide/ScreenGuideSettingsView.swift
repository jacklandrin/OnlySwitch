import AppKit
import ComposableArchitecture
import Extensions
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
                LabeledContent(text("Screen Guide Talk Shortcut")) {
                    KeyboardShortcuts.Recorder(for: .talkAboutScreen)
                        .accessibilityLabel(Text(text("Screen Guide Talk Shortcut")))
                }
                Picker(text("Screen Guide Speech Language"), selection: $store.speechLocale) {
                    Text(text("Screen Guide Speech Language App")).tag(String?.none)
                    ForEach(store.speechLocaleChoices, id: \.self) { Text(verbatim: name(of: $0)).tag(String?.some($0)) }
                }
            } footer: { footer("Screen Guide Talk Footer") }

            Section {
                Toggle(text("Screen Guide Speak Replies"), isOn: $store.speaksReplies)
            } footer: { footer("Screen Guide Speak Replies Footer") }

            Section {
                Toggle(text("Screen Guide Switch Control"), isOn: $store.allowsSwitchControl)
            } footer: { footer("Screen Guide Switch Control Footer") }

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
                permission("Screen Guide Microphone", store.microphone == .allowed, .microphoneTapped)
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

    private func name(of locale: String) -> String {
        Locale(identifier: Bundle.currentLanguage()).localizedString(forIdentifier: locale) ?? locale
    }

    private func footer(_ key: String) -> some View {
        Text(text(key)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
