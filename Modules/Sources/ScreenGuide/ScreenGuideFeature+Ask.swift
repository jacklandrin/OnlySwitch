import ComposableArchitecture
import CoreGraphics
import Extensions
import os

extension ScreenGuideFeature {
    /// Until the first text. Local models may need to load first.
    static let firstTextLimit: Duration = .seconds(120)
    /// Between two pieces of a reply.
    static let quietLimit: Duration = .seconds(45)
    /// For the whole reply.
    static let totalLimit: Duration = .seconds(300)
    static let progressInterval: Duration = .seconds(15)
    /// Text that arrives within this time is shown together.
    static let displayInterval: Duration = .milliseconds(100)
    private static let highlightChecks = 40
    private static let highlightInterval: Duration = .milliseconds(500)

    func ask(
        _ question: String, request: Int, context: ScreenGuideContext, scope: ScreenGuideScope, turns: [ScreenGuideTurn],
        lastRun: ScreenGuideLastRun?, target: ScreenGuideSessionTarget? = nil
    ) -> Effect<Action> {
        let buffer = ScreenGuideAnswerBuffer()
        let (sentences, speech) = AsyncStream.makeStream(of: String.self)
        let speaks = preferences.speaksReplies() && !speaker.isVoiceOverOn()
        return .merge(
            .merge(
                .run { [act, apps, clock, delegate, memory, model, preferences, screen, switches] send in
                    var timings = ScreenGuideTimings()
                    defer {
                        speech.finish()
                        if !timings.summary.isEmpty {
                            Logger.screenGuide.notice("Question timings: \(timings.summary, privacy: .public)")
                        }
                    }
                    do {
                        let captureTime = screenGuideStopwatch(clock)
                        let context = try await Self.current(context, scope: scope, screen: screen)
                        let readsSwitches = preferences.allowsSwitchControl()
                        let canUseApps = preferences.allowsAppControl()
                        let mayAct = preferences.allowsAct() && screen.hasAccessibility()
                        // Before the capture: a window that moves meanwhile must be noticed.
                        let window = await Self.windowFrame(context, screen)
                        // Side by side: none depends on another, and the question waits for the slowest only.
                        async let readSwitches = readsSwitches ? switches.offered() : []
                        async let readAct = mayAct && context.windowID != nil ? act.isAvailable(context) : false
                        async let readMemories = memory.isOn() ? memory.load() : []
                        async let readDelegate = delegate.mayDraft()
                        let capture = try await screen.capture(context, scope)
                        timings.add(.capture, captureTime())
                        let (offered, isAvailable, memories, mayDraft) = await (readSwitches, readAct, readMemories, readDelegate)
                        // Capturing takes a moment, in which the model, its host or the consent may have changed.
                        // A question of the open microphone goes only where its session began, and nowhere once that is turned off.
                        guard let destination = model.destination(), preferences.hasConsent(destination.id),
                              target.map({
                                  $0.destinationID == destination.id && $0.isCurrent(model, preferences) && preferences.allowsOpenListening()
                              }) ?? true else {
                            return await send(.consentMissing(request))
                        }
                        let remembers = memory.isOn()
                        let told = ScreenGuideMemory.sent(remembers ? memories : [], with: question, to: destination)
                        // No run is offered that could not ask its model. The question itself does not need it.
                        // A run may also begin by opening the app it needs.
                        let canAct = (isAvailable || mayAct && canUseApps) && Self.mayAskActModel(model, preferences)
                        let last = canAct ? Self.continuable(lastRun, askedBy: destination.id, model, preferences) : nil
                        // Dismissed or replaced meanwhile: nothing is sent.
                        try Task.checkCancellation()
                        let replyTime = screenGuideStopwatch(clock)
                        let events = model.stream(ScreenGuideModelRequest(
                            systemInstructions: ScreenGuidePrompt.systemInstructions(
                                switches: offered, canAct: canAct, canTeach: context.pid > 0, canUseApps: canUseApps,
                                mentionsPet: ScreenGuidePetMention.isIn([question]), canContinue: last != nil, remembers: remembers,
                                canDelegate: mayDraft
                            ),
                            prompt: ScreenGuidePrompt.prompt(
                                question: question, appName: context.appName,
                                earlier: ScreenGuideConversation.sent(turns, to: destination.id),
                                lastTask: last.map { ($0.messages(for: destination.id), $0.wasDone) }, memories: told
                            ),
                            jpeg: capture.jpeg, model: target?.choice, destinationID: target?.destinationID
                        ))
                        let firstText = try await Self.collect(events, in: buffer, clock: clock, since: replyTime) { update in
                            for sentence in update.sentences { speech.yield(sentence) }
                            await send(.answerGrew(request, update.text))
                        }
                        if let firstText { timings.add(.firstText, firstText) }
                        timings.add(.reply, replyTime())
                        try Task.checkCancellation()
                        let reply = try ScreenGuideReplyParser.parse(buffer.reply)
                        var resolution = await Self.resolve(
                            reply, question: question, told: told, offered: offered,
                            apps: canUseApps ? apps : nil, canAct: canAct, mayDraft: mayDraft && delegate.isOn(), capture: capture, capturedWindow: window,
                            context: context, scope: scope, screen: screen
                        )
                        if remembers, memory.isOn(), let request = reply.memory, resolution.actions.isEmpty, resolution.delegate == nil {
                            resolution = Resolution(answer: reply.answer, memory: ScreenGuideMemoryFeature.state(
                                for: request, question: question, sent: told, all: memories
                            ))
                        }
                        // Only the end of a reply tells that it offers a run or is about an app. What was not yet read then
                        // stays unread.
                        if !resolution.offersAct, resolution.app == nil { for sentence in buffer.finish(resolution.answer) { speech.yield(sentence) } }
                        let asked = Asked(question: question, context: context, destinationID: destination.id)
                        await send(.resolved(request, asked, resolution))
                    } catch is CancellationError {
                    } catch {
                        if let rest = buffer.update() { await send(.answerGrew(request, rest.text)) }
                        await send(.failed(request, error as? ScreenGuideFailure ?? .requestFailed))
                    }
                },
                // An effect of its own, so work that ignores cancellation cannot delay it.
                .run { [clock] send in
                    try await Self.waitForSilence(of: buffer, clock: clock)
                    await send(.failed(request, .timedOut))
                }
            )
            .cancellable(id: CancelID.ask, cancelInFlight: true),
            speaks
                ? .run { [speaker] _ in await speaker.read(question, sentences) }.cancellable(id: CancelID.speech, cancelInFlight: true)
                : .cancel(id: CancelID.speech)
        )
    }

