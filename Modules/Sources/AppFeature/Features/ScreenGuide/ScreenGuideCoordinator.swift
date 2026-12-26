import AppKit
import ComposableArchitecture
import DesktopPet
import ScreenGuide
import SwiftUI

/// Mirrors Screen Guide state onto the panel, the highlight and the pet. Holds no feature logic.
@MainActor
final class ScreenGuideCoordinator {
    let store: StoreOf<ScreenGuideFeature>
    /// The paired phone as a second microphone.
    private(set) var remoteVoice: RemoteSkywalkVoiceController?
    private let panel = ScreenGuidePanel()
    private let overlay = ScreenGuideHighlightOverlay()
    private let escapeKey = ScreenGuideEscapeKey()
    private let pet: @MainActor () -> DesktopPetController?
    private var size = CGSize(width: ScreenGuideView.width, height: 140)
    /// The panel stands beside a control, and goes back when that is no longer shown.
    private var isPointing = false
    private var announcedPhase: ScreenGuideFeature.Phase?
    private var announcedStage: ScreenGuideActionPlan.Stage?
    private var announcedActStage: ScreenGuideActFeature.Stage?
    private var announcedHeard: ScreenGuideInterjection.Heard?
    private var announcedTeachStage: ScreenGuideTeachFeature.Stage?
    private var announcedAppStage: ScreenGuideAppFeature.Stage?
    private var announcedMemoryStage: ScreenGuideMemoryFeature.Stage?
    private var announcedDelegate: String?

    init(pet: @escaping @MainActor () -> DesktopPetController?) {
        self.pet = pet
        store = Store(initialState: ScreenGuideFeature.State()) { ScreenGuideFeature() } withDependencies: {
            $0.screenGuideModel = .app
            $0.screenGuideScreen = .app
            $0.screenGuidePreferences = .app
            $0.screenGuideVoice = .app
            $0.screenGuideSpeaker = .app
            $0.screenGuideSwitches = .app
            $0.screenGuideAct = .app
            $0.screenGuideTeach = .app
            $0.screenGuideApps = .app
            $0.screenGuideMemory = .app
            $0.screenGuideDelegate = .app
            $0.screenGuideAct.petPicture = { await pet()?.picture().flatMap(ScreenGuideCapturer.encode) }
        }
        panel.onCancel = { [weak self] in self?.store.send(.dismissTapped) }
        panel.onKeyboardLost = { [weak self] in
            guard let self, store.interjection?.isTyping == true else { return }
            store.send(.interjection(.typing(false)))
        }
        panel.contentView = ScreenGuideHostingView(rootView: ScreenGuideView(
            store: store,
            onChooseModel: { [weak self] in self?.openSettings(.ScreenGuide) },
            onOpenProviders: { [weak self] in self?.openSettings(.ModelProviders) },
            onSizeChange: { [weak self] size in
                guard let self, self.size != size else { return }
                self.size = size
                layout()
            }
        ))
        observe()
        observeFrontApp()
        observeInterruptions()
        remoteVoice = makeRemoteVoice()
        receiveRemoteVoice()
    }

    /// The shortcut also closes the bubble, because Escape reaches it only while the panel has the keyboard.
    func toggle() {
        if store.context == nil {
            store.send(.invoked(ScreenGuideWindows.currentContext()))
            warmApps()
        } else {
            store.send(.dismissTapped)
        }
    }

    private func openSettings(_ page: SettingsItem) {
        store.send(.dismissTapped)
        SettingsVM.shared.selection = page
        SettingsWindow.shared.show()
    }

    func talkKeyDown() { talk(from: .mac) }

    /// The front window is read at the press, before the panel appears.
    func talk(from source: ScreenGuideVoiceSource) {
        store.send(.voice(.pressed(ScreenGuideWindows.currentContext(), from: source)))
        warmApps()
    }

    func talkKeyUp() { store.send(.voice(.released)) }

    /// The first reading of the app list takes a moment, which "open …" should not wait for.
    private func warmApps() {
        guard ScreenGuidePreferencesClient.app.allowsAppControl() else { return }
        Task { _ = await ScreenGuideAppsClient.app.candidates() }
    }

