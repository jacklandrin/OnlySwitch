import AppKit
import AudioVisualizer
import Combine
import SwiftUI

/// The panel sits below the system Dock. Only the Dock draws glass and handles input.
@MainActor
final class DockSoundWaveController {
    private let reader = DockSoundWaveReader()
    private var observations = Set<AnyCancellable>()
    private var monitor: Task<Void, Never>?
    private var panel: NSPanel?
    private var placement: DockSoundWavePlacement?

    @available(macOS 26, *)
    func start() {
        guard observations.isEmpty else { return }
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: UserDefaults.standard)
            .receive(on: DispatchQueue.main)
            .map { _ in SoundWavePreference.read() }
            .prepend(SoundWavePreference.read())
            .removeDuplicates()
            .sink { [weak self] enabled in self?.setEnabled(enabled) }
            .store(in: &observations)
    }

    func stop() {
        observations.removeAll()
        setEnabled(false)
    }

    private func setEnabled(_ enabled: Bool) {
        monitor?.cancel()
        monitor = nil
        guard enabled else {
            hide()
            return
        }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = await self?.refresh() else { return }
                try? await Task.sleep(for: delay)
            }
        }
    }

    private func refresh() async -> Duration {
        guard AXIsProcessTrusted(), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
              RadioStationSwitch.shared.radio.isPlaying || MusicVisualizerHub.shared.isPlaying else {
            hide()
            return .seconds(1)
        }
        let screens = NSScreen.screens.map(\.frame)
        let next = await reader.placement(screens: screens)
        guard !Task.isCancelled else { return .zero }
        guard let next, screens == NSScreen.screens.map(\.frame) else {
            hide()
            return .milliseconds(200)
        }
        if next != placement { show(next) }
        return .milliseconds(120)
    }

    private func hide() {
        guard let panel else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        self.panel = nil
        placement = nil
    }

    private func show(_ next: DockSoundWavePlacement) {
        let window = panel ?? Self.makePanel()
        window.setFrame(next.frame, display: false)
        if placement?.edge != next.edge {
            let content = NSHostingView(rootView: DockSoundWaveView(edge: next.edge))
            content.sizingOptions = []
            content.setAccessibilityElement(false)
            window.contentView = content
        }
        placement = next
        panel = window
        if !window.isVisible { window.orderFrontRegardless() }
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.isFloatingPanel = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.setAccessibilityElement(false)
        // Setting isFloatingPanel resets the window level, so apply the Dock level last.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        return panel
    }
}

private struct DockSoundWaveView: View {
    let edge: DockSoundWavePlacement.Edge

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let thickness = min(size.width, size.height)
            // Stretch the existing lower glow into the shallow strip behind the icons.
            RadioVisualizerHost(isHostVisible: true)
                .environment(\.ambientGlowOpacityGain, 1.18)
                .environment(\.ambientGlowFrameInterval, WaveformSchedule.dockFrameInterval)
                .frame(width: max(size.width, size.height), height: thickness)
                .scaleEffect(x: 1, y: 2.25, anchor: .bottom)
                .saturation(1.4)
                .rotationEffect(.degrees(edge == .bottom ? 0 : edge == .left ? 90 : -90))
                .position(x: size.width / 2, y: size.height / 2)
        }
        .clipShape(Capsule(style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
