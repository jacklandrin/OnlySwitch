//
//  OnlyControlView.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2024/8/27.
//

import AppKit
import Authenticator
import Combine
import ComposableArchitecture
import SwiftUI
import OnlyControl
import Defines
import Design
import Extensions
import Foundation
import SystemMonitor
import OnlyAgent
import Aphrodite
import XcodeCleaner
import AppUninstaller
import Screenshots
import DisplayBrightness
import Scheduler
import WebBrowser
import HomeAssistant
import Utilities

struct OnlyControlView: View {
    let store: StoreOf<OnlyControlReducer>
    @ObservedObject private var radio = RadioStationSwitch.shared.radio
    @ObservedObject private var authenticatorStore = AuthenticatorStore.shared
    @ObservedObject private var soundMixerVM = SoundMixerVM.shared
    @ObservedObject private var languageManager = LanguageManager.sharedManager
    @State private var aphroditeStore: StoreOf<AphroditeReducer>
    private let sectionRevealStore = SettingsVM.shared.sectionRevealStore
    @State private var sectionViewportHeight: CGFloat?
    @AppStorage(UserDefaults.Key.showClaudeUsageTab) private var showClaudeUsageTab = true
    @AppStorage(UserDefaults.Key.showCodexUsageTab) private var showCodexUsageTab = true
    @AppStorage(UserDefaults.Key.showSystemMonitorTab) private var showSystemMonitorTab = true
    @AppStorage(UserDefaults.Key.showAphroditeTab) private var showAphroditeTab = true
    @AppStorage(UserDefaults.Key.showXcodeCleanerTab) private var showXcodeCleanerTab = true
    @AppStorage(UserDefaults.Key.showAppUninstallerTab) private var showAppUninstallerTab = true
    @AppStorage(UserDefaults.Key.showScreenshotsTab) private var showScreenshotsTab = true
    @AppStorage(UserDefaults.Key.showBrightnessTab) private var showBrightnessTab = true
    @AppStorage(UserDefaults.Key.showMenuBarSpacingTab) private var showMenuBarSpacingTab = true
    @AppStorage(UserDefaults.Key.displayBrightnessEnabled) private var displayBrightnessEnabled = true
    @AppStorage(UserDefaults.Key.showSchedulesTab) private var showSchedulesTab = true
    @AppStorage(UserDefaults.Key.showBrowserTab) private var showBrowserTab = true
    @AppStorage(UserDefaults.Key.showHomeAssistantTab) private var showHomeAssistantTab = true
    @AppStorage(UserDefaults.Key.homeAssistantServerURL) private var homeAssistantServerURL = ""
    @AppStorage(UserDefaults.Key.tabOrder) private var tabOrder = ""

    init(store: StoreOf<OnlyControlReducer>) {
        self.store = store
        _aphroditeStore = State(initialValue: Store(initialState: .init()) { AphroditeReducer() })
    }

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                VisualEffectView(material: .popover, blendingMode: .behindWindow)
                    .allowsHitTesting(false)

                VStack {
                    Spacer()
                    RadioVisualizerHost(isHostVisible: store.isWindowVisible)
                        .frame(width: 800, height: 200)
                        .opacity(0.9)
                }

