import AppKit
import ComposableArchitecture
import Extensions
import KeyboardShortcuts
import ScreenGuide
import SwiftUI

struct ScreenGuideSettingsView: View {
    @Bindable var store: StoreOf<ScreenGuideSettingsFeature>
    let onOpenProviders: @MainActor () -> Void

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
                Toggle(text("Screen Guide App Control"), isOn: $store.allowsAppControl)
            } footer: { footer("Screen Guide App Control Footer") }

            Section {
                Toggle(text("Screen Guide Act"), isOn: Binding(
                    get: { store.allowsAct }, set: { store.send(.actToggled($0)) }
                ))
                if store.allowsAct, !store.hasAccessibility {
                    Label(text("Screen Guide Act Needs Accessibility"), systemImage: "exclamationmark.triangle").font(.caption)
                }
            } footer: { footer("Screen Guide Act Footer") }

            Section {
                Toggle(text("Screen Guide Act Unattended"), isOn: Binding(
                    get: { store.actsWithoutConfirming }, set: { store.send(.unattendedToggled($0)) }
                ))
                .disabled(!store.allowsAct)
                .alert(text("Screen Guide Act Unattended Explain Title"), isPresented: $store.isExplainingUnattended) {
                    Button(text("Cancel"), role: .cancel) {}
                    Button(text("Screen Guide Act Turn On")) { store.send(.unattendedConfirmed) }
                } message: { Text(text("Screen Guide Act Unattended Explain Message")) }
            } footer: { footer("Screen Guide Act Unattended Footer") }

            Section {
                LabeledContent {
                    modelMenu
                } label: {
                    Text(text("Screen Guide Model"))
                    if let destination = store.destination { Text(verbatim: destination.displayName) }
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
        .alert(text("Screen Guide Act Explain Title"), isPresented: $store.isExplainingAct) {
            Button(text("Cancel"), role: .cancel) {}
            Button(text("Screen Guide Act Turn On")) { store.send(.actConfirmed) }
        } message: { Text(text("Screen Guide Act Explain Message")) }
        .onAppear {
            store.send(.refresh)
            store.send(.loadModels)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.send(.refresh)
        }
    }

    private var modelMenu: some View {
        Menu {
            ForEach(store.modelGroups) { group in
                Section(group.title) {
                    ForEach(group.models, id: \.self) { model in
                        let choice = ScreenGuideModelChoice(provider: group.id, model: model)
                        Button { store.send(.modelSelected(choice)) } label: {
                            if store.model == choice {
                                Label { Text(verbatim: model) } icon: { Image(systemName: "checkmark") }
                            } else {
                                Text(verbatim: model)
                            }
                        }
                    }
                }
            }
            Divider()
            Button(text("Model Providers"), action: onOpenProviders)
        } label: {
            Text(verbatim: store.model?.model ?? text("Screen Guide Choose Model")).lineLimit(1)
        }
        .fixedSize()
        .accessibilityLabel(Text(text("Screen Guide Model")))
        .accessibilityValue(Text(verbatim: store.model?.model ?? ""))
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
