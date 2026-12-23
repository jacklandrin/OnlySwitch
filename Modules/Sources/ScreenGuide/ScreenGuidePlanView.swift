import SwiftUI

/// The app's own description of the changes, kept apart from the model's words above it.
struct ScreenGuidePlanView: View {
    let plan: ScreenGuideActionPlan
    let send: @MainActor (ScreenGuideFeature.PlanAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text(plan.stage == .proposed ? "Screen Guide Plan Title" : "Screen Guide Plan Results"))
                .font(.subheadline.bold())
            ForEach(plan.items) { row($0) }
            if plan.stage == .proposed {
                HStack {
                    Button(text("Screen Guide Plan Decline")) { send(.declineTapped) }
                    // Deliberately not the default button: Return may still be on its way from the question.
                    Button(text("Screen Guide Plan Confirm")) { send(.confirmTapped) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!plan.isArmed)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    private func row(_ item: ScreenGuideActionPlan.Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: item.action.title)
                Spacer()
                Text(text(item.action.isOn ? "Screen Guide Plan On" : "Screen Guide Plan Off")).bold()
            }
            if let outcome = item.outcome {
                Label(text(outcome.messageKey), systemImage: outcome.isSuccess ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
            } else if plan.stage == .running {
                ProgressView().controlSize(.mini)
            } else if let warning = item.action.warningKey {
                Label(text(warning), systemImage: "exclamationmark.triangle").font(.caption)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}

private extension ScreenGuideActionOutcome {
    var isSuccess: Bool { self == .changed || self == .alreadySet }
}
