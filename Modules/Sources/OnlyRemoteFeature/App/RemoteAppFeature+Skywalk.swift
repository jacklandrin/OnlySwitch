import ComposableArchitecture

extension RemoteAppFeature.State {
    /// One introduction at a time; the older ones go first.
    var showsSkywalkGuide: Bool {
        skywalk.isAvailable && !skywalk.didSeeGuide && !skywalk.showsButton
            && hasCompletedInitialSetup && selectedMacID.map(connectedMacIDs.contains) == true
            && !showsCustomizeEditingHint && !showsPageTabBarHint && !isPageTabBarRevealed && !customize.isEditing
    }

    var skywalkAccess: RemoteSkywalkFeature.Access {
        if plusAccess.canAccess { return .plus }
        return plusAccess.hasResolvedEntitlement ? .free : .unresolved
    }

    /// Another page or sheet is over the button.
    var coversSkywalkButton: Bool {
        !path.isEmpty || requiredGlobalSettings != nil || paywall != nil || controlsConfiguration != nil || monitorConfiguration != nil
            || trackpad.isSettingsPresented || customize.isGalleryPresented || screenshots.selectedItemID != nil
            // An Aphrodite tool is pushed by a binding, not through `path`.
            || selectedPage == .aphrodite && plusAccess.canAccess && aphrodite.selectedApp != nil
    }
}

extension RemoteAppFeature {
    /// Ends a recording when its Mac, the app or the button goes away.
    func syncSkywalk(from before: ScreenshotsContext, state: State) -> Effect<Action> {
        guard state.skywalk.phase != .idle else { return .none }
        let now = ScreenshotsContext(state)
        if now.macID != before.macID || before.isConnected && !now.isConnected { return .send(.skywalk(.connectionLost)) }
        if !state.isForegrounded { return .send(.skywalk(.leftForeground)) }
        if state.skywalk.phase == .listening, state.coversSkywalkButton { return .send(.skywalk(.cancelled)) }
        return .none
    }
}