                VStack(spacing: 0) {
                    if SectionBar.shouldShowBar(for: sections) {
                        OnlyControlSectionBar(
                            sections: sections,
                            selection: selectedSection
                        )
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                    }

                    ScrollView {
                        sectionContent
                    }
                    .frame(maxHeight: .infinity)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: OnlyControlSectionViewportHeightKey.self, value: proxy.size.height)
                    })

                    if isEditingControls {
                        OnlyControlGalleryView(store: store.scope(state: \.layout, action: \.layout))
                            .padding(.horizontal, 24)
                            .padding(.bottom, 12)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if store.selectedSection != .aphrodite {
                        footer
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .animation(.snappy, value: isEditingControls)
            }
            .cornerRadius(15)
            .blur(radius: store.blurRadius)
            .opacity(store.opacity)
            .animation(.interactiveSpring(duration: 0.5), value: store.blurRadius)
            .frame(width: 800, height: 600)
            .ignoresSafeArea()
            .padding(10)
            .task {
                store.send(.availableSectionsChanged(sections))
                store.send(.task)
            }
            .onChange(of: sections) { availableSections in
                store.send(.availableSectionsChanged(availableSections))
            }
            .onAppear(perform: consumeSectionReveal)
            .onChange(of: sectionRevealStore.pending) { _, _ in
                consumeSectionReveal()
            }
            .onPreferenceChange(OnlyControlSectionViewportHeightKey.self) { height in
                sectionViewportHeight = height.isFinite && height > 0 ? height : nil
            }
        }
    }

    private func consumeSectionReveal() {
        guard let request = sectionRevealStore.pending, request.host == .onlyControl else { return }
        if sections.contains(request.section) { store.send(.selectedSectionChanged(request.section)) }
        sectionRevealStore.send(.consumed(.onlyControl))
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch store.selectedSection {
            case .controls:
                OnlyControlControlsPage(store: store)
            case .authenticator:
                authenticatorPage
            case .soundMixer:
                soundMixerPage
            case .systemMonitor:
                systemMonitorPage
            case .claudeUsage:
                claudeUsagePage
            case .codexUsage:
                codexUsagePage
            case .xcodeCleaner:
                XcodeCleanerView(store: SettingsVM.shared.xcodeCleanerStore, managesScrolling: false)
                    .id(languageManager.currentLang)
            case .appUninstaller:
                AppUninstallerView(store: SettingsVM.shared.appUninstallerStore, managesScrolling: false)
                    .id(languageManager.currentLang)
            case .menuBarSpacing:
                MenuBarSpacingPanel(managesScrolling: false)
                    .id(languageManager.currentLang)
            case .brightness:
                DisplayBrightnessView(store: SettingsVM.shared.brightnessStore, managesScrolling: false)
                    .id(languageManager.currentLang)
            case .screenshots:
                ScreenshotsView(store: SettingsVM.shared.screenshotsStore)
                    .id(languageManager.currentLang)
            case .schedules:
                SchedulesPanelView(store: SettingsVM.shared.schedulesStore, compact: false) {
                    SettingsVM.shared.selection = .Schedules
                    SettingsWindow.shared.show()
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 12)
                .environment(\.locale, Locale(identifier: languageManager.currentLang))
                .id(languageManager.currentLang)
            case .browser:
                BrowserPanelView(store: SettingsVM.shared.browserStore, compact: false) {
                    SettingsVM.shared.selection = .Browser
                    SettingsWindow.shared.show()
                }
                .frame(height: max(320, sectionViewportHeight ?? 480))
                .environment(\.locale, Locale(identifier: languageManager.currentLang))
                .id(languageManager.currentLang)
            case .homeAssistant:
                HomeAssistantPanel()
                    .frame(height: max(320, sectionViewportHeight ?? 480))
                    .id(languageManager.currentLang)
            case .aphrodite:
                aphroditePage
        }
    }

    private var authenticatorPage: some View {
        VStack(spacing: 0) {
            AuthenticatorPanelView().padding(.vertical, 8)
        }
    }

    private var soundMixerPage: some View {
        VStack(spacing: 0) {
            SoundMixerPanelView().padding(.vertical, 8)
        }
    }

    private var isEditingControls: Bool {
        store.selectedSection == .controls && store.layout.isEditing
    }

    private var systemMonitorPage: some View {
        VStack(spacing: 0) {
            SystemMonitorPanelView(store: store.scope(state: \.systemMonitor, action: \.systemMonitor))
        }
    }

    private var codexUsagePage: some View {
        VStack(spacing: 0) {
            if #available(macOS 14.0, *) {
                CodexUsagePanelContainer(managesScrolling: false)
            }
        }
    }

    private var claudeUsagePage: some View {
        VStack(spacing: 0) {
            if #available(macOS 14.0, *) {
                ClaudeUsagePanelContainer(managesScrolling: false)
            }
        }
    }

    private var aphroditePage: some View {
        Group {
            if #available(macOS 26.0, *) {
                AphroditePanelView(store: aphroditeStore, maximumRunningHeight: sectionViewportHeight)
            } else {
                AphroditeUnavailableView()
            }
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            if radio.item.streamInfo.isEmpty {
                Text("Only Switch".localized())
                    .bold()
                Text("v\(SystemInfo.majorVersion as! String)")
                    .foregroundStyle(.secondary)
            } else {
                RollingText(
                    text: radio.item.streamInfo,
                    leftFade: 16,
                    rightFade: 16,
                    startDelay: 3
                )
                .frame(height: 20)
            }
            Spacer()
            Button("Settings".localized(), systemImage: "gear") {
                store.send(.openSettings)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .help(Text("Settings".localized()))
            .padding(.trailing, 12)
        }
        .padding(.vertical, 8)
    }

    private var selectedSection: Binding<SectionBar.Section> {
        Binding(
            get: { store.selectedSection },
            set: { store.send(.selectedSectionChanged($0)) }
        )
    }

    private var sections: [SectionBar.Section] {
        SectionBar.sections(
            authenticator: authenticatorStore.enabled,
            soundMixer: soundMixerVM.enabled,
            systemMonitor: showSystemMonitorTab,
            codexUsage: showCodexUsageTab,
            claudeUsage: showClaudeUsageTab,
            aphrodite: showAphroditeTab,
            xcodeCleaner: showXcodeCleanerTab,
            appUninstaller: showAppUninstallerTab,
            screenshots: showScreenshotsTab,
            brightness: showBrightnessTab && displayBrightnessEnabled,
            schedules: showSchedulesTab,
            browser: showBrowserTab,
            menuBarSpacing: showMenuBarSpacingTab,
            homeAssistant: showHomeAssistantTab && HomeAssistantServer.stored(homeAssistantServerURL) != nil,
            order: SectionBar.manageableOrder(from: tabOrder)
        )
    }
}

#Preview {
    OnlyControlView(store: .init(initialState: .init()) {
        OnlyControlReducer()
    })
}

private struct OnlyControlSectionViewportHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