    /// Without a choice of its own, a run asks the selected model, whose consent the question has already checked.
    private static func mayAskActModel(_ model: ScreenGuideModelClient, _ preferences: ScreenGuidePreferencesClient) -> Bool {
        guard let choice = preferences.actModel() else { return true }
        return model.destinationOf(choice).map { preferences.hasConsent($0.id) } ?? false
    }

    /// The panel never takes the front from another app, so the user may have moved on since it appeared.
    private static func current(
        _ context: ScreenGuideContext, scope: ScreenGuideScope, screen: ScreenGuideScreenClient
    ) async throws -> ScreenGuideContext {
        guard let front = await screen.frontContext() else { return context }
        // A window was chosen, so the whole display must not be sent in its place.
        if scope == .window, front.windowID == nil { throw ScreenGuideFailure.captureFailed }
        return front
    }

    /// Returns when the reply has ended, with the time of its first text if it came in pieces. `show` is called at most once per display interval, never twice at a time.
    private static func collect(
        _ events: AsyncThrowingStream<ScreenGuideModelEvent, any Error>, in buffer: ScreenGuideAnswerBuffer,
        clock: any Clock<Duration>, since elapsed: @Sendable () -> Duration,
        show: @escaping @Sendable (ScreenGuideAnswerBuffer.Update) async -> Void
    ) async throws -> Duration? {
        var firstText: Duration?
        try await withThrowingTaskGroup(of: Void.self) { group in
            for try await event in events {
                if firstText == nil, case .text = event { firstText = elapsed() }
                guard buffer.add(event) else { continue }
                group.addTask {
                    try await clock.sleep(for: displayInterval)
                    if let update = buffer.update() { await show(update) }
                }
            }
            // The parsed reply follows at once and replaces what is still waiting to be shown.
            group.cancelAll()
        }
        return firstText
    }

