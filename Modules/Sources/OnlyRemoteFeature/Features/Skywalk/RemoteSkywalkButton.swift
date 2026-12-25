import ComposableArchitecture
import SwiftUI

enum RemoteSkywalkSlide {
    static let distance: CGFloat = 90
    static func isAway(_ translation: CGSize) -> Bool { hypot(translation.width, translation.height) > distance }
}

/// Hold to talk. VoiceOver starts and stops it with a double-tap.
struct RemoteSkywalkButton: View {
    static let size: CGFloat = 64
    static let bottomMargin: CGFloat = 8
    /// What a page keeps free below its content.
    static let reservedHeight: CGFloat = 88

    let store: StoreOf<RemoteSkywalkFeature>
    /// Resets also when the gesture is taken away, for example by a rotation; `onEnded` does not come then.
    @GestureState private var isTouching = false
    /// One press per touch, also when the press was refused.
    @State private var hasPressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(spacing: 10) {
            if let status { bubble(status) }
            face
                .contentShape(.circle)
                .gesture(hold)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Talk to Skywalk")
                .accessibilityValue(status.map { Text($0) } ?? Text(verbatim: ""))
                .accessibilityHint("Double-tap to start speaking, and again to send.")
                .accessibilityAction { store.send(.accessibilityActivated) }
                .accessibilityAction(.escape) { store.send(.cancelled) }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: store.phase)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: store.notice)
        .sensoryFeedback(.impact(weight: .medium), trigger: store.isRecording) { _, isRecording in isRecording }
        .sensoryFeedback(.selection, trigger: store.isCancelArmed)
        .sensoryFeedback(.warning, trigger: store.notice) { _, notice in notice != nil }
        .onChange(of: isTouching) { _, isTouching in
            guard !isTouching else { return }
            hasPressed = false
            // After a normal lift `onEnded` has already ended the recording, and this does nothing.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                if !hasPressed { store.send(.cancelled) }
            }
        }
        .onChange(of: store.notice) { _, notice in
            if let notice { AccessibilityNotification.Announcement(String(localized: notice.message)).post() }
        }
    }

    private func bubble(_ status: LocalizedStringResource) -> some View {
        VStack(spacing: 2) {
            Text(status).font(.footnote.weight(.semibold))
            if store.phase == .listening, !store.isCancelArmed {
                Text("Slide away to cancel").font(.caption).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(reduceTransparency ? AnyShapeStyle(.background) : AnyShapeStyle(.regularMaterial), in: .rect(cornerRadius: 16))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    private var status: LocalizedStringResource? {
        switch store.phase {
        case .listening where store.isCancelArmed: "Release to Cancel"
        case .listening where store.isRecording: "Listening…"
        case .listening: nil
        case .transcribing: "Transcribing on your Mac…"
        case .idle: store.notice?.message
        }
    }

    private var symbol: String {
        if store.phase == .transcribing { return "waveform" }
        return store.isCancelArmed ? "xmark" : "mic.fill"
    }

    private var tint: Color {
        if store.isCancelArmed { return .gray }
        return store.isRecording ? .red : .accentColor
    }

    private var face: some View {
        Image(systemName: symbol)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.white)
            .symbolEffect(.pulse, isActive: store.isRecording && !reduceMotion)
            .frame(width: Self.size, height: Self.size)
            .background { faceBackground }
            .scaleEffect(store.phase == .listening && !reduceMotion ? 1.12 : 1)
    }

    @ViewBuilder
    private var faceBackground: some View {
        if #available(iOS 26, *), !reduceTransparency {
            Circle().fill(.clear).glassEffect(.regular.tint(tint).interactive(), in: .circle)
        } else {
            Circle()
                .fill(tint)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.10)) }
                .shadow(color: .black.opacity(0.10), radius: 10)
        }
    }

    private var hold: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                if !hasPressed {
                    hasPressed = true
                    store.send(.pressed)
                }
                let isAway = RemoteSkywalkSlide.isAway(value.translation)
                if isAway != store.isCancelArmed { store.send(.slidAway(isAway)) }
            }
            .onEnded { _ in store.send(.released) }
    }
}
