import AppKit
import ComposableArchitecture
import SwiftUI

/// Asks which app is meant or whether to quit it, and reports the result. Names come from the Mac, never from the model.
struct ScreenGuideAppView: View {
    let store: StoreOf<ScreenGuideAppFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.stage {
            case .matched: ProgressView().controlSize(.small)
            case let .choosing(apps): choice(apps)
            case let .confirming(app): confirmation(app)
            case let .running(app):
                HStack {
                    ProgressView().controlSize(.small)
                    words(ScreenGuideAppReport.text(store.operation.progressKey, app.title))
                }
            case let .finished(result):
                Label {
                    words(ScreenGuideAppReport.text(result))
                } icon: {
                    Image(systemName: result.isSuccess ? "checkmark.circle" : "exclamationmark.triangle")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    @ViewBuilder private func choice(_ apps: [ScreenGuideApp]) -> some View {
        Text(text("Screen Guide App Choose")).font(.subheadline.bold())
        ForEach(apps) { app in
            Button { store.send(.chooseTapped(app.id)) } label: { label(app).frame(maxWidth: .infinity, alignment: .leading) }
                .disabled(!store.isArmed)
        }
        decline
    }

    @ViewBuilder private func confirmation(_ app: ScreenGuideApp) -> some View {
        HStack {
            icon(app)
            words(ScreenGuideAppReport.text("Screen Guide App Quit %@", app.title)).font(.subheadline.bold())
        }
        Text(text("Screen Guide App Quit Note")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
            decline
            // Deliberately not the default button: Return may still be on its way from the question.
            Button(text("Screen Guide App Quit Confirm")) { store.send(.confirmTapped) }
                .buttonStyle(.borderedProminent)
                .disabled(!store.isArmed)
        }
    }

    private var decline: some View { Button(text("Screen Guide Plan Decline")) { store.send(.declineTapped) } }

    private func label(_ app: ScreenGuideApp) -> some View {
        HStack {
            icon(app)
            Text(verbatim: ScreenGuideAppReport.name(app.title)).lineLimit(1)
        }
    }

    private func icon(_ app: ScreenGuideApp) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
    }

    private func words(_ words: String) -> some View { Text(verbatim: words).fixedSize(horizontal: false, vertical: true) }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}

private extension ScreenGuideAppResult {
    var isSuccess: Bool { outcome == .opened || outcome == .didQuit }
}
