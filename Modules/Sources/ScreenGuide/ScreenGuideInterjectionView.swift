import ComposableArchitecture
import SwiftUI

/// Changes or adds to a run that is under way, by voice or by typing.
struct ScreenGuideInterjectionView: View {
    @Bindable var store: StoreOf<ScreenGuideFeature>
    @FocusState private var isFocused: Bool

    var body: some View {
        if let interjection = store.interjection {
            VStack(alignment: .leading, spacing: 6) {
                if let listening = interjection.listening {
                    speech(listening)
                } else {
                    field(interjection)
                    if let failure = interjection.failure {
                        Label(text(failure.messageKey), systemImage: "mic.slash").font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let heard = interjection.heard {
                        Label(ScreenGuideActReport.heard(heard), systemImage: "ear").font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(text(hintKey)).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var hintKey: String {
        switch store.act?.stage {
        case .confirming: "Screen Guide Interject Hint Confirm"
        case .handingOver: "Screen Guide Interject Hint Continue"
        default: "Screen Guide Interject Hint"
        }
    }

    private func speech(_ listening: ScreenGuideListening) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(text("Screen Guide Interject Listening"), systemImage: "mic.fill").font(.subheadline.bold())
            if !listening.transcript.isEmpty {
                Text(verbatim: listening.transcript).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func field(_ interjection: ScreenGuideInterjection) -> some View {
        HStack {
            if interjection.isTyping {
                TextField(
                    text("Screen Guide Interject Placeholder"),
                    text: $store.interjectionText.sending(\.interjection.textChanged)
                )
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onChange(of: isFocused) { _, focused in
                    if !focused { store.send(.interjection(.typing(false))) }
                }
                .onSubmit { store.send(.interjection(.sendTapped)) }
                .onExitCommand { store.send(.act(.stopTapped)) }
            } else {
                // The panel may not have the keyboard until the user asks for it, so a field comes only after a click.
                Button { store.send(.interjection(.typing(true))) } label: {
                    Text(verbatim: interjection.text.isEmpty ? text("Screen Guide Interject Placeholder") : interjection.text)
                        .foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.quaternary, in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            Button(text("Screen Guide Interject Send")) { store.send(.interjection(.sendTapped)) }
                .disabled(interjection.text.allSatisfy(\.isWhitespace))
        }
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
