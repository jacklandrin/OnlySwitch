import ComposableArchitecture
import Extensions
import Foundation
import os

/// Reads the window and asks the model for the next steps, handing each on as soon as its line is complete and
/// checked against that observation. Changes nothing.
struct ScreenGuideActLooker: Sendable {
    typealias Feature = ScreenGuideActFeature

    struct Request: Sendable {
        var run: UUID
        var generation: Int
        var context: ScreenGuideContext
        /// The user's, oldest first.
        var messages: [String]
        var records: [ScreenGuideActRecord]
        var last: ScreenGuideActFeature.Look?
        /// The model asked for a picture in its previous reply.
        var wantsPicture: Bool
        /// Working time left.
        var remaining: Duration
        /// The last step was taken before where the window looked the same.
        var isRepeating = false
        var eraser = ScreenGuideActEraser()
        var earlier: ScreenGuideActEarlier?
    }

    /// How one request ended.
    private enum Reply: Sendable {
        /// The first line asked for a picture, so the same look is asked about again. With the model's reason if it gave up instead.
        case needsPicture(gaveUp: String? = nil)
        case ended(Feature.ReplyEnd)
    }

    /// Five seconds, after those in which the step itself waited.
    private static let windowChecks = 20
    private static let windowInterval: Duration = .milliseconds(250)

    /// The pauses before a request is made again that the model's service turned down for now.
    static let busyPauses: [Duration] = [.seconds(5), .seconds(15), .seconds(30)]

    let act: ScreenGuideActClient
    let model: ScreenGuideModelClient
    let preferences: ScreenGuidePreferencesClient
    let memory: ScreenGuideMemoryClient
    let delegate: ScreenGuideDelegateClient
    let clock: any Clock<Duration>

