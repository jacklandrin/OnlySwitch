import ComposableArchitecture
import SwiftUI

/// Offers, shows and ends a lesson. Instructions are the model's words, shown as plain text and labelled as such.
struct ScreenGuideTeachView: View {
    let store: StoreOf<ScreenGuideTeachFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.stage {
            case .offered: offer
            case .looking:
                HStack {
                    ProgressView().controlSize(.small)
                    Text(text("Screen Guide Teach Looking"))
                }
            case let .showing(step):
                description(of: step)
                caption("Screen Guide Teach Watching")
            case let .paused(pause):
                if let step = store.step { description(of: step) }
                Label(text(pause.messageKey), systemImage: "pause.circle").fixedSize(horizontal: false, vertical: true)
            case let .finished(end): report(end)
            }
            if store.isRunning {
                Divider()
                HStack {
                    Button(text("Screen Guide Act Stop"), role: .destructive) { store.send(.stopTapped) }
                    Spacer()
                    Button(text("Screen Guide Teach Next")) { store.send(.nextTapped(store.generation)) }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.stage == .looking)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    @ViewBuilder private var offer: some View {
        Text(text("Screen Guide Teach Offer")).font(.subheadline.bold())
        Text(verbatim: store.goal).lineLimit(4).fixedSize(horizontal: false, vertical: true)
        caption("Screen Guide Teach Offer Note")
        HStack {
            Button(text("Screen Guide Plan Decline")) { store.send(.declineTapped) }
            // Not the default button: Return may still be on its way from the question.
            Button(text("Screen Guide Act Start")) { store.send(.startTapped) }
                .buttonStyle(.borderedProminent).focusable(false).disabled(!store.isArmed)
        }
    }

    @ViewBuilder private func description(of step: ScreenGuideTeachStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: ScreenGuideTeachReport.title(of: store.state))
                Spacer()
                // Shows which app the last picture was of.
                Text(verbatim: ScreenGuideVisibleText.line(step.appName)).lineLimit(1)
            }
            .font(.caption).foregroundStyle(.secondary)
            if store.repeats > 1 { Text(text("Screen Guide Teach Not Done")).font(.caption.bold()) }
            Text(verbatim: step.instruction).lineLimit(8).fixedSize(horizontal: false, vertical: true)
            if step.needsCaution {
                Label(text("Screen Guide Teach Caution"), systemImage: "exclamationmark.triangle").font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func report(_ end: ScreenGuideTeachEnd) -> some View {
        Text(text(end.messageKey)).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
        if let words = end.modelText {
            Text(verbatim: String(format: text("Screen Guide Act Model Says %@"), words))
                .font(.caption).italic().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func caption(_ key: String) -> some View {
        Text(text(key)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
