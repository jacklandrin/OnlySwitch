import Foundation

public enum ScreenGuideTeachLook: Equatable, Sendable {
    case step(ScreenGuideTeachStep)
    case pause(ScreenGuideTeachPause)
    case end(ScreenGuideTeachEnd)
}

/// Takes one picture of the front window and asks the model for one step. Changes nothing.
struct ScreenGuideTeachLooker: Sendable {
    let teach: ScreenGuideTeachClient
    let screen: ScreenGuideScreenClient
    let model: ScreenGuideModelClient
    let preferences: ScreenGuidePreferencesClient

    /// `destinationID` is where the lesson began. The steps are that provider's words, so no other one gets them.
    func look(goal: String, steps: [String], destinationID: String?) async -> ScreenGuideTeachLook {
        do {
            let before = await teach.surroundings()
            if let pause = ScreenGuideTeachPolicy.pause(in: before) { return .pause(pause) }
            guard let context = before.context else { return .pause(.ownApp) }
            let scene = await teach.scene(context)
            // Always the front window alone. The display could show a password manager behind it.
            let capture = try await screen.capture(context, .window)
            // A password field may have got the keyboard meanwhile. Then the picture is thrown away.
            if let pause = ScreenGuideTeachPolicy.pause(in: await teach.surroundings()) { return .pause(pause) }
            guard let destination = model.destination(), destination.id == destinationID, preferences.hasConsent(destination.id)
            else { return .end(.notAllowed) }
            let reply = try await model.ask(ScreenGuideModelRequest(
                systemInstructions: ScreenGuideTeachPrompt.systemInstructions,
                prompt: ScreenGuideTeachPrompt.prompt(goal: goal, appName: context.appName, steps: steps, scene: scene),
                jpeg: capture.jpeg
            ))
            switch try ScreenGuideTeachReplyParser.parse(reply) {
            case let .end(end): return .end(end)
            case let .step(proposal):
                let aim = await teach.aim(proposal, context, capture.frame)
                let names = [aim.name, proposal.target?.label, proposal.menu].compactMap(\.self)
                return .step(ScreenGuideTeachStep(
                    instruction: proposal.instruction, appName: context.appName, aim: aim,
                    needsCaution: ScreenGuideTeachPolicy.needsCaution(
                        instruction: proposal.instruction, names: names, bundleID: before.bundleID
                    ),
                    scene: scene
                ))
            }
        } catch {
            return .pause(.failed(error as? ScreenGuideFailure ?? .requestFailed))
        }
    }
}
