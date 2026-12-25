import ComposableArchitecture
import ScreenGuide
import SwiftUI

/// What Skywalk remembers, as a section of its settings.
struct ScreenGuideMemorySettingsSection: View {
    @Bindable var store: StoreOf<ScreenGuideMemorySettingsFeature>

    var body: some View {
        Section {
            Toggle(text("Screen Guide Memory Use"), isOn: Binding(get: { store.isOn }, set: { store.send(.toggled($0)) }))
            if store.memories.isEmpty {
                Text(text("Screen Guide Memory Empty")).foregroundStyle(.secondary)
            }
            ForEach(store.memories) { row($0) }
            if store.draft == nil, let problem = store.problem {
                Label(text(problem.messageKey), systemImage: "exclamationmark.triangle").font(.caption)
            }
            HStack {
                Button(text("Add")) { store.send(.addTapped) }
                Spacer()
                Button(text("Show in Finder")) { store.send(.showFolderTapped) }
            }
        } header: {
            Text(text("Screen Guide Memory"))
        } footer: {
            Text(text("Screen Guide Memory Footer")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { store.send(.load) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.send(.load) }
        .sheet(isPresented: Binding(get: { store.draft != nil }, set: { if !$0 { store.send(.binding(.set(\.draft, nil))) } })) { editor }
    }

    private func row(_ memory: ScreenGuideMemory) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ScreenGuideVisibleText.paragraphs(memory.text)).lineLimit(3)
                if memory.isLocalOnly {
                    Label(text("Screen Guide Memory Local Only"), systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { store.send(.editTapped(memory.id)) } label: { Label(text("Edit"), systemImage: "pencil").labelStyle(.iconOnly) }
                .accessibilityLabel(text("Edit") + ", " + memory.text)
            Button { store.send(.deleteTapped(memory.id)) } label: { Label(text("Delete"), systemImage: "trash").labelStyle(.iconOnly) }
                .accessibilityLabel(text("Delete") + ", " + memory.text)
        }
        .buttonStyle(.borderless)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text("Screen Guide Memory")).font(.headline)
            TextField(text("Screen Guide Memory Example"), text: draft(\.text, else: ""), axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
            Toggle(text("Screen Guide Memory Local Only"), isOn: draft(\.isLocalOnly, else: false))
            if let problem = store.problem {
                Label(text(problem.messageKey), systemImage: "exclamationmark.triangle").font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(text("Cancel"), role: .cancel) { store.send(.binding(.set(\.draft, nil))) }.keyboardShortcut(.cancelAction)
                Button(text("Save")) { store.send(.saveTapped) }.keyboardShortcut(.defaultAction).disabled(!store.canSave)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func draft<Value>(_ path: WritableKeyPath<ScreenGuideMemory, Value>, else value: Value) -> Binding<Value> {
        Binding(get: { store.draft?[keyPath: path] ?? value }, set: { new in
            guard var draft = store.draft else { return }
            draft[keyPath: path] = new
            store.send(.binding(.set(\.draft, draft)))
        })
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
