import ComposableArchitecture
import SwiftUI

/// Always visible while the microphone may open, with the way to end it. Also says why it did not start or has ended.
struct ScreenGuideOpenView: View {
    let store: StoreOf<ScreenGuideFeature>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let open = store.open {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label {
                        Text(text(open.stage == .idle ? "Screen Guide Open Listening Paused" : "Screen Guide Open Listening On"))
                    } icon: {
                        Image(systemName: open.failure != nil ? "mic.slash" : open.isRecording ? "mic.fill" : "mic")
                            .foregroundStyle(open.isRecording ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                            .symbolEffect(.pulse, isActive: open.isRecording && !reduceMotion)
                            .accessibilityHidden(true)
                    }
                    Spacer()
                    Button(text("Screen Guide Open Listening End")) { store.send(.open(.endTapped)) }
                        .accessibilityHint(Text(text("Screen Guide Open Listening")))
                }
                if let failure = open.failure {
                    note(text(failure.messageKey))
                } else if !open.transcript.isEmpty {
                    Text(verbatim: open.transcript).lineLimit(3).truncationMode(.head)
                } else if open.needsHand {
                    note(text("Screen Guide Open Listening By Hand"))
                }
            }
            .font(.callout)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(text("Screen Guide Open Listening")))
        } else if let notice = store.openNotice {
            note(text(notice.messageKey))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
