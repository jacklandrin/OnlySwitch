//
//  SoundMixerPanelView.swift
//  OnlySwitch
//
//  Created by OnlySwitch on 2026/07/13.
//

import Defines
import SoundMixerEQ
import SwiftUI
import Utilities

// MARK: - Panel

/// The Sound Mixer tab always shows its content. Each source independently discloses its EQ.
struct SoundMixerPanelView: View {

    @ObservedObject private var vm = SoundMixerVM.shared
    @ObservedObject private var languageManager = LanguageManager.sharedManager
    @State private var refreshLease = UUID()
    var body: some View {
        VStack(spacing: 0) {
            headerRow
            Divider()
                .opacity(0.25)
                .frame(height: 1)

            content
        }
        // Polls while the popover is open, so the header count is right before expanding too.
        .onAppear { vm.setAutoRefreshLease(refreshLease, active: true) }
        .onDisappear { vm.setAutoRefreshLease(refreshLease, active: false) }
    }

    private var headerRow: some View {
        HStack {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 18))
                .frame(width: Layout.iconSize, height: Layout.iconSize)
                .foregroundColor(.accentColor)
                .padding(.trailing, 8)

            Text("Sound Mixer".localized())
                .font(.system(size: 14))

            Text(appSummary)
                .foregroundColor(.gray)
                .font(.system(size: 14))
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 15)
        .padding(.top, 8)
        .frame(height: 45)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            MixerSlider(value: vm.systemVolume,
                        height: 22,
                        leadingSymbol: "speaker.fill",
                        trailingSymbol: "speaker.wave.3.fill",
                        label: "Sound".localized(),
                        onChange: { vm.updateSystemVolume($0, live: true) },
                        onCommit: { vm.updateSystemVolume($0, live: false) })
            .disabled(!vm.isSystemVolumeAvailable)
            .allowsHitTesting(vm.isSystemVolumeAvailable)
            .opacity(vm.isSystemVolumeAvailable ? 1 : 0.4)
            .padding(.horizontal, 15)
            .padding(.top, 10)

            if !vm.isSystemVolumeAvailable {
                Text("This output device doesn't support volume control".localized())
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
                    .padding(.horizontal, 15)
            }

            if vm.needsAccessibilityForVolumeKeys {
                HStack(spacing: 6) {
                    Text("Allow Accessibility access to use the volume keys with this display".localized())
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                    Button("Open System Settings".localized()) { vm.openAccessibilitySettings() }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 15)
            }

            if vm.rows.isEmpty {
                Text("No controllable apps are running".localized())
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
                    .padding(.horizontal, 15)
            } else {
                sectionHeader("Apps".localized())
                VStack(spacing: 10) {
                    // By value, not `ForEach($vm.rows)`: a binding into the array is written back
                    // while SwiftUI still holds its own access to it.
                    ForEach(vm.rows) { row in
                        appRow(row)
                    }
                }
                .padding(.horizontal, 15)
            }

            if let device = vm.outputDevice {
                sectionHeader("System Output".localized())
                outputRow(device)
            }

            Button {
                vm.openSoundSettings()
            } label: {
                Text("Sound Settings…".localized())
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 15)
            .padding(.bottom, 10)
        }
    }

    private var appSummary: String {
        let count = vm.rows.count
        if count == 0 { return "" }
        if count == 1 { return "1 app".localized() }
        return String(format: "%lld apps".localized(), count)
    }

    // MARK: Rows

    private func speakerSymbol(for row: SoundMixerVM.AppRow) -> String {
        if row.isMuted { return "speaker.slash.fill" }
        if row.volume <= 0 { return "speaker.fill" }
        if row.volume < 34 { return "speaker.wave.1.fill" }
        if row.volume < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func appRow(_ row: SoundMixerVM.AppRow) -> some View {
        let expanded = vm.equalizerStore.apps[row.id]?.isExpanded ?? false
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                appIcon(row.icon)
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name).font(.system(size: 11)).lineLimit(1)
                    MixerSlider(value: row.volume, height: 12, leadingSymbol: nil, trailingSymbol: nil,
                                label: row.name,
                                onChange: { vm.updateVolume($0, for: row.id, live: true) },
                                onCommit: { vm.updateVolume($0, for: row.id, live: false) })
                }
                Button {
                    vm.toggleMute(for: row.id)
                } label: {
                    Image(systemName: speakerSymbol(for: row))
                        .font(.system(size: 10))
                        .foregroundStyle(row.isMuted ? .secondary : .primary)
                        .frame(width: 20, height: 20, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(row.isMuted ? "Unmute".localized() : "Mute".localized()))

                Button {
                    vm.equalizerStore.send(.toggleExpanded(row.id))
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(format: "Equalizer for %@".localized(), row.name))
                .accessibilityLabel(Text(String(format: "Equalizer for %@".localized(), row.name)))
                .accessibilityValue(Text(expanded ? "Expanded".localized() : "Collapsed".localized()))
            }
            OutputRoutingView(store: vm.outputRoutingStore, appID: row.id, appName: row.name,
                              localize: { $0.localized() })
                .padding(.leading, 34)
            if expanded {
                EqualizerView(store: vm.equalizerStore, appID: row.id, localize: { $0.localized() })
            }
        }
    }

    private func outputRow(_ device: SoundMixerService.OutputDevice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: device.symbolName)
                .font(.system(size: 11))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentColor))

            Text(device.name)
                .font(.system(size: 12))
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 15)
            .padding(.top, 2)
    }

    @ViewBuilder
    private func appIcon(_ icon: NSImage?) -> some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 24, height: 24)
        } else {
            Image(systemName: "app.dashed")
                .frame(width: 24, height: 24)
        }
    }

}

