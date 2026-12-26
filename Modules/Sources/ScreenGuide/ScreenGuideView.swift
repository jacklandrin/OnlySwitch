import ComposableArchitecture
import SwiftUI

/// The question panel and answer bubble. Model text is always plain: no Markdown and no links.
public struct ScreenGuideView: View {
    public static let width: CGFloat = 360

    @Bindable var store: StoreOf<ScreenGuideFeature>
    let onChooseModel: @MainActor () -> Void
    let onOpenProviders: @MainActor () -> Void
    let onSizeChange: @MainActor (CGSize) -> Void
    @FocusState private var isQuestionFocused: Bool

    public init(
        store: StoreOf<ScreenGuideFeature>,
        onChooseModel: @escaping @MainActor () -> Void,
        onOpenProviders: @escaping @MainActor () -> Void,
        onSizeChange: @escaping @MainActor (CGSize) -> Void
    ) {
        self.store = store
        self.onChooseModel = onChooseModel
        self.onOpenProviders = onOpenProviders
        self.onSizeChange = onSizeChange
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(text("Screen Guide"), systemImage: "questionmark.bubble").font(.headline)
                Spacer()
                Button { store.send(.dismissTapped) } label: {
                    Label(text("Screen Guide Close"), systemImage: "xmark").labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
            }
            content
            ScreenGuideOpenView(store: store)
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(ScreenGuideSurface())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSizeChange($0) }
    }

    /// One place for an answer in every state, so its scroll position survives the end of the reply.
    @ViewBuilder private var content: some View {
        if let answer = store.phase.answer { conversation(answer) } else { status }
    }

    @ViewBuilder private func conversation(_ answer: String) -> some View {
        // During and after a run or a lesson, that is what matters.
        // A command without a model may have nothing to say but its app part.
        if !answer.isEmpty, [nil, .offered].contains(store.act?.stage), [nil, .offered].contains(store.teach?.stage) {
            ViewThatFits(in: .vertical) {
                answerText(answer)
                ScrollView { answerText(answer) }
            }
            .frame(maxHeight: 280)
        }
        switch store.phase {
        case .answering:
            HStack {
                ProgressView().controlSize(.small)
                Text(text("Screen Guide Answering")).foregroundStyle(.secondary)
                Spacer()
                Button(text("Screen Guide Act Stop")) { store.send(.stopAnswerTapped) }
            }
        case let .incomplete(_, failure):
            Label(text("Screen Guide Answer Incomplete"), systemImage: "exclamationmark.triangle").font(.subheadline.bold())
            if let failure { message(failure.messageKey) }
            HStack {
                Button(text("Screen Guide Retry")) { store.send(.retryTapped) }
                askAgain
                newConversation
            }
        default:
            if let plan = store.plan { ScreenGuidePlanView(plan: plan) { store.send(.plan($0)) } }
            if let act = store.scope(state: \.act, action: \.act) { ScreenGuideActView(store: act) }
            if store.interjection != nil { ScreenGuideInterjectionView(store: store) }
            if let teach = store.scope(state: \.teach, action: \.teach) { ScreenGuideTeachView(store: teach) }
            if let app = store.scope(state: \.app, action: \.app) { ScreenGuideAppView(store: app) }
            if let memory = store.scope(state: \.memory, action: \.memory) { ScreenGuideMemoryView(store: memory) }
            if let delegate = store.scope(state: \.delegate, action: \.delegate) { ScreenGuideDelegateView(store: delegate) }
            if store.act?.isRunning != true, store.teach?.isRunning != true {
                HStack {
                    askAgain
                    newConversation
                }
                .disabled(store.isBusy)
            }
        }
    }

    private var askAgain: some View {
        Button(text("Screen Guide Ask Again")) { store.send(.askAgainTapped) }
    }

    /// Shown while earlier questions and answers would be sent along.
    @ViewBuilder private var newConversation: some View {
        if !store.turns.isEmpty {
            Spacer()
            Button(text("Screen Guide New Conversation")) { store.send(.newConversationTapped) }
        }
    }

    @ViewBuilder private var status: some View {
        switch store.phase {
        case .needsModel:
            message("Screen Guide No Model")
            Button(text("Screen Guide Choose Model"), action: onChooseModel).buttonStyle(.borderedProminent)
        case let .needsConsent(destination):
            Text(text("Screen Guide Consent Title")).font(.subheadline.bold())
            Text(verbatim: String(format: text("Screen Guide Consent Message %@"), destination.displayName))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(text("Cancel")) { store.send(.dismissTapped) }
                Button(text("Screen Guide Consent Accept")) { store.send(.consentAccepted) }
                    .buttonStyle(.borderedProminent)
            }
        case .needsScreenRecording:
            message("Screen Guide Recording Message")
            Button(text("Screen Guide Recording Allow")) { store.send(.allowRecordingTapped) }
                .buttonStyle(.borderedProminent)
            HStack {
                Button(text("Open System Settings")) { store.send(.openRecordingSettingsTapped) }
                Button(text("Screen Guide Retry")) { store.send(.retryTapped) }
            }
        case .needsMicrophone, .speechUnsupported, .needsSpeechDownload, .downloadingSpeech, .listening, .transcribing, .voiceFailed:
            ScreenGuideVoiceView(store: store)
        case .asking:
            question
        case .thinking:
            HStack {
                ProgressView().controlSize(.small)
                Text(text("Screen Guide Thinking"))
                Spacer()
                Button(text("Cancel")) { store.send(.dismissTapped) }
            }
        case let .failed(failure):
            Label(text(failure.messageKey), systemImage: "exclamationmark.triangle")
            HStack {
                Button(text("Screen Guide Retry")) { store.send(.retryTapped) }
                if failure == .missingCredentials {
                    Button(text("Model Providers"), action: onOpenProviders)
                } else if [.noModel, .visionUnsupported, .usageLimitReached].contains(failure) {
                    Button(text("Screen Guide Choose Model"), action: onChooseModel)
                }
            }
        case .answering, .answered, .incomplete, .instant:
            EmptyView()
        }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let last = store.turns.last {
                ViewThatFits(in: .vertical) {
                    answerText(last.answer)
                    ScrollView { answerText(last.answer) }
                }
                .frame(maxHeight: 140)
                .foregroundStyle(.secondary)
                HStack {
                    Text(text("Screen Guide Follow Up")).font(.caption).foregroundStyle(.secondary)
                    newConversation
                }
            }
            TextField(text("Screen Guide Placeholder"), text: $store.question, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .focused($isQuestionFocused)
                .onSubmit { store.send(.submitTapped) }
                .onAppear { isQuestionFocused = true }
            HStack {
                Picker(text("Screen Guide Capture"), selection: $store.captureScope) {
                    Text(text("Screen Guide Window")).tag(ScreenGuideScope.window)
                    Text(text("Screen Guide Display")).tag(ScreenGuideScope.display)
                }
                .labelsHidden()
                .fixedSize()
                .disabled(store.context?.windowID == nil)
                Spacer()
                Button(text("Screen Guide Send")) { store.send(.submitTapped) }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.question.allSatisfy(\.isWhitespace))
            }
        }
    }

    private func answerText(_ answer: String) -> some View {
        Text(verbatim: answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func message(_ key: String) -> some View {
        Text(text(key)).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}

private struct ScreenGuideSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 20))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 20))
        }
    }
}
