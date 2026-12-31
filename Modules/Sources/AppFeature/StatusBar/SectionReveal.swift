import ComposableArchitecture

/// What a control that belongs to one section does with the list host when it is used.
enum SectionRevealAction: Equatable {
    case none
    case hide
    case reveal

    static func resolve(
        _ section: SectionBar.Section,
        tabVisible: Bool,
        hostShown: Bool,
        selectedSection: SectionBar.Section
    ) -> Self {
        guard tabVisible else { return .none }
        return hostShown && selectedSection == section ? .hide : .reveal
    }
}

/// Carries a request to select a section to the list host, which may not exist yet when it is asked for.
@Reducer
struct SectionRevealFeature {
    enum Host: Equatable, Sendable {
        case popover
        case onlyControl
    }

    struct Request: Equatable, Sendable {
        var section: SectionBar.Section
        var host: Host
    }

    @ObservableState
    struct State: Equatable, Sendable {
        var pending: Request?
    }

    enum Action: Equatable, Sendable {
        case request(SectionBar.Section, in: Host)
        case consumed(Host)
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .request(section, host):
                state.pending = Request(section: section, host: host)
            case let .consumed(host):
                if state.pending?.host == host { state.pending = nil }
            }
            return .none
        }
    }
}