    /// Ends by itself when the model falls silent. Cancelling it cancels the request.
    func look(_ request: Request, send: Send<Feature.Action>) async {
        let elapsed = screenGuideStopwatch(clock)
        let silence = ScreenGuideActSilence(remaining: request.remaining)
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await read(request, silence: silence, elapsed: elapsed, send: send)
                return false
            }
            group.addTask { await silence.wait(on: clock, elapsed: elapsed) }
            let isSilent = await group.next() == true
            group.cancelAll()
            if isSilent { await send(.modelSilent(request.generation)) }
        }
    }

    private func read(
        _ request: Request, silence: ScreenGuideActSilence, elapsed: @escaping @Sendable () -> Duration,
        send: Send<Feature.Action>
    ) async {
        var timings = ScreenGuideTimings()
        defer {
            if !timings.summary.isEmpty { Logger.screenGuide.notice("Act look timings: \(timings.summary, privacy: .public)") }
        }
        let end: Feature.ReplyEnd
        var pauses = Self.busyPauses
        var gaveUp: String?
        do {
            var observation = try await observe(request)
            try Task.checkCancellation()
            // What the pointer did does not show in the list of controls, so an equal list says nothing then.
            let usedPointer = request.records.last.map {
                $0.step.generation == request.generation - 1 && [.clicked, .drawn, .notCanvas].contains($0.outcome)
            } == true
            let isUnchanged = !usedPointer && request.last?.observation.looksLike(observation) == true
            let unchanged = isUnchanged ? (request.last?.unchanged ?? 0) + 1 : 0
            guard unchanged < ScreenGuideActBatch.maximumUnchanged(after: request.records) else { throw ScreenGuideActEnd.noProgress }
            var records = request.records
            if records.last?.step.generation == request.generation - 1 {
                records = ScreenGuideActBatch.settled(records, unchanged: unchanged)
            }
            var sendsPicture = ScreenGuideActPicture.isNeeded(
                for: observation, records: records, unchanged: unchanged, wanted: request.wantsPicture || request.isRepeating
            )
            var look = Feature.Look(observation: observation, unchanged: unchanged, hasPicture: sendsPicture)
            await send(.observed(request.generation, look, elapsed()))
            let mentionsPet = ScreenGuidePetMention.isIn(request.messages)
            while true {
                // Checks a signature, which takes a moment.
                async let readDelegate = delegate.mayDraft()
                var jpeg: Data?
                var pet: Data?
                if sendsPicture {
                    // The front window can differ from the one the question was about.
                    var context = request.context
                    context.windowID = observation.windowID
                    let captureTime = screenGuideStopwatch(clock)
                    jpeg = try await act.picture(request.run, context, observation.windowID)
                    if mentionsPet { pet = await act.petPicture() }
                    timings.add(.stepCapture, captureTime())
                }
                // For each look, because the user may have changed or turned them off.
                let memories = memory.isOn() ? await memory.load() : []
                let mayDraft = await readDelegate
                try Task.checkCancellation()
                // Reading takes a moment, in which the setting, the model, its host or the consent may have changed.
                // The choice is read once, so the model whose consent is checked is the one that is asked.
                guard preferences.allowsAct(), let choice = preferences.actModel() ?? model.selected(),
                      let destination = model.destinationOf(choice), preferences.hasConsent(destination.id),
                      request.earlier.map({ $0.destinationID == destination.id }) ?? true
                else { throw ScreenGuideActEnd.notAllowed }
                silence.restart(at: elapsed())
                let modelRequest = ScreenGuideModelRequest(
                    systemInstructions: ScreenGuideActPrompt.systemInstructions(
                        hasPicture: sendsPicture, hasApp: observation.hasApp, canUseApps: preferences.allowsAppControl(),
                        pet: !mentionsPet ? .notMentioned : !sendsPicture ? .withThePicture : pet == nil ? .hidden : .shown,
                        canDelegate: mayDraft
                    ),
                    prompt: ScreenGuideActPrompt.prompt(
                        messages: request.messages, appName: observation.hasApp ? request.context.appName : nil,
                        records: records, observation: observation, hasPicture: sendsPicture, isRepeating: request.isRepeating, eraser: request.eraser,
                        earlier: request.earlier,
                        memories: ScreenGuideMemory.sent(memory.isOn() ? memories : [], with: request.messages.joined(separator: "\n"), to: destination)
                    ),
                    // A drawing needs room.
                    jpeg: jpeg, reference: pet, model: choice, effort: .low, maximumOutputTokens: 16384, destinationID: destination.id
                )
                let reply: Reply
                do {
                    reply = try await ask(
                        modelRequest, request, observation, mayDraft: mayDraft, silence: silence, elapsed: elapsed, timings: &timings,
                        send: send
                    )
                } catch ScreenGuideFailure.rateLimited where !pauses.isEmpty {
                    // Nothing was proposed yet.
                    await send(.modelBusy(request.generation))
                    try await clock.sleep(for: pauses.removeFirst())
                    // The app may have changed meanwhile. This is still the same look, so it never counts as an unchanged one.
                    observation = try await observe(request)
                    look.observation = observation
                    look.wasAsked = false
                    await send(.observed(request.generation, look, elapsed()))
                    continue
                }
                guard case let .ended(replyEnd) = reply else {
                    if case let .needsPicture(reason) = reply { gaveUp = reason }
                    sendsPicture = true
                    look.hasPicture = true
                    look.wasAsked = true
                    await send(.observed(request.generation, look, elapsed()))
                    continue
                }
                end = replyEnd
                break
            }
        } catch is CancellationError {
            return
        } catch let failure as ScreenGuideActEnd {
            end = .failed(failure)
        } catch let failure as ScreenGuideFailure
            where gaveUp != nil && [.visionUnsupported, .captureFailed, .screenRecordingDenied].contains(failure) {
            // Without a picture, what the model said from the list stands.
            end = .failed(.cannot(gaveUp ?? ""))
        } catch {
            end = .failed(.model(error as? ScreenGuideFailure ?? .requestFailed))
        }
        await send(.replied(request.generation, end, elapsed()))
    }

    /// An app that cannot be read is one with nothing in it, if the run may open another.
    private func observe(_ request: Request) async throws -> ScreenGuideObservation {
        do {
            return try await opened(request)
        } catch let end as ScreenGuideActEnd
            where (end == .blocked(.deniedApp) || end == .windowUnavailable) && preferences.allowsAppControl() {
            return .empty
        }
    }

    /// An app that was just opened may need longer for its first window.
    private func opened(_ request: Request) async throws -> ScreenGuideObservation {
        var checks = 0
        if let last = request.records.last, last.step.generation == request.generation - 1, case .openApp = last.step.operation,
           [.appOpened, .unconfirmed].contains(last.outcome) { checks = Self.windowChecks }
        while true {
            do {
                return try await act.observe(request.run, request.generation, request.context)
            } catch ScreenGuideActEnd.windowUnavailable where checks > 0 {
                checks -= 1
                try await clock.sleep(for: Self.windowInterval)
            }
        }
    }

    /// Reads one reply. It is read in a task of its own, which is cancelled to give the request up early.
    private func ask(
        _ modelRequest: ScreenGuideModelRequest, _ request: Request, _ observation: ScreenGuideObservation, mayDraft: Bool,
        silence: ScreenGuideActSilence, elapsed: @escaping @Sendable () -> Duration, timings: inout ScreenGuideTimings,
        send: Send<Feature.Action>
    ) async throws -> Reply {
        let hasPicture = modelRequest.jpeg != nil
        let asksToDelete = ScreenGuideDeletion.isAsked(in: request.messages)
        let isBrowser = ScreenGuideActPolicy.isBrowserOrUnknown(bundleID: observation.bundleID)
        let mayDelete = asksToDelete && !isBrowser
        let replyTime = screenGuideStopwatch(clock)
        let events = model.stream(modelRequest)
        let (result, firstText) = await withTaskGroup(of: (Result<Reply, any Error>, Duration?).self) { group in
            group.addTask {
                var iterator = events.makeAsyncIterator()
                var splitter = ScreenGuideActLineSplitter()
                var steps = 0
                var sentences = 0
                var hasText = false
                var firstText: Duration?

                /// Nil while the reply may go on.
                func take(_ item: String) async -> Reply? {
                    // Small models begin with a sentence. More than two, or a tag such as <think>, are thoughts, and a step
                    // among those may be one the model then decides against.
                    if steps == 0, sentences < 2, !item.contains(where: { "{}[]<>`".contains($0) }) {
                        sentences += 1
                        return nil
                    }
                    guard let line = try? ScreenGuideActStepParser.parseLine(item) else { return .ended(.badLine) }
                    let withPicture: Reply = steps == 0 ? .needsPicture() : .ended(.complete(wantsPicture: true))
                    guard case let .step(proposal) = line else {
                        return hasPicture || !observation.hasApp ? .ended(.badLine) : withPicture
                    }
                    // From the list alone, some models take a canvas for something that cannot be used.
                    if proposal.kind == .cannot, steps == 0, !hasPicture, observation.hasApp, !ScreenGuideActPicture.isSensitive(observation) {
                        return .needsPicture(gaveUp: proposal.reason)
                    }
                    // Nobody offered it.
                    if case .delegate = proposal.kind, !mayDraft || !delegate.isOn() { return .ended(.badLine) }
                    var decision = ScreenGuideActStepValidator.decide(
                        proposal, in: observation, generation: request.generation, index: steps, targetPID: request.context.pid,
                        mayDelete: mayDelete
                    )
                    if case let .confirm(step, _) = decision, step.operation.isPointer {
                        // The model chose places in a picture it has not seen.
                        guard hasPicture else { return withPicture }
                        // Asking what is there may dismiss a popover.
                        guard preferences.allowsAct() else { return .ended(.failed(.notAllowed)) }
                        do {
                            let pointed = try await act.pointerFacts(request.run, step)
                            decision = ScreenGuideActStepValidator.decide(
                                step, isRisky: proposal.isRisky, pointed: pointed, targetPID: request.context.pid,
                                bundleID: observation.bundleID
                            )
                        } catch {
                            return .ended(.failed(error as? ScreenGuideActEnd ?? .windowUnavailable))
                        }
                    }
                    if case let .handOver(step, .deletes) = decision {
                        Logger.screenGuide.notice("Act deletion left to the user: \(step.operation.modelName, privacy: .public), asked for \(asksToDelete, privacy: .public), browser \(isBrowser, privacy: .public)")
                    }
                    var endsReply = false
                    switch decision {
                    case .end(.badStep), .end(.unavailableStep): return .ended(.badLine)
                    case .end, .handOver, .fail: endsReply = true
                    // What was written for this window must not be done in another.
                    case let .confirm(step, _): endsReply = step.operation.isAppStep
                    case .automatic: break
                    }
                    await send(.proposed(
                        request.generation, .init(index: steps, decision: decision, reason: proposal.reason), elapsed()
                    ))
                    steps += 1
                    return endsReply || steps == Feature.maximumStepsPerReply ? .ended(.complete(wantsPicture: false)) : nil
                }

                do {
                    while let event = try await iterator.next() {
                        var items: [String] = []
                        switch event {
                        case .working: break
                        case let .text(piece):
                            if !piece.isEmpty { hasText = true }
                            items = splitter.append(piece)
                        // The whole reply again, unless there were no pieces.
                        case let .completed(final): if !hasText { items = splitter.append(final) }
                        }
                        if event != .working, firstText == nil { firstText = replyTime() }
                        silence.hear(at: elapsed(), isText: event != .working)
                        for item in items {
                            guard let reply = await take(item) else { continue }
                            // Waiting once more, cancelled, is what ends the request at once.
                            withUnsafeCurrentTask { $0?.cancel() }
                            _ = try? await iterator.next()
                            return (.success(reply), firstText)
                        }
                    }
                    // A cancelled stream just ends, and an unfinished line must not count then.
                    try Task.checkCancellation()
                    for item in splitter.finish() {
                        if let reply = await take(item) { return (.success(reply), firstText) }
                    }
                    return (.success(.ended(steps == 0 ? .badLine : .complete(wantsPicture: false))), firstText)
                } catch ScreenGuideFailure.rateLimited where steps > 0 {
                    // The steps that did arrive are good. The next look asks again.
                    return (.success(.ended(.complete(wantsPicture: false))), firstText)
                } catch {
                    return (.failure(error), firstText)
                }
            }
            return await group.next() ?? (.failure(CancellationError()), nil)
        }
        if let firstText { timings.add(.firstText, firstText) }
        timings.add(.reply, replyTime())
        try Task.checkCancellation()
        return try result.get()
    }
}

