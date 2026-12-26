//
//  ModelProviderSettingView.swift
//  Modules
//
//  Created by Bo Liu on 18.11.25.
//

import ComposableArchitecture
import SwiftUI

@available(macOS 26.0, *)
public struct ModelProviderSettingView: View {
    @State private var selection: ModelProvider = .ollama
    
    // Kept here, because a store made in `body` starts empty whenever that runs again.
    @State private var ollama = Store(initialState: .init(), reducer: OllamaSettingReducer.init)
    @State private var openAI = Store(initialState: .init()) { OpenAISettingReducer() }
    @State private var codex = Store(initialState: .init(), reducer: CodexSettingReducer.init)
    @State private var gemini = Store(initialState: .init()) { GeminiSettingReducer() }
    @State private var claude = Store(initialState: .init()) { ClaudeSettingReducer() }

    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            // Custom Tab Bar
            HStack(spacing: 0) {
                CustomTabItem(
                    icon: "ollama",
                    title: "Ollama",
                    isSelected: selection == .ollama
                ) {
                    selection = .ollama
                }
                
                CustomTabItem(
                    icon: "openai",
                    title: "Open AI".localized(),
                    isSelected: selection == .openai
                ) {
                    selection = .openai
                }

                CustomTabItem(
                    icon: "codex",
                    title: "Codex".localized(),
                    isSelected: selection == .codex
                ) {
                    selection = .codex
                }
                
                CustomTabItem(
                    icon: "gemini",
                    title: "Gemini",
                    isSelected: selection == .gemini
                ) {
                    selection = .gemini
                }

                CustomTabItem(
                    icon: "claude",
                    title: "Claude",
                    isSelected: selection == .claude
                ) {
                    selection = .claude
                }
            }
            .frame(height: 70)

            // Content Area
            Group {
                switch selection {
                    case .ollama:
                        OllamaSettingView(store: ollama)
                    case .openai:
                        OpenAISettingView(store: openAI)
                    case .codex:
                        CodexSettingView(store: codex)
                    case .gemini:
                        GeminiSettingView(store: gemini)
                    case .claude:
                        ClaudeSettingView(store: claude)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@available(macOS 26.0, *)
private struct CustomTabItem: View {
    let icon: String
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    @State private var isHovered = false
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(icon, bundle: .module)
                    .resizable()
                    .scaledToFit()
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? .blue : (isHovered ? .blue.opacity(0.7) : .primary))
                    .frame(width: 30, height: 30)
                
                Text(title)
                    .font(.system(size: 11))
                    .foregroundColor(isSelected ? .blue : (isHovered ? .blue.opacity(0.7) : .primary))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.blue.opacity(0.2) : (isHovered ? Color.blue.opacity(0.1) : Color.clear))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .frame(width: 70)
    }
}

#Preview {
    if #available(macOS 26.0, *) {
        ModelProviderSettingView()
            .frame(width: 800, height: 600)
    }
}
