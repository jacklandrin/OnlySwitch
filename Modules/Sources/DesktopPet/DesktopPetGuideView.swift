import ComposableArchitecture
import SwiftUI

/// The pet alone, without lanes, bubbles or gestures, for the panel that points at something.
struct DesktopPetGuideView: View {
    let presentation: DesktopPetPresentation
    let playbackStore: StoreOf<DesktopPetPlaybackFeature>
    let activityStore: StoreOf<DesktopPetAgentActivityFeature>
    let needsStore: StoreOf<DesktopPetNeedsFeature>

    var body: some View {
        DesktopPetView(
            isActive: true,
            isControlPresented: presentation.isControlPresented,
            pomodoroState: presentation.pomodoroState,
            isMusicPlaying: playbackStore.isPlaying,
            workingAgents: activityStore.runningAgents,
            isHungry: needsStore.isHungry,
            reaction: needsStore.reaction,
            reactionStartedAt: needsStore.reactionStartedAt,
            skin: presentation.skin
        )
    }
}