/// Gives up on a model that writes nothing.
private final class ScreenGuideActSilence: Sendable {
    private struct State {
        var firstTextBy: Duration
        var lastEvent: Duration?
    }

    private let remaining: Duration
    private let state: OSAllocatedUnfairLock<State>

    /// Thinking does not count before the first text. Afterwards anything that arrives does.
    private static var quietLimit: Duration { .seconds(45) }
    private static var totalLimit: Duration { .seconds(300) }

    init(remaining: Duration) {
        self.remaining = remaining
        state = OSAllocatedUnfairLock(initialState: State(firstTextBy: min(ScreenGuideActFeature.lookLimit, remaining)))
    }

    /// A new request is about to be sent.
    func restart(at now: Duration) {
        let firstTextBy = now + max(.zero, min(ScreenGuideActFeature.lookLimit, remaining - now))
        state.withLock { $0 = State(firstTextBy: firstTextBy) }
    }

    func hear(at now: Duration, isText: Bool) {
        state.withLock { if isText || $0.lastEvent != nil { $0.lastEvent = now } }
    }

    /// Returns true when the time is up, and false when cancelled.
    func wait(on clock: any Clock<Duration>, elapsed: @Sendable () -> Duration) async -> Bool {
        while true {
            let deadline = state.withLock { min($0.lastEvent.map { $0 + Self.quietLimit } ?? $0.firstTextBy, Self.totalLimit) }
            let left = deadline - elapsed()
            if left <= .zero { return true }
            // Never longer than the quiet limit: the first text brings the deadline closer.
            guard (try? await clock.sleep(for: min(left, Self.quietLimit))) != nil else { return false }
        }
    }
}
