import ComposableArchitecture
import SwiftUI

struct ScreenGuideMemoryView: View {
    let store: StoreOf<ScreenGuideMemoryFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.stage {
            case let .proposed(words): proposal(words)
            case let .saving(words):
                HStack {
                    ProgressView().controlSize(.small)
                    line(words)
                }
            case let .saved(words):
                Label(text("Screen Guide Memory Saved"), systemImage: "checkmark.circle").font(.subheadline.bold())
                line(words)
            case let .refused(problem):
                Label(text(problem.messageKey), systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
            case let .list(memories): list(memories)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    @ViewBuilder private func proposal(_ words: String) -> some View {
        Text(text("Screen Guide Memory Ask")).font(.subheadline.bold())
        line(words)
        Toggle(text("Screen Guide Memory Local Only"), isOn: Binding(
            get: { store.isLocalOnly }, set: { store.send(.localOnlyToggled($0)) }
        ))
        .font(.caption)
        HStack {
            Button(text("Screen Guide Plan Decline")) { store.send(.declineTapped) }
            // Deliberately not the default button: Return may still be on its way from the question.
            Button(text("Screen Guide Plan Confirm")) { store.send(.confirmTapped) }
                .buttonStyle(.borderedProminent)
                .disabled(!store.isArmed)
        }
    }

    @ViewBuilder private func list(_ memories: [ScreenGuideMemory]) -> some View {
        Text(text(memories.isEmpty ? "Screen Guide Memory Empty" : "Screen Guide Memory List")).font(.subheadline.bold())
        ViewThatFits(in: .vertical) {
            rows(memories)
            ScrollView { rows(memories) }
        }
        .frame(maxHeight: 260)
        if store.hasFailed {
            Label(text(ScreenGuideMemory.Problem.notDeleted.messageKey), systemImage: "exclamationmark.triangle").font(.caption)
        }
    }

    private func rows(_ memories: [ScreenGuideMemory]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(memories) { memory in
                HStack(alignment: .firstTextBaseline) {
                    line(memory.text)
                    Spacer()
                    Button { store.send(.forgetTapped(memory.id)) } label: {
                        Label(text("Delete"), systemImage: "trash").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(text("Delete") + ", " + memory.text)
                    .disabled(!store.isArmed)
                }
            }
        }
    }

    private func line(_ words: String) -> some View {
        Text(verbatim: ScreenGuideVisibleText.paragraphs(words)).lineLimit(8).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
