import Extensions
import Foundation
import os

/// Reads the window, asks the model for one step and checks the answer. Changes nothing.
struct ScreenGuideActLooker: Sendable {
    struct Request: Sendable {
        var run: UUID
        var generation: Int
        var context: ScreenGuideContext
        var goal: String
        var records: [ScreenGuideActRecord]
        var last: ScreenGuideActFeature.Look?
    }

    let act: ScreenGuideActClient
    let model: ScreenGuideModelClient
    let preferences: ScreenGuidePreferencesClient
    let clock: any Clock<Duration>

    func look(_ request: Request) async -> Result<ScreenGuideActFeature.Look, ScreenGuideActEnd> {
        do {
            var observation = try await act.observe(request.run, request.generation, request.context)
            let isUnchanged = request.last?.observation.looksLike(observation) == true
            let unchanged = isUnchanged ? (request.last?.unchanged ?? 0) + 1 : 0
            guard unchanged < 2 else { return .failure(.noProgress) }
            // Reading takes a moment, in which the setting, the model, its host or the consent may have changed.
            guard preferences.allowsAct(), let destination = model.destination(), preferences.hasConsent(destination.id)
            else { return .failure(.notAllowed) }
            let replyTime = screenGuideStopwatch(clock)
            let reply = try await model.ask(ScreenGuideModelRequest(
                systemInstructions: ScreenGuideActPrompt.systemInstructions,
                prompt: ScreenGuideActPrompt.prompt(
                    goal: request.goal, appName: request.context.appName, records: request.records, observation: observation
                ),
                jpeg: observation.jpeg
            ))
            var timings = ScreenGuideTimings()
            timings.add(.reply, replyTime())
            Logger.screenGuide.info("Act look timings: \(timings.summary, privacy: .public)")
            let proposal = try ScreenGuideActStepParser.parse(reply)
            let decision = ScreenGuideActStepValidator.decide(
                proposal, in: observation, generation: request.generation, targetPID: request.context.pid
            )
            observation.jpeg = Data()
            return .success(.init(observation: observation, unchanged: unchanged, decision: decision, reason: proposal.reason))
        } catch let end as ScreenGuideActEnd {
            return .failure(end)
        } catch {
            return .failure(.model(error as? ScreenGuideFailure ?? .requestFailed))
        }
    }
}
