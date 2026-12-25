import ComposableArchitecture
import SwiftUI

/// Offers, confirms and reports a run. What will happen is described by the app from live data; the model's words are
/// labelled as such.
struct ScreenGuideActView: View {
    let store: StoreOf<ScreenGuideActFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.stage {
            case .offered: offer
            case .looking: progress(store.isModelBusy ? "Screen Guide Act Model Busy" : "Screen Guide Act Looking")
            case let .confirming(step, warnings): confirmation(step, warnings)
            case let .previewing(step): preview(step)
            case let .handingOver(step, reason): handOver(step, reason)
            case let .performing(step):
                description(of: step)
                progress(store.isStopping ? "Screen Guide Act Stopping" : "Screen Guide Act Performing")
            case let .finished(end): report(end)
            }
            if store.isRunning {
                Divider()
                HStack {
                    Text(text("Screen Guide Act Stop Hint")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(text("Screen Guide Act Stop"), role: .destructive) { store.send(.stopTapped) }
                        .disabled(store.isStopping)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    @ViewBuilder private var offer: some View {
        // A run may begin where there is no app to name, by opening one.
        Text(verbatim: store.hasApp ? String(format: text("Screen Guide Act Offer %@"), store.context.appName) : text("Screen Guide Act Offer Any"))
            .font(.subheadline.bold())
        if store.messages.count > 1 { messages } else { Text(verbatim: store.goal).lineLimit(4).fixedSize(horizontal: false, vertical: true) }
        caption(ScreenGuideActReport.offerNoteKey(for: store.state))
        HStack {
            Button(text("Screen Guide Plan Decline")) { store.send(.declineTapped) }
            confirmButton("Screen Guide Act Start") { store.send(.startTapped) }
        }
    }

    @ViewBuilder private func confirmation(_ step: ScreenGuideStep, _ warnings: [ScreenGuideActWarning]) -> some View {
        description(of: step)
        ForEach(warnings, id: \.self) { warning in
            Label(text(warning.messageKey), systemImage: "exclamationmark.triangle").font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        modelReason
        confirmButton("Screen Guide Plan Confirm") { store.send(.confirmTapped(step.id)) }
    }

    /// Runs by itself, so there is nothing to click but Stop.
    @ViewBuilder private func preview(_ step: ScreenGuideStep) -> some View {
        description(of: step)
        modelReason
        Label(text("Screen Guide Act Preview"), systemImage: "timer").font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private func handOver(_ step: ScreenGuideStep, _ reason: ScreenGuideHandOver) -> some View {
        Label(text("Screen Guide Act Yourself"), systemImage: "hand.point.up.left").font(.subheadline.bold())
        description(of: step)
        Text(text(reason.messageKey)).fixedSize(horizontal: false, vertical: true)
        modelReason
        confirmButton("Screen Guide Act Continue") { store.send(.continueTapped(step.id)) }
    }

    @ViewBuilder private func report(_ end: ScreenGuideActEnd) -> some View {
        Text(text(end.messageKey)).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
        if let words = end.modelText { modelWords(words) }
        if store.messages.count > 1 { messages }
        ForEach(store.records) { record in
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(text(record.step.operation.titleKey)): \(ScreenGuideActReport.target(of: record.step))").lineLimit(1)
                Spacer()
                Text(text(record.messageKey)).foregroundStyle(.secondary)
            }
            .font(.caption)
            .accessibilityElement(children: .combine)
        }
    }

    /// What the user asked for, in the order it was said.
    private var messages: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text("Screen Guide Act Messages")).font(.caption.bold())
            ForEach(store.messages.indices, id: \.self) { index in
                Text(verbatim: "\(index + 1). \(ScreenGuideVisibleText.line(store.messages[index]))").font(.caption).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Everything here comes from the app and from Accessibility, never from the model, except the text to be typed.
    @ViewBuilder private func description(of step: ScreenGuideStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text(step.operation.titleKey)).font(.subheadline.bold())
            // A limit, so a very long name cannot push the buttons off the screen.
            Text(verbatim: ScreenGuideActReport.target(of: step)).lineLimit(8).fixedSize(horizontal: false, vertical: true)
            // Opening or quitting an app is not done in the one in front.
            Text(verbatim: [step.operation.isAppStep ? "" : store.context.appName, ScreenGuideVisibleText.line(step.facts.roleDescription), step.facts.link?.host() ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            if let typed = step.shownText {
                typedText(typed)
                // Tells that there is more to scroll to, or spaces that cannot be seen.
                Text(verbatim: String(format: text("Screen Guide Act Characters %d"), typed.count)).font(.caption).foregroundStyle(.secondary)
                if let replaced = ScreenGuideActReport.replaced(by: step) { Text(verbatim: replaced).font(.caption).lineLimit(4) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func typedText(_ typed: String) -> some View {
        let shown = Text(verbatim: typed.isEmpty ? text("Screen Guide Act Empty Text") : ScreenGuideVisibleText.text(typed))
            .font(.body.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
        return ViewThatFits(in: .vertical) {
            shown.fixedSize(horizontal: false, vertical: true)
            ScrollView { shown }
        }
        .frame(maxHeight: 160)
        .padding(6)
        .background(.quaternary, in: .rect(cornerRadius: 6))
    }

    @ViewBuilder private var modelReason: some View {
        if !store.reason.isEmpty { modelWords(store.reason) }
    }

    private func modelWords(_ words: String) -> some View {
        Text(verbatim: String(format: text("Screen Guide Act Model Says %@"), words))
            .font(.caption).italic().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// Never the default button and never reachable with the keyboard, so Return and Space cannot confirm.
    private func confirmButton(_ key: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(text(key), action: action).buttonStyle(.borderedProminent).focusable(false).disabled(!store.isArmed)
    }

    private func progress(_ key: String) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(text(key))
        }
    }

    private func caption(_ key: String) -> some View {
        Text(text(key)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
