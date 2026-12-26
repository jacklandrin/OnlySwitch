//
//  GeminiSettingView.swift
//  Modules
//
//  Created by Bo Liu on 06.12.25.
//

import ComposableArchitecture
import SwiftUI
import Design

@available(macOS 26.0, *)
public struct GeminiSettingView: View {
    @SwiftUI.Bindable var store: StoreOf<GeminiSettingReducer>
    
    public init(store: StoreOf<GeminiSettingReducer>) {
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
                        SecureInputView("", text: $store.apiKey)
                            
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
                        Text("Models:".localized())
                        Spacer()
                    }
                    ProviderModelList(.gemini, models: store.models)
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
        GeminiSettingView(store: .init(initialState: .init(), reducer: GeminiSettingReducer.init))
    }
}