    /// Never keeps recording while nobody can see the panel.
    private func observeInterruptions() {
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            // Never removed: the coordinator lives as long as the app.
            _ = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.store.send(.voice(.interrupted)) }
            }
        }
        // Locking does not turn the display off at once.
        _ = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.store.send(.voice(.interrupted)) }
        }
    }

    private func observe() {
        withObservationTracking {
            _ = (store.context, store.phase, store.highlight, store.plan, store.act?.stage, store.teach?.stage, store.teach?.highlight, store.app?.stage, store.memory?.stage,
                 store.isScrolling, store.takesKeyboard, store.interjection?.isTyping)
            _ = store.remoteVoice
            _ = (store.delegate?.stage, store.delegate?.problem)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.remoteVoice?.update()
                self?.render()
                self?.observe()
            }
        }
    }

    /// Covers a highlight without a window to watch, and removes the others sooner than their next check.
    private func observeFrontApp() {
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            // Never removed: the coordinator lives as long as the app.
            _ = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                MainActor.assumeIsolated { self?.frontChanged(to: pid) }
            }
        }
    }

    /// `pid` is nil when the Space changed.
    private func frontChanged(to pid: pid_t?) {
        if store.act?.isRunning == true {
            // The run itself may have opened the app. Its window must not cover the panel, which has Stop.
            panel.orderFrontRegardless()
            store.send(.act(.frontChanged(pid)))
            return
        }
        guard store.highlight != nil else { return }
        if let pid, [store.context?.pid, ProcessInfo.processInfo.processIdentifier].contains(pid) { return }
        store.send(.highlightExpired)
    }

    private func render() {
        guard store.context != nil else {
            panel.orderOut(nil)
            overlay.hide()
            pet()?.endGuide()
            announcedPhase = nil
            announcedStage = nil
            announcedActStage = nil
            announcedTeachStage = nil
            announcedAppStage = nil
            announcedMemoryStage = nil
            announcedDelegate = nil
            isPointing = false
            updateRun()
            return
        }
        updateRun()
        layout()
        if !panel.isVisible { panel.makeKeyAndOrderFront(nil) }
        // Typing and Escape need the keyboard, also when another window was clicked since the last answer.
        if store.wantsKeyboard, !panel.isKeyWindow { panel.makeKey() }
        announce()
    }

    /// The other app keeps the keyboard during a run or a lesson, except while the user types to the run. In a run, Escape
    /// has to be taken from it, also while the panel has the keyboard. In a lesson
    /// the user may need Escape, so there only Stop and the shortcut end it.
    private func updateRun() {
        let isRunning = store.act?.isRunning == true
        let takesKeyboard = store.takesKeyboard
        if panel.takesKeyboard != takesKeyboard { panel.takesKeyboard = takesKeyboard }
        // The pointer must reach the app, not what OnlySwitch shows above it. Read from the state, so every end restores it.
        let usesPointer = store.usesPointer
        if panel.ignoresMouseEvents != usesPointer {
            panel.ignoresMouseEvents = usesPointer
            // Beside a highlight the pet is click-through anyway, and `layout` brings it back.
            if usesPointer { pet()?.letMouseThrough() } else if !isPointing { pet()?.endGuide() }
        }
        if isRunning {
            escapeKey.start { [weak self] in self?.store.send(.act(.stopTapped)) }
        } else {
            escapeKey.stop()
        }
    }

    private func layout() {
        guard let context = store.context else { return }
        let pet = pet().flatMap { $0.isVisible ? $0 : nil }
        if let target = (store.act?.highlight ?? store.teach?.highlight ?? store.highlight).map(appKit), let screen = screen(at: target) {
            isPointing = true
            overlay.show(target, coversMenuBar: target.maxY > screen.visibleFrame.maxY)
            var anchor = target
            if let pet {
                anchor = ScreenGuidePlacement.frame(size: pet.guideSize, beside: target, in: screen.visibleFrame)
                pet.beginGuide(at: anchor)
            }
            panel.setFrame(ScreenGuidePlacement.frame(
                size: size, beside: anchor, avoiding: [target], in: screen.visibleFrame
            ), display: true)
            return
        }
        // Between two steps the Stop button must not run away, and text must not move while it is read.
        let staysInPlace = store.isBusy || store.phase.answer != nil && !isPointing
        if staysInPlace, panel.isVisible, let screen = screen(at: panel.frame) {
            overlay.hide()
            let origin = CGPoint(x: panel.frame.minX, y: panel.frame.maxY - size.height)
            panel.setFrame(ScreenGuidePlacement.clamped(CGRect(origin: origin, size: size), to: screen.visibleFrame), display: true)
            return
        }
        isPointing = false
        overlay.hide()
        pet?.endGuide()
        if let pet, let screen = screen(at: pet.anchorFrame) {
            panel.setFrame(ScreenGuidePlacement.frame(size: size, beside: pet.anchorFrame, in: screen.visibleFrame), display: true)
        } else if let visible = (NSScreen.screens.first { $0.displayID == context.displayID } ?? .main)?.visibleFrame {
            let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.maxY - visible.height / 5 - size.height)
            panel.setFrame(ScreenGuidePlacement.clamped(CGRect(origin: origin, size: size), to: visible), display: true)
        }
    }

    /// Listening is not announced, because the microphone would hear it.
    private func announce() {
        if announcedPhase != store.phase {
            announcedPhase = store.phase
            switch store.phase {
            case .thinking: post(ScreenGuideStrings.text("Screen Guide Thinking"))
            case let .answered(answer):
                let suffix = store.act.map(ScreenGuideActReport.offerNoteKey)
                    ?? (store.teach != nil ? "Screen Guide Teach Offer" : store.plan != nil ? "Screen Guide Plan Title"
                    : store.highlight != nil ? "Screen Guide Highlight Announcement" : nil)
                // Together, because a second announcement would cut off the first.
                announcedAppStage = store.app?.stage
                let app = store.app.flatMap(ScreenGuideAppReport.announcement)
                post([answer, suffix.map(ScreenGuideStrings.text), app, newDelegateText()].compactMap(\.self).joined(separator: " "))
            case let .instant(result):
                announcedAppStage = store.app?.stage
                let parts = [result, store.app.flatMap(ScreenGuideAppReport.announcement) ?? ""].filter { !$0.isEmpty }
                if !parts.isEmpty { post(parts.joined(separator: " ")) }
            case let .incomplete(answer, failure):
                let reasons = [failure?.messageKey, "Screen Guide Answer Incomplete"].compactMap(\.self).map(ScreenGuideStrings.text)
                post((reasons + [answer]).joined(separator: " "))
            case let .failed(failure): post(ScreenGuideStrings.text(failure.messageKey))
            case let .voiceFailed(failure): post(ScreenGuideStrings.text(failure.messageKey))
            case .speechUnsupported: post(ScreenGuideStrings.text("Screen Guide Speech Unsupported"))
            default: break
            }
        }
        announceRun()
        announceLesson()
        announceApp()
        if announcedMemoryStage != store.memory?.stage {
            announcedMemoryStage = store.memory?.stage
            if let text = store.memory?.announcement { post(text) }
        }
        if let text = newDelegateText() { post(text) }
        guard announcedStage != store.plan?.stage else { return }
        announcedStage = store.plan?.stage
        guard let plan = store.plan, plan.stage == .finished else { return }
        post(plan.items.map { item in
            "\(item.action.title): \(item.outcome.map { ScreenGuideStrings.text($0.messageKey) } ?? "")"
        }.joined(separator: ". "))
    }

    /// What has not been announced yet about a task for Orca.
    private func newDelegateText() -> String? {
        let text = store.delegate?.announcement
        guard announcedDelegate != text else { return nil }
        announcedDelegate = text
        return text
    }

    private func announceRun() {
        if announcedHeard != store.interjection?.heard {
            announcedHeard = store.interjection?.heard
            if let heard = announcedHeard { post(ScreenGuideActReport.heard(heard)) }
        }
        guard let act = store.act, announcedActStage != act.stage else { return }
        announcedActStage = act.stage
        if let text = ScreenGuideActReport.announcement(for: act) { post([text, newDelegateText()].compactMap(\.self).joined(separator: " ")) }
    }

    private func announceLesson() {
        guard let teach = store.teach, announcedTeachStage != teach.stage else { return }
        announcedTeachStage = teach.stage
        if let text = ScreenGuideTeachReport.announcement(for: teach) { post(text) }
    }

    private func announceApp() {
        guard announcedAppStage != store.app?.stage else { return }
        announcedAppStage = store.app?.stage
        if let text = store.app.flatMap(ScreenGuideAppReport.announcement) { post(text) }
    }

    private func post(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func appKit(_ rect: CGRect) -> CGRect {
        ScreenGuideGeometry.appKitRect(fromGlobal: rect, primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0)
    }

    private func screen(at rect: CGRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
            ?? NSScreen.screens.first { $0.frame.intersects(rect) }
    }
}

extension ScreenGuideFeature.State {
    /// The panel should not only be able to have the keyboard but have it now.
    var wantsKeyboard: Bool {
        takesKeyboard && (phase == .asking || phase.isListening || interjection?.isTyping == true)
    }

    /// A step is clicking or drawing right now, or scrolling, which may take the wheel.
    var usesPointer: Bool {
        if case let .performing(step) = act?.stage { step.operation.isPointer || step.operation.isScrolling } else { phase == .thinking && isScrolling }
    }
}
