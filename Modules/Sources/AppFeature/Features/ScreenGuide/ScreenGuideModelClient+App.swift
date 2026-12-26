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
                destination: { nil }, destinationOf: { _ in nil }, selected: { nil }, select: { _ in }, changes: { .finished },
                available: { [] },
                ask: { _ in throw ScreenGuideFailure.noModel },
                stream: { _ in .finished(throwing: ScreenGuideFailure.noModel) }
            )
        }
        @Dependency(\.modelProviderService) var service
        @Dependency(\.agentConversationClient) var agent
        return Self(
            destination: {
                @Shared(.currentAIModel) var current
                return current.flatMap { model in model.modelProvider.map { destination($0, model.model) } }
            },
            destinationOf: { choice in
                ModelProvider(rawValue: choice.provider).map { destination($0, choice.model) }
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
            changes: { ScreenGuideSettingsChanges.stream() },
            available: { [agent] in groups(await agent.availableModels()) },
            ask: { [service] request in
                @Shared(.currentAIModel) var model
                return try await ask(request, model: model, service: service)
            },
            stream: { [service] request in
                @Shared(.currentAIModel) var model
                return stream(request, model: model, service: service)
            }
        )
    }

    @available(macOS 26.0, *)
    private static func destination(_ provider: ModelProvider, _ model: String) -> ScreenGuideDestination {
        let destination = ModelDestination.of(provider).serving(model)
        return ScreenGuideDestination(id: destination.id, displayName: destination.displayName, isLocal: destination.isLocal)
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
        var text = ""
        for try await event in stream(request, model: model, service: service) {
            switch event {
            case let .text(piece): text += piece
            case let .completed(final): if !final.isEmpty { text = final }
            case .working: break
            }
        }
        // A cancelled stream just ends, which must not look like a short reply.
        try Task.checkCancellation()
        return text
    }

    static func stream(
        _ request: ScreenGuideModelRequest, model selected: CurrentAIModel?, service: ModelProviderService
    ) -> AsyncThrowingStream<ScreenGuideModelEvent, any Error> {
        // A request's own model is never replaced: consent was checked for where that one sends.
        let model = request.model.map { CurrentAIModel(provider: $0.provider, model: $0.model) } ?? selected
        guard let model, let provider = model.modelProvider else { return .finished(throwing: ScreenGuideFailure.noModel) }
        // Consent was checked for one place, and the host may have changed since.
        if let destinationID = request.destinationID {
            guard #available(macOS 26.0, *), destination(provider, model.model).id == destinationID else {
                return .finished(throwing: ScreenGuideFailure.requestFailed)
            }
        }
        let maximumOutputTokens = ModelOutputLimit.allowed(request.maximumOutputTokens, provider: provider, model: model.model)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // The output limit also covers hidden reasoning on Gemini and OpenAI models.
                    for try await event in try await service.instructedChatStream(ModelGenerationRequest(
                        provider: provider, model: model.model, purpose: .screenGuide,
                        systemInstructions: request.systemInstructions, prompt: request.prompt, maximumOutputTokens: maximumOutputTokens,
                        images: [request.jpeg, request.reference].compactMap { $0.map { ModelGenerationImage(data: $0, mimeType: "image/jpeg") } },
                        effort: request.effort.map { switch $0 { case .low: .low } }
                    )) {
                        switch event {
                        case let .contentDelta(delta): continuation.yield(.text(delta))
                        case let .completed(final): continuation.yield(.completed(final))
                        case .thinkingDelta: continuation.yield(.working)
                        }
                    }
                    continuation.finish()
                } catch let error as CancellationError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: failure(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func failure(_ error: any Error) -> ScreenGuideFailure {
        let failure = ModelRequestFailure(error)
        Logger.screenGuide.warning("Model request failed: \(String(describing: failure), privacy: .public)")
        return switch failure {
        case .missingCredentials: .missingCredentials
        case .imageUnsupported: .visionUnsupported
        case .timedOut: .timedOut
        case .rateLimited: .rateLimited
        case .usageLimitReached: .usageLimitReached
        case .other: .requestFailed
        }
    }
}
