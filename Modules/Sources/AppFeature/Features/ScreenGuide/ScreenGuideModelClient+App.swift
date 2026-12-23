import Dependencies
import Extensions
import OnlyAgent
import OSLog
import ScreenGuide
import Sharing

extension ScreenGuideModelClient {
    static var app: Self {
        guard #available(macOS 26.0, *) else { return Self(destination: { nil }, ask: { _ in throw ScreenGuideFailure.noModel }) }
        @Dependency(\.modelProviderService) var service
        return Self(
            destination: {
                ModelDestination.current().map { ScreenGuideDestination(id: $0.id, displayName: $0.displayName) }
            },
            ask: { [service] request in
                @Shared(.currentAIModel) var model
                return try await ask(request, model: model, service: service)
            }
        )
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
