//
//  ClaudeSettingView.swift
//  Modules
//
//  Created by Louis Saks on 23.06.26.
//

import ComposableArchitecture
import SwiftUI
import Design

@available(macOS 26.0, *)
public struct ClaudeSettingView: View {
    @SwiftUI.Bindable var store: StoreOf<ClaudeSettingReducer>

    public init(store: StoreOf<ClaudeSettingReducer>) {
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
                        SecureInputView("sk-ant-...", text: $store.apiKey)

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
                    ProviderModelList(.claude, models: store.models)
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
        ClaudeSettingView(store: .init(initialState: .init(), reducer: ClaudeSettingReducer.init))
    }
}
