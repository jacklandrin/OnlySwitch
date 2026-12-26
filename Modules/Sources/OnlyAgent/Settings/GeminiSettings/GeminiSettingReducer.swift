//
//  GeminiSettingReducer.swift
//  Modules
//
//  Created by Bo Liu on 06.12.25.
//

import ComposableArchitecture
import Dependencies
import Foundation

@available(macOS 26.0, *)
@Reducer
public struct GeminiSettingReducer {
    @ObservableState
    public struct State: Equatable {
        public var apiKey: String = ""
        public var models: [String] = []
        public var check: ModelKeyCheck?
        public init() {}
    }
    
    @CasePathable
    public enum Action: BindableAction {
        case appear
        case check
        case getModels(TaskResult<[String]>)
        case checked(ModelRequestFailure?)
        case binding(BindingAction<State>)
    }
    
    @Dependency(\.modelProviderService) var modelProviderService
    @Shared var apiKey: String

    public init() {
        self.init(apiKey: Shared(wrappedValue: "", .geminiAPIKey))
    }

    init(apiKey: Shared<String>) {
        _apiKey = apiKey
    }

    private enum CancelID { case check }
    
    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .appear:
                state.apiKey = apiKey
                return loadModels()

            case .getModels(.success(let models)):
                state.models = models
                return .none

            case .getModels(.failure):
                return .none

            // Kept at once: nothing tells the user that a key is lost without "Check".
            case .binding(\.apiKey):
                $apiKey.withLock { $0 = state.apiKey.pasted }
                state.check = $apiKey.saveError == nil ? nil : .notSaved
                return .cancel(id: CancelID.check)

            case .check:
                // Saving again may work now. A key that is not kept must not look fine.
                $apiKey.withLock { $0 = state.apiKey.pasted }
                guard $apiKey.saveError == nil else {
                    state.check = .notSaved
                    return .none
                }
                state.check = .running
                return .run { [modelProviderService] send in
                    await send(.checked(await modelProviderService.test(.gemini)))
                }
                .cancellable(id: CancelID.check, cancelInFlight: true)

            case let .checked(failure):
                state.check = failure.map { .failed($0) } ?? .passed
                return .none

            case .binding:
                return .none
            }
        }
    }

    private func loadModels() -> Effect<Action> {
        .run { [modelProviderService] send in
            await send(.getModels(TaskResult { try await modelProviderService.models(.gemini).map(\.model) }))
        }
    }
}