// MARK: - Slider

/// A capsule slider shaped like the one in the system sound panel. SwiftUI's own `Slider` has a
/// thin track and a rectangular knob, which looks out of place next to Control Center.
struct MixerSlider: View {

    /// 0...100, owned by the view model. While a drag is in progress ``dragValue`` takes over, so
    /// the knob follows the pointer without the slider ever writing back into the model's storage.
    var value: Double
    var height: CGFloat = 22
    /// Glyphs drawn inside the track's ends, as the system panel does. `nil` for the compact rows.
    var leadingSymbol: String?
    var trailingSymbol: String?
    /// Spoken name of what this slider controls.
    var label: String = ""
    var onChange: (Double) -> Void = { _ in }
    var onCommit: (Double) -> Void = { _ in }

    @State private var dragValue: Double?

    private var shownValue: Double { dragValue ?? value }

    var body: some View {
        GeometryReader { geo in
            let knob = height
            let travel = max(geo.size.width - knob, 1)
            let x = travel * CGFloat(min(max(shownValue, 0), 100) / 100)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))

                Capsule()
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: x + knob / 2)

                symbols

                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .frame(width: knob, height: knob)
                    .offset(x: x)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let position = min(max(gesture.location.x - knob / 2, 0), travel)
                        let next = Double(position / travel) * 100
                        dragValue = next
                        onChange(next)
                    }
                    .onEnded { _ in
                        let final = dragValue ?? value
                        dragValue = nil
                        onCommit(final)
                    }
            )
        }
        .frame(height: height)
        // The knob is a custom shape, so VoiceOver and the keyboard need the value spelled out
        // and an explicit way to change it.
        .accessibilityElement()
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text("\(Int(shownValue.rounded()))%"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { direction in
            let step: Double = direction == .increment ? 5 : -5
            let next = min(max(shownValue + step, 0), 100)
            onCommit(next)
        }
    }

    @ViewBuilder
    private var symbols: some View {
        if leadingSymbol != nil || trailingSymbol != nil {
            HStack {
                symbol(leadingSymbol)
                Spacer()
                symbol(trailingSymbol)
            }
            .padding(.horizontal, 5)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func symbol(_ name: String?) -> some View {
        if let name {
            Image(systemName: name)
                .font(.system(size: height * 0.42))
                .foregroundColor(.primary.opacity(0.55))
        }
    }
}

#if DEBUG
struct SoundMixerPanelView_Previews: PreviewProvider {
    static var previews: some View {
        SoundMixerPanelView()
            .frame(width: Layout.popoverWidth)
    }
}
#endif
