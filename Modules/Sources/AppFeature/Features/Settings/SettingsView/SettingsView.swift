//
//  SettingView.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/12/9.
//

import SwiftUI
import Aphrodite
import Authenticator
import Utilities
import OnlyAgent
import XcodeCleaner
import AppUninstaller
import ComposableArchitecture
import Screenshots
import Tailscale
import Extensions
import KeyboardShortcuts
import Scheduler
import WebBrowser
import HomeAssistant

struct SettingsView: View {
    @StateObject var settingVM = SettingsVM.shared
    @ObservedObject var langManager = LanguageManager.sharedManager
    @Environment(\.colorScheme) private var colorScheme

    init(settingItem: Binding<SettingsItem?> = .constant(nil)) {
        if let item = settingItem.wrappedValue {
            settingVM.selection = item
        }
    }

    func naviagtionView(currentLang: String) -> some View {
        NavigationView {
            List(selection: $settingVM.selection) {
                ForEach(settingVM.settingItems, id:\.self ) { item in
                    NavigationLink{
                        page(item: item)
                            .navigationTitle(item.titleLocalizationKey.localized())
                    } label:{
                        sidebarRow(item: item, currentLang: currentLang)
                    }
                }
            }
            .listStyle(.sidebar)
        }
        .navigationTitle("Settings".localized())
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button(action: {
                        settingVM.toggleSliderbar()
                    }, label: {
                        Image(systemName: "sidebar.leading")
                    })
                }
            }
    }

    @available(macOS 13.3, *)
    func naviagtionSplitView(currentLang: String) -> some View {
        NavigationSplitView(sidebar: {
            searchableSidebar(currentLang: currentLang)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        }, detail: {
            let selection = settingVM.selection ?? .General
            page(item: selection)
                .navigationTitle(selection.titleLocalizationKey.localized())
        })
    }

    private func searchableSidebar(currentLang: String) -> some View {
        let results = settingVM.searchResults

        return VStack(spacing: 0) {
            SettingsSearchField(
                prompt: "Search Settings".localized(),
                text: $settingVM.searchQuery,
                // The script editor on the Evolution page uses ⌘F for its find bar.
                respondsToFindShortcut: settingVM.selection != .Evolution,
                onSubmit: settingVM.openFirstSearchResult
            )
            .id(currentLang)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            List(selection: $settingVM.sidebarSelection) {
                ForEach(results) { result in
                    NavigationLink(value: result.item) {
                        sidebarRow(item: result.item, currentLang: currentLang, matchedKeys: result.matchedKeys)
                    }
                    .tag(result.item)
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if results.isEmpty {
                    noSearchResults
                        .id(currentLang)
                }
            }
        }
    }

    private var noSearchResults: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.title2)
                .accessibilityHidden(true)
            Text("No Settings Found".localized())
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .padding()
        .accessibilityElement(children: .combine)
    }

    func sidebarRow(item: SettingsItem, currentLang: String, matchedKeys: [String] = []) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(item.iconColor.gradient, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.titleLocalizationKey.localized())
                    .id(currentLang)
                    .lineLimit(2)
                if !matchedKeys.isEmpty {
                    Text(verbatim: matchedKeys.prefix(2)
                        .map { SettingsSearch.displayText(for: $0, localize: { $0.localized() }) }
                        .joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .id(currentLang)
                }
            }
            if settingVM.showsNewBadge(item) {
                SettingsNewBadge()
                    .id(currentLang)
            }
        }
        // The sidebar can be narrower than 190 points: texts must wrap or truncate, not run past its edge.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    func page(item: SettingsItem) -> some View {
        switch item {
            case .AirPods:
                AirPodsSettingView()

            case .Radio:
                RadioSettingView(store: settingVM.radioStationsStore)
                    .id(langManager.currentLang)

            case .Authenticator:
                AuthenticatorSettingsView()

            case .XcodeCleaner:
                ScrollView {
                    XcodeCleanerView(store: settingVM.xcodeCleanerStore, managesScrolling: false)
                        .id(langManager.currentLang)
                }
                .background(.background)

            case .AppUninstaller:
                ScrollView {
                    AppUninstallerView(store: settingVM.appUninstallerStore, managesScrolling: false)
                        .id(langManager.currentLang)
                }
                .background(.background)

            case .Screenshots:
                ScrollView {
                    VStack(spacing: 0) {
                        ScreenshotsSettingsControls(store: settingVM.screenshotsStore, folderPath: settingVM.screenshotsFolderURL.path)
                            .padding(.horizontal, 24)
                            .padding(.top, 20)
                            .frame(maxWidth: 900)
                            .frame(maxWidth: .infinity)
                            .tint(colorScheme == .dark ? .mint : .accentColor)
                        ScreenshotsView(store: settingVM.screenshotsStore, resolvesFlightTarget: false)
                            .id(langManager.currentLang)
                    }
                }
                .background(.background)

            case .Tailscale:
                TailscaleSettingsView(store: settingVM.tailscaleStore)
                    .id(langManager.currentLang)
                    .onReceive(NotificationCenter.default.publisher(for: .changeSettings)) { _ in
                        settingVM.tailscaleStore.send(.refresh)
                    }
                    .onChange(of: settingVM.tailscaleStore.snapshot?.connection) { _, _ in
                        NotificationCenter.default.post(name: .changeSettings, object: nil)
                    }

            case .SystemMonitor:
                SystemMonitorSettingsView()

            case .PomodoroTimer:
                PomodoroTimerSettingView()

            case .Shortcuts:
                ShortcutsSettingsView(store: settingVM.shortcutsStore)

            case .General:
                GeneralView()

            case .Customize:
                CustomizeView()

            case .Tabs:
                TabVisibilitySettingsView()

            case .DesktopPet:
                DesktopPetSettingsView(store: settingVM.desktopPetStore)
                    .id(langManager.currentLang)

            case .ScreenGuide:
                ScreenGuideSettingsView(store: settingVM.screenGuideStore, memory: settingVM.screenGuideMemoryStore) { settingVM.selection = .ModelProviders }
                    .id(langManager.currentLang)

            case .HideMenubarIcons:
                HideMenubarIconsSettingView()

            case .BackNoises:
                BackNoisesSettingView()

            case .KeepAwake:
                KeepAwakeSettingView()

            case .DimScreen:
                DimScreenSettingView()

            case .Evolution:
                EvolutionView(store: settingVM.evolutionStore)

            case .Schedules:
                ScheduleSettingsView(store: settingVM.schedulesStore)
                    .environment(\.locale, Locale(identifier: langManager.currentLang))
                    .id(langManager.currentLang)

            case .Browser:
                BrowserSettingsView(store: settingVM.browserStore)
                    .environment(\.locale, Locale(identifier: langManager.currentLang))
                    .id(langManager.currentLang)

            case .HomeAssistant:
                HomeAssistantSettingsView(store: settingVM.homeAssistantStore)
                    .id(langManager.currentLang)

            case .ModelProviders:
                if #available(macOS 26.0, *) {
                    ModelProviderSettingView()
                } else {
                    EmptyView()
                }

            case .Aphrodite:
                if #available(macOS 26.0, *) {
                    AphroditeSettingsView(store: settingVM.aphroditeStore)
                } else {
                    AphroditeUnavailableView()
                }
            
            case .NightShift:
                NightShiftSettingsView()

            case .KeyLight:
                KeyLightView(store: settingVM.keyLightStore)

            case .PrivilegedAccess:
                PrivilegedAccessView()

            case .iOSRemote:
                RemoteAccessSettingsView(store: settingVM.remoteAccessStore)

            case .About:
                AboutView()
        }
    }

    var body: some View {
        if #available(macOS 13.3, *) {
            naviagtionSplitView(currentLang: langManager.currentLang)
        } else {
            naviagtionView(currentLang: langManager.currentLang)
        }
    }

}

