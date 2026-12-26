import ComposableArchitecture
import Extensions
import SwiftUI

/// The models of one provider. The one chosen here is the one Only Agent, Skywalk and Evolution use.
@available(macOS 26.0, *)
@Reducer
struct ProviderModelListFeature {
    @ObservableState
    struct State: Equatable {
        let provider: ModelProvider
        @Shared var current: CurrentAIModel?

        init(provider: ModelProvider, current: Shared<CurrentAIModel?> = Shared(.currentAIModel)) {
            self.provider = provider
            _current = current
        }

        func isCurrent(_ model: String) -> Bool { current == CurrentAIModel(provider: provider.rawValue, model: model) }
    }

    enum Action: Equatable { case modelTapped(String) }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .modelTapped(model):
                let provider = state.provider.rawValue
                state.$current.withLock { $0 = CurrentAIModel(provider: provider, model: model) }
                return .none
            }
        }
    }
}

@available(macOS 26.0, *)
struct ProviderModelList: View {
    let models: [String]
    @State private var store: StoreOf<ProviderModelListFeature>

    init(_ provider: ModelProvider, models: [String]) {
        self.models = models
        _store = State(initialValue: Store(initialState: .init(provider: provider)) { ProviderModelListFeature() })
    }

    static let hint = "Click a model to use it in Only Agent, Skywalk and Evolution."

    var body: some View {
        if !models.isEmpty {
            Text(Self.hint.localized()).font(.footnote).foregroundStyle(.secondary)
        }
        // A service can offer hundreds.
        LazyVStack(spacing: 0) {
            ForEach(models, id: \.self) { model in
                let isCurrent = store.state.isCurrent(model)
                Button { store.send(.modelTapped(model)) } label: {
                    HStack {
                        Text(verbatim: model)
                        Spacer()
                        if isCurrent { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .frame(height: 34)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                Divider()
            }
        }
    }
}
