//
//  OpenAISettingView.swift
//  Modules
//
//  Created by Bo Liu on 20.11.25.
//

import ComposableArchitecture
import SwiftUI
import Design

@available(macOS 26.0, *)
public struct OpenAISettingView: View {
    @SwiftUI.Bindable var store: StoreOf<OpenAISettingReducer>
    @FocusState private var isHostFocused: Bool
    
    static let hostHint = "For another service with an OpenAI-compatible API, enter its address, for example api.deepseek.com, openrouter.ai/api/v1, api.trustedrouter.com, api.martllm.com or api.aiapi.network."

    public init(store: StoreOf<OpenAISettingReducer>) {
        self.store = store
    }
    
    public var body: some View {
        WithPerceptionTracking {
            ScrollView {
                VStack(alignment: .leading) {
                    HStack {
                        Text("API Key:".localized())
                        Spacer()
                    }
                    
                    HStack {
                        SecureInputView("sk-", text: $store.apiKey)
                            
                        ModelKeyCheckMark(check: store.check)

                        Button {
                            store.send(.check)
                        } label: {
                            Text("Check".localized())
                        }
                    }
                    ModelKeyCheckMessage(check: store.check)
                        .padding(.bottom, 10)
                    
                    HStack {
                        Text("API Host:")
                        Spacer()
                    }
                    TextField("", text: $store.host)
                        .focused($isHostFocused)
                        .onSubmit { store.send(.hostEntered) }
                        .onChange(of: isHostFocused) { _, isFocused in
                            if !isFocused { store.send(.hostEntered) }
                        }
                    Text(Self.hostHint.localized())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text(verbatim: "\(OpenAIAddress.base(store.host))/chat/completions")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.bottom, 10)
                    HStack {
                        Text("Models:".localized())
                        Spacer()
                    }
                    ProviderModelList(.openai, models: store.models)
                }
                .padding()
            }
            .onAppear {
                store.send(.appear)
            }
        }
    }
}

#Preview {
    if #available(macOS 26.0, *) {
        OpenAISettingView(store: .init(initialState: .init(), reducer: OpenAISettingReducer.init))
    }
}
