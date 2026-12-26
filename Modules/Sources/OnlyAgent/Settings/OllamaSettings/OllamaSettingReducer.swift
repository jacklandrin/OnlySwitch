//
//  OllamaSettingReducer.swift
//  Modules
//
//  Created by Bo Liu on 18.11.25.
//

import ComposableArchitecture
import Sharing
import Dependencies

@available(macOS 26.0, *)
@Reducer
public struct OllamaSettingReducer {
    @ObservableState
    public struct State: Equatable {
        var host: String = "http://localhost:11434"
        var modelTags: IdentifiedArrayOf<OllamaTag> = []
        var problem: Problem?
        public init() {}
    }

    /// Why there is no model to choose.
    enum Problem: String, CaseIterable, Sendable {
        case unreachable = "Ollama could not be reached at this address. Check that it is running."
        case noModels = "Ollama has no models yet. Download one in Ollama first."
    }

    private enum CancelID { case fetch }

    public init() {}
    
    @CasePathable
    public enum Action: BindableAction {
        case appear
        case refresh
        case finishFetching(TaskResult<[ProviderModel]>)
        case binding(BindingAction<State>)
    }
    
    @Shared(.ollamaUrl) var ollamaUrl: String
    @Shared(.ollamaModels) var ollamaModels: [OllamaTag]
    @Dependency(\.modelProviderService) var modelProviderService
    @Dependency(\.continuousClock) var clock
    
    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
                case .appear:
                    state.host = ollamaUrl
                    state.modelTags = IdentifiedArray(uniqueElements: ollamaModels)
                    return refresh(state: &state)
                    
                case let .finishFetching(.success(providerModels)):
                    $ollamaModels.withLock { $0 = providerModels.ollamaTags }
                    state.modelTags = IdentifiedArray(uniqueElements: ollamaModels)
                    state.problem = providerModels.isEmpty ? .noModels : nil
                    return .none
                    
                case .finishFetching(.failure):
                    state.problem = .unreachable
                    return .none
                    
                case .refresh:
                    return refresh(state: &state)
                    
                case .binding(\.host):
                    modelProviderService.setAPIKey(.ollama, "", state.host.pasted)
                    state.problem = nil
                    state.modelTags = []
                    return refresh(state: &state, after: .milliseconds(600))
                    
                case .binding:
                    return .none
            }
        }
    }
    
    private func refresh(state: inout State, after delay: Duration = .zero) -> EffectOf<Self> {
        let service = modelProviderService
        return .run { [clock] send in
            // Not at every letter of an address.
            if delay > .zero { try await clock.sleep(for: delay) }
            await send(
                .finishFetching(
                    TaskResult {
                        try await service.models(.ollama)
                    }
                )
            )
        }
        .cancellable(id: CancelID.fetch, cancelInFlight: true)
    }
}
