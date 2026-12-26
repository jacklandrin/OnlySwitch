//
//  OpenAISettingReducer.swift
//  Modules
//
//  Created by Bo Liu on 20.11.25.
//

import ComposableArchitecture
import Dependencies
import Foundation

@available(macOS 26.0, *)
@Reducer
public struct OpenAISettingReducer {
    @ObservableState
    public struct State: Equatable {
        public var apiKey: String = ""
        public var host: String = "api.openai.com"
        public var models: [String] = []
        public var check: ModelKeyCheck?
        public init() {}
    }
    
    @CasePathable
    public enum Action: BindableAction {
        case appear
        case check
        case hostEntered
        case getModels(TaskResult<[String]>)
        case checked(ModelRequestFailure?)
        case binding(BindingAction<State>)
    }
    
    @Dependency(\.modelProviderService) var modelProviderService
    @Shared var apiKey: String
    @Shared var host: String

    public init() {
        self.init(apiKey: Shared(wrappedValue: "", .openAIAPIKey), host: Shared(.openAIHost))
    }

    init(apiKey: Shared<String>, host: Shared<String>) {
        _apiKey = apiKey
        _host = host
    }

    private enum CancelID { case check, models }
    
    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .appear:
                state.apiKey = apiKey
                state.host = host
                return loadModels()

            case .getModels(.success(let models)):
                state.models = models
                return .none

            case .getModels(.failure):
                state.models = []
                return .none

            // Kept at once: nothing tells the user that a key is lost without "Check".
            case .binding(\.apiKey):
                $apiKey.withLock { $0 = state.apiKey.pasted }
                state.check = $apiKey.saveError == nil ? nil : .notSaved
                return .cancel(id: CancelID.check)

            // Kept when it is complete: requests carry the key, which must not go to half an address.
            case .binding(\.host):
                state.check = nil
                state.models = []
                return .merge(.cancel(id: CancelID.check), .cancel(id: CancelID.models))

            case .hostEntered:
                let entered = state.host.pasted, isNew = host != entered
                if isNew { $host.withLock { $0 = entered } }
                // The key may still be the one of the service before, so a new service is only asked by "Check".
                guard state.models.isEmpty, !isNew || OpenAILive.isOfficial(host: entered) else { return .none }
                return loadModels()

            case .check:
                // Saving again may work now. A key that is not kept must not look fine.
                $apiKey.withLock { $0 = state.apiKey.pasted }
                guard $apiKey.saveError == nil else {
                    state.check = .notSaved
                    return .none
                }
                $host.withLock { $0 = state.host.pasted }
                state.check = .running
                return .run { [modelProviderService] send in
                    await send(.checked(await modelProviderService.test(.openai)))
                }
                .cancellable(id: CancelID.check, cancelInFlight: true)

            case let .checked(failure):
                state.check = failure.map { .failed($0) } ?? .passed
                // Another address has other models.
                return loadModels()

            case .binding:
                return .none
            }
        }
    }

    private func loadModels() -> Effect<Action> {
        .run { [modelProviderService] send in
            await send(.getModels(TaskResult { try await modelProviderService.models(.openai).map(\.model) }))
        }
        .cancellable(id: CancelID.models, cancelInFlight: true)
    }
}