/// The tab shortcut (disabled while the tab is hidden on the Tabs page), the opt-in system screenshot takeover
/// and the collection folder. Toggling collection is a `ScreenshotsFeature` action; the view only reflects `captureStatus`.
private struct ScreenshotsSettingsControls: View {
    let store: StoreOf<ScreenshotsFeature>
    let folderPath: String
    @AppStorage(UserDefaults.Key.showScreenshotsTab) private var showScreenshotsTab = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Open Screenshots Tab".localized())
                Spacer(minLength: 12)
                KeyboardShortcuts.Recorder(for: .openScreenshotsTab)
                    .accessibilityLabel(Text("Open Screenshots Tab".localized()))
            }
            .padding(12)
            .disabled(!showScreenshotsTab)
            Divider().padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Collect System Screenshots".localized())
                    Spacer(minLength: 12)
                    Toggle("Collect System Screenshots".localized(), isOn: Binding(get: { store.captureStatus != .disabled }, set: setCollecting))
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                Text("Screenshots Capture Explanation".localized())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            Divider().padding(.horizontal, 12)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Screenshots Folder".localized())
                    Text(folderPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 12)
                Button("Show in Finder".localized(), action: revealFolder)
            }
            .padding(12)
        }
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private func setCollecting(_ isOn: Bool) { store.send(.captureToggleChanged(isOn)) }
    private func revealFolder() { store.send(.revealFolderTapped) }
}

#if DEBUG
struct SettingView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
    }
}
#endif