    private static func waitForSilence(of buffer: ScreenGuideAnswerBuffer, clock: any Clock<Duration>) async throws {
        var seen = 0
        var quiet: Duration = .zero
        for _ in 0..<Int(totalLimit / progressInterval) {
            try await clock.sleep(for: progressInterval)
            let progress = buffer.progress
            quiet = progress.events == seen ? quiet + progressInterval : .zero
            seen = progress.events
            if quiet >= (progress.hasText ? quietLimit : firstTextLimit) { return }
        }
    }

    /// Everything but the text comes from the complete, parsed reply.
    private static func resolve(
        _ reply: ScreenGuideReply, question: String, told: [ScreenGuideMemory], offered: [ScreenGuideSwitch], apps: ScreenGuideAppsClient?, canAct: Bool, mayDraft: Bool,
        capture: ScreenGuideCapture, capturedWindow: CGRect?, context: ScreenGuideContext, scope: ScreenGuideScope,
        screen: ScreenGuideScreenClient
    ) async -> Resolution {
        let actions = ScreenGuideActionValidator.validate(reply.actions, offered: offered)
        guard actions.isEmpty else { return Resolution(answer: reply.answer, actions: actions) }
        // Nothing comes of it without a click, and the question asks for nothing else.
        if mayDraft, let draft = reply.delegate { return Resolution(answer: reply.answer, delegate: draft) }
        // A lesson changes nothing, so it wins when a reply offers both. A run wins over an app: the question asks for more
        // than opening it.
        let runs = canAct && reply.offersAct && !reply.offersTeach
        // The list of apps is read only now, and only the user's words of this question can choose from it.
        if !runs, let apps, let request = reply.app {
            let candidates = await apps.candidates()
            var stage = ScreenGuideAppFeature.stage(for: request, question: question, among: candidates)
            // An app the user once named for this may be opened as well, but never quit.
            if request.operation == .open, !told.isEmpty, stage == .finished(ScreenGuideAppResult(.notFound)) {
                stage = ScreenGuideAppFeature.stage(for: request, question: ScreenGuideMemory.words(of: told), among: candidates)
            }
            return Resolution(answer: reply.answer, app: ScreenGuideAppFeature.State(operation: request.operation, stage: stage))
        }
        if runs {
            return Resolution(answer: reply.answer, offersAct: true, startApp: apps == nil ? nil : reply.startApp, continues: reply.continues)
        }
        var resolution = await locate(
            reply, capture: capture, capturedWindow: capturedWindow, context: context, scope: scope, screen: screen
        )
        resolution.offersTeach = reply.offersTeach && context.pid > 0
        return resolution
    }

    private static func locate(
        _ reply: ScreenGuideReply, capture: ScreenGuideCapture, capturedWindow: CGRect?, context: ScreenGuideContext,
        scope: ScreenGuideScope, screen: ScreenGuideScreenClient
    ) async -> Resolution {
        guard let target = reply.target else { return Resolution(answer: reply.answer) }
        let elements = await screen.elements(context)
        // Read last: this is the frame the highlight must agree with.
        let windowFrame = await windowFrame(context, screen)
        // A window that is gone or covered has nothing to point at, whichever area was captured.
        if context.windowID != nil, windowFrame == nil { return Resolution(answer: reply.answer) }
        // In a picture of the whole display, a moved window cannot be told apart from the rest.
        if scope == .display, windowFrame != capturedWindow { return Resolution(answer: reply.answer) }
        guard let current = scope == .window ? windowFrame : capture.frame else { return Resolution(answer: reply.answer) }
        let highlight = ScreenGuideTargetResolver.highlight(
            for: target, elements: elements, captured: capture.frame, current: current
        )
        return Resolution(answer: reply.answer, highlight: highlight, windowFrame: windowFrame)
    }

    private static func windowFrame(_ context: ScreenGuideContext, _ screen: ScreenGuideScreenClient) async -> CGRect? {
        guard let windowID = context.windowID else { return nil }
        return await screen.windowFrame(windowID)
    }

    /// Removes the highlight after 20 seconds, or as soon as the window it points into changes.
    func watchHighlight(windowID: UInt32?, frame: CGRect?) -> Effect<Action> {
        .run { [clock, screen] send in
            for _ in 0..<Self.highlightChecks {
                try await clock.sleep(for: Self.highlightInterval)
                if let windowID, await screen.windowFrame(windowID) != frame { break }
            }
            await send(.highlightExpired)
        }
        .cancellable(id: CancelID.highlight, cancelInFlight: true)
    }
}
