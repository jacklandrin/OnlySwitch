import AppKit
import ComposableArchitecture
import SwiftUI

/// The task as the agent will get it. What is in the editor is what is sent, and nothing else is.
struct ScreenGuideDelegateView: View {
    let store: StoreOf<ScreenGuideDelegateFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text("Screen Guide Delegate Title"), systemImage: "paperplane").font(.subheadline.bold())
            Text(verbatim: store.title).fixedSize(horizontal: false, vertical: true)
            switch store.stage {
            case .loading, .editing: draft
            case .creating: progress("Screen Guide Delegate Creating")
            case .created: ending("Screen Guide Delegate Created", systemImage: "checkmark.circle")
            case .uncertain: ending("Screen Guide Delegate Uncertain", systemImage: "exclamationmark.triangle")
            case .dropped: if let problem = store.problem { warning(problem.messageKey) }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    @ViewBuilder private var draft: some View {
        if store.stage == .loading { progress("Screen Guide Delegate Loading") } else { targets }
        Text(text("Screen Guide Delegate Text")).font(.caption.bold())
        TextEditor(text: Binding(get: { store.text }, set: { store.send(.textChanged($0)) }))
            .font(.callout)
            .scrollContentBackground(.hidden)
            .frame(height: 200)
            .padding(4)
            .background(.quaternary, in: .rect(cornerRadius: 6))
            .accessibilityLabel(Text(text("Screen Guide Delegate Text")))
        // Tells that there is more to scroll to.
        Text(verbatim: String(format: text("Screen Guide Act Characters %d"), store.length)).font(.caption).foregroundStyle(.secondary)
        if store.isTooLong { warning("Screen Guide Delegate Too Long") }
        Text(text("Screen Guide Delegate Note")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
            Button(text("Cancel")) { store.send(.declineTapped) }
            // Never the default button and never reachable with the keyboard, so Return and Space cannot create anything.
            Button(text("Screen Guide Delegate Create")) { create() }
                .buttonStyle(.borderedProminent).focusable(false).disabled(!store.canCreate)
        }
    }

    private func create() {
        // Whatever the system's keyboard settings make reachable.
        if NSApp.currentEvent?.type == .keyDown { return }
        // Letters that an input method still holds are on screen but not in the text yet.
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.hasMarkedText() {
            editor.unmarkText()
            editor.inputContext?.discardMarkedText()
            store.send(.textChanged(editor.string))
        }
        store.send(.createTapped)
    }

    @ViewBuilder private var targets: some View {
        if let problem = store.problem {
            warning(problem.messageKey)
            if problem == .notRunning {
                Button(text("Screen Guide Delegate Open")) { store.send(.openOrcaTapped) }
            } else if store.projects.isEmpty {
                Button(text("Screen Guide Retry")) { store.send(.reloadTapped) }
            }
        } else if store.projects.isEmpty {
            warning("Screen Guide Delegate No Projects")
            Button(text("Screen Guide Retry")) { store.send(.reloadTapped) }
        }
        if !store.projects.isEmpty, store.agents.isEmpty {
            warning("Screen Guide Delegate No Agents")
            Button(text("Screen Guide Retry")) { store.send(.reloadTapped) }
        } else if !store.projects.isEmpty {
            picker("Screen Guide Delegate Project", selection: store.projectID, store.projects.map { ($0.id, $0.name) }) { .projectSelected($0) }
            picker("Screen Guide Delegate Agent", selection: store.agentID, store.agents.map { ($0.id, $0.name) }) { .agentSelected($0) }
        }
    }

    private func picker(
        _ key: String, selection: String?, _ choices: [(id: String, name: String)],
        select: @escaping (String) -> ScreenGuideDelegateFeature.Action
    ) -> some View {
        Picker(text(key), selection: Binding(get: { selection }, set: { if let id = $0 { store.send(select(id)) } })) {
            if selection == nil { Text(text("Screen Guide Delegate Choose")).tag(String?.none) }
            ForEach(choices, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) }
        }
    }

    @ViewBuilder private func ending(_ key: String, systemImage: String) -> some View {
        Label(text(key), systemImage: systemImage).fixedSize(horizontal: false, vertical: true)
        Button(text("Screen Guide Delegate Open")) { store.send(.openOrcaTapped) }
    }

    private func warning(_ key: String) -> some View {
        Label(text(key), systemImage: "exclamationmark.triangle").font(.caption).fixedSize(horizontal: false, vertical: true)
    }

    private func progress(_ key: String) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(text(key))
        }
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}

public extension ScreenGuideDelegateFailure {
    var messageKey: String {
        switch self {
        case .notInstalled: "Screen Guide Delegate Not Installed"
        case .notRunning: "Screen Guide Delegate Not Running"
        case .refused: "Screen Guide Delegate Refused"
        case .needsSetup: "Screen Guide Delegate Needs Setup"
        // For a creation this is the stage `uncertain`.
        case .unknown: "Screen Guide Delegate Unreadable"
        }
    }
}

public extension ScreenGuideDelegateFeature.State {
    /// For VoiceOver. The text is read in its editor.
    var announcement: String? {
        func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
        return switch stage {
        case .loading: text("Screen Guide Delegate Title") + ": " + title
        case .editing, .dropped: problem.map { text($0.messageKey) }
        case .creating: text("Screen Guide Delegate Creating")
        case .created: text("Screen Guide Delegate Created")
        case .uncertain: text("Screen Guide Delegate Uncertain")
        }
    }
}
