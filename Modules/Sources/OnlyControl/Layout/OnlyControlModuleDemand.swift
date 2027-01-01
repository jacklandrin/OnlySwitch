/// Which background work the visible Controls page needs. Pure; derived from window/page/edit state.
public struct OnlyControlModuleDemand: Equatable, Sendable {
    public var systemStatus = false
    public var soundMixer = false
    public var brightness = false
    public var menuBarSpacing = false
    /// The connection to Home Assistant. The only demand that edit mode keeps, and starts even without a placed
    /// module, because the gallery lists the entities.
    public var homeAssistant = false
    public var agents: Set<OnlyControlAgent> = []
    public var mediaSources: Set<OnlyControlMediaSource> = []

    public static let none = Self()

    public init() {}

    public init(kinds: [OnlyControlModuleKind]) {
        for kind in kinds {
            switch kind {
            case .systemStatus: systemStatus = true
            case .soundMixer: soundMixer = true
            case .brightness: brightness = true
            case .menuBarSpacing: menuBarSpacing = true
            case let .agentUsage(agent): agents.insert(agent)
            case let .mediaPlayer(source): mediaSources.insert(source)
            case .control: break
            case .homeAssistant: homeAssistant = true
            }
        }
    }

    /// Edit mode turns the demand off so the gallery stays still, except for Home Assistant: the gallery lists
    /// its entities.
    public static func current(
        isWindowVisible: Bool,
        isControlsPageSelected: Bool,
        isEditing: Bool,
        modules: [OnlyControlResolvedModule]
    ) -> Self {
        guard isWindowVisible, isControlsPageSelected else { return .none }
        guard !isEditing else {
            var demand = Self.none
            demand.homeAssistant = true
            return demand
        }
        return Self(kinds: modules.map(\.kind))
    }
}
