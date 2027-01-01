import Testing
@testable import OnlyControl

struct OnlyControlModuleDemandTests {
    private static func module(_ kind: OnlyControlModuleKind) -> OnlyControlResolvedModule {
        OnlyControlResolvedModule(id: kind.persistentID, kind: kind, size: kind.defaultSize,
                                  entry: .init(kind: kind, title: "", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0))
    }

    /// What edit mode needs: the gallery lists the entities of Home Assistant.
    private static var galleryOnly: OnlyControlModuleDemand {
        var demand = OnlyControlModuleDemand.none
        demand.homeAssistant = true
        return demand
    }

    @Test func demandReflectsModuleKinds() {
        let demand = OnlyControlModuleDemand(kinds: [.systemStatus(.cpu), .soundMixer(.app(bundleID: "a")), .agentUsage(.codex),
                                                     .mediaPlayer(.spotify), .mediaPlayer(.radio), .control(.init(unit: .builtIn, id: "1"))])
        #expect(demand.systemStatus)
        #expect(demand.soundMixer)
        #expect(!demand.brightness)
        #expect(demand.menuBarSpacing == false)
        #expect(demand.agents == [.codex])
        #expect(demand.mediaSources == [.spotify, .radio])
    }

    @Test func controlsAloneCreateNoDemand() {
        let demand = OnlyControlModuleDemand(kinds: [.control(.init(unit: .builtIn, id: "1")), .control(.init(unit: .shortcut, id: "S"))])
        #expect(demand == .none)
    }

    @Test func noneIsTheEmptyDemand() {
        #expect(OnlyControlModuleDemand.none == OnlyControlModuleDemand())
        #expect(OnlyControlModuleDemand(kinds: []) == .none)
    }

    @Test func repeatedKindsCollapse() {
        let demand = OnlyControlModuleDemand(kinds: [.systemStatus(.cpu), .systemStatus(.disk), .agentUsage(.claude), .agentUsage(.claude),
                                                     .agentUsage(.codex), .brightness, .soundMixer(.system)])
        #expect(demand.systemStatus)
        #expect(demand.brightness)
        #expect(demand.soundMixer)
        #expect(demand.agents == [.claude, .codex])
        #expect(demand.mediaSources.isEmpty)
    }

    @Test func menuBarSpacingCreatesOnlyItsOwnDemand() {
        var expected = OnlyControlModuleDemand()
        expected.menuBarSpacing = true
        #expect(OnlyControlModuleDemand(kinds: [.menuBarSpacing]) == expected)
    }

    @Test func noDemandWhenHiddenOtherPageOrEditing() {
        let modules = [Self.module(.brightness)]
        #expect(OnlyControlModuleDemand.current(isWindowVisible: false, isControlsPageSelected: true, isEditing: false, modules: modules) == .none)
        #expect(OnlyControlModuleDemand.current(isWindowVisible: true, isControlsPageSelected: false, isEditing: false, modules: modules) == .none)
        #expect(OnlyControlModuleDemand.current(isWindowVisible: true, isControlsPageSelected: true, isEditing: true, modules: modules) == Self.galleryOnly)
        #expect(OnlyControlModuleDemand.current(isWindowVisible: true, isControlsPageSelected: true, isEditing: false, modules: modules).brightness)
    }

    @Test(arguments: [
        (false, false, false), (false, false, true), (false, true, false), (false, true, true),
        (true, false, false), (true, false, true), (true, true, true),
    ])
    func everyInactiveCombinationHasNoDemand(isWindowVisible: Bool, isControlsPageSelected: Bool, isEditing: Bool) {
        let modules = [Self.module(.systemStatus(.cpu)), Self.module(.mediaPlayer(.radio)), Self.module(.soundMixer(.system))]
        #expect(OnlyControlModuleDemand.current(isWindowVisible: isWindowVisible, isControlsPageSelected: isControlsPageSelected,
                                                isEditing: isEditing, modules: modules)
            == (isWindowVisible && isControlsPageSelected ? Self.galleryOnly : .none))
    }

    @Test func activeDemandMatchesTheDisplayedModules() {
        let modules = [Self.module(.systemStatus(.cpu)), Self.module(.mediaPlayer(.radio)), Self.module(.agentUsage(.claude))]
        let demand = OnlyControlModuleDemand.current(isWindowVisible: true, isControlsPageSelected: true, isEditing: false, modules: modules)
        #expect(demand == OnlyControlModuleDemand(kinds: modules.map(\.kind)))
    }

    // MARK: Home Assistant

    @Test func anEntityCreatesOnlyItsOwnDemand() {
        #expect(OnlyControlModuleDemand(kinds: [.homeAssistant(entityID: "light.desk_lamp")]) == Self.galleryOnly)
    }

    @Test(arguments: [false, true], [false, true])
    func homeAssistantIsNeededForAModuleOrTheGallery(isEditing: Bool, isPlaced: Bool) {
        let modules = isPlaced ? [Self.module(.homeAssistant(entityID: "switch.pump"))] : []
        func demand(isWindowVisible: Bool = true, isControlsPageSelected: Bool = true) -> OnlyControlModuleDemand {
            .current(isWindowVisible: isWindowVisible, isControlsPageSelected: isControlsPageSelected,
                     isEditing: isEditing, modules: modules)
        }
        #expect(demand().homeAssistant == (isEditing || isPlaced))
        #expect(demand(isWindowVisible: false) == .none)
        #expect(demand(isControlsPageSelected: false) == .none)
    }
}
