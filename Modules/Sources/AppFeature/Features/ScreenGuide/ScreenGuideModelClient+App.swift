import Dependencies
import Extensions
import OnlyAgent
import OSLog
import ScreenGuide
import Sharing

extension ScreenGuideModelClient {
    static var app: Self {
        guard #available(macOS 26.0, *) else {
            return Self(
                destination: { nil }, selected: { nil }, select: { _ in }, available: { [] },
                ask: { _ in throw ScreenGuideFailure.noModel }
            )
        }
        @Dependency(\.modelProviderService) var service
        @Dependency(\.agentConversationClient) var agent
        return Self(
            destination: {
                ModelDestination.current().map { ScreenGuideDestination(id: $0.id, displayName: $0.displayName) }
            },
            selected: {
                @Shared(.currentAIModel) var current
                return current.flatMap { current in
                    current.modelProvider.map { ScreenGuideModelChoice(provider: $0.rawValue, model: current.model) }
                }
            },
            select: { choice in
                @Shared(.currentAIModel) var current
                $current.withLock { $0 = CurrentAIModel(provider: choice.provider, model: choice.model) }
            },
            available: { [service, agent] in
                var models = await agent.availableModels()
                // Only Agent does not list Claude.
                if models[.claude] == nil { models[.claude] = try? await service.models(.claude).map(\.model) }
                return groups(models)
            },
            ask: { [service] request in
                @Shared(.currentAIModel) var model
                return try await ask(request, model: model, service: service)
            }
        )
    }

    static func groups(_ models: [ModelProvider: [String]]) -> [ScreenGuideModelGroup] {
        ModelProvider.allCases.compactMap { provider in
            guard let names = models[provider], !names.isEmpty else { return nil }
            return ScreenGuideModelGroup(id: provider.rawValue, title: provider.displayName, models: names)
        }
    }

    static func ask(
        _ request: ScreenGuideModelRequest, model: CurrentAIModel?, service: ModelProviderService
    ) async throws -> String {
        guard let model, let provider = model.modelProvider else { throw ScreenGuideFailure.noModel }
        do {
            var text = ""
            // The output limit also covers hidden reasoning on Gemini and OpenAI models.
            for try await event in try await service.instructedChatStream(ModelGenerationRequest(
                provider: provider, model: model.model, purpose: .screenGuide,
                systemInstructions: request.systemInstructions, prompt: request.prompt, maximumOutputTokens: 4096,
                images: [ModelGenerationImage(data: request.jpeg, mimeType: "image/jpeg")]
            )) {
                switch event {
                case let .contentDelta(delta): text += delta
                case let .completed(final): if !final.isEmpty { text = final }
                case .thinkingDelta: break
                }
            }
            return text
        } catch let error as CancellationError {
            throw error
        } catch {
            let failure = ModelRequestFailure(error)
            Logger.screenGuide.warning("Model request failed: \(String(describing: failure), privacy: .public)")
            throw switch failure {
            case .missingCredentials: ScreenGuideFailure.missingCredentials
            case .imageUnsupported: ScreenGuideFailure.visionUnsupported
            case .timedOut: ScreenGuideFailure.timedOut
            case .other: ScreenGuideFailure.requestFailed
            }
        }
    }
}
