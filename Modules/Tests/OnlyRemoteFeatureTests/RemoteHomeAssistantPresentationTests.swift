import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

private typealias State = RemoteHomeAssistantFeature.State
private typealias Entity = RemoteHomeAssistantEntity
private typealias Status = RemoteHomeAssistantSnapshot.Status

struct RemoteHomeAssistantPageTests {
    private func sections(_ state: State) -> [RemoteHomeAssistantSection]? {
        if case let .list(sections, _) = state.page { sections } else { nil }
    }

    // MARK: What the page is

    @Test func everyReasonForAnEmptyPageIsItsOwn() {
        var state = State()
        #expect(state.page == .noMac)
        state.selectedMacID = State.testMacID
        for connection in [DashboardFeature.ConnectionState.idle, .connecting, .offline(nil), .revoked] {
            state.connectionState = connection
            #expect(state.page == .macOffline, "\(connection)")
        }
        state.connectionState = .authenticated
        #expect(state.page == .loading)
        state.isUpgradeRequired = true
        #expect(state.page == .needsUpgrade)
        #expect(State.live([], status: .notConfigured).page == .notConfigured)
        #expect(State.live([], status: .connected).page == .noneSelected)
        #expect(State.live([], status: .connecting).page == .unavailable(.connecting))
        #expect(State.live([], status: .offline).page == .unavailable(.offline))
        #expect(State.live([], status: .needsAttention).page == .unavailable(.needsAttention))
    }

    /// The connection to the Mac comes first: nothing else is known without it.
    @Test func anOfflineMacIsNotAnOfflineHomeAssistant() {
        var state = State.live(status: .offline)
        state.connectionState = .offline(nil)
        #expect(state.page == .macOffline)
    }

    @Test(arguments: [
        (RemoteHomeAssistantSnapshot.Status.connected, nil as RemoteHomeAssistantPage.Notice?),
        (.connecting, .connecting), (.offline, .offline), (.needsAttention, .needsAttention),
    ])
    func theListStaysWithANoticeWhileHomeAssistantIsGone(
        status: RemoteHomeAssistantSnapshot.Status, notice: RemoteHomeAssistantPage.Notice?
    ) {
        #expect(State.live([.lamp], status: status).page == .list(
            [.init(title: nil, isCollapsed: false, groups: [.init(title: nil, entities: [.lamp])])], notice: notice
        ))
    }

    /// Placed modules may be in the same snapshot, but are not chosen for the tab.
    @Test func theTabListsOnlyTickedDevices() {
        let placed = Entity.fixture("switch.hidden", control: .toggle, isSelected: false)
        let scope = RemoteHomeAssistantScope.all(and: [placed.id])
        #expect(sections(.live([.lamp, placed], scope: scope))?.flatMap(\.groups).flatMap(\.entities) == [.lamp])
        #expect(State.live([placed], scope: scope).page == .noneSelected)
        #expect(State.live([.lamp], scope: .entities(["light.desk_lamp"])).page == .loading)
    }

    // MARK: Areas

    @Test func entitiesAreGroupedByAreaThenDeviceInTheOrderOfTheMac() throws {
        let entities: [Entity] = [
            .fixture("light.a", section: "Office", device: "Desk"), .fixture("light.b", section: "Kitchen", device: "Hob"),
            .fixture("light.c", section: "Office", device: "Shelf"), .fixture("light.d", section: "Office", device: "Desk"),
            .fixture("light.e", section: "Kitchen"), .fixture("light.f"),
        ]
        let sections = try #require(sections(.live(entities)))
        #expect(sections.map(\.title) == ["Office", "Kitchen", nil])
        #expect(sections.map { $0.groups.map(\.title) } == [["Desk", "Shelf"], ["Hob", nil], [nil]])
        #expect(sections.map { $0.groups.map { $0.entities.map(\.id) } } == [
            [["light.a", "light.d"], ["light.c"]], [["light.b"], ["light.e"]], [["light.f"]],
        ])
    }

    @Test func aCollapsedAreaKeepsItsHeader() throws {
        var state = State.live([.fixture("light.a", section: "Office"), .fixture("light.b")])
        state.collapsedSections = ["Office"]
        #expect(sections(state)?.map(\.isCollapsed) == [true, false])
        state.collapsedSections = [nil]
        #expect(sections(state)?.map(\.isCollapsed) == [false, true])
    }

    /// Most devices have one entity; with two columns they stand side by side instead of leaving half a row empty.
    @Test func devicesWithOneEntityShareARowWithTwoColumns() throws {
        func fixture(_ id: String, _ device: String?) -> Entity { .fixture(id, section: "Office", device: device) }
        let (a, b, c) = (fixture("light.a", "A"), fixture("light.b", "B"), fixture("light.c", "C"))
        let (d1, d2, e, free) = (fixture("light.d1", "D"), fixture("light.d2", "D"), fixture("light.e", "E"), fixture("light.f", nil))
        let all = [a, b, c, d1, d2, e, free]
        let section = try #require(sections(.live(all))?.first)
        #expect(RemoteHomeAssistantListRow.rows([section], columns: 2) == [
            .area(section),
            .devices([.init(title: "A", entities: [a]), .init(title: "B", entities: [b])]),
            .device(area: "Office", title: "C"), .cards([c], isSeparated: false),
            .device(area: "Office", title: "D"), .cards([d1, d2], isSeparated: false),
            .device(area: "Office", title: "E"), .cards([e], isSeparated: false),
            .cards([free], isSeparated: true),
        ])
        let single = RemoteHomeAssistantListRow.rows([section], columns: 1)
        #expect(single.count == 1 + 5 + all.count)
        #expect(Set(single.map(\.id)).count == single.count)
    }

    // MARK: Search

    @Test(arguments: [
        ("  desk ", ["light.a", "light.c"]), ("BURO", ["light.a", "light.b"]), ("büro", ["light.a", "light.b"]),
        ("shelf", ["light.b"]), ("   ", ["light.a", "light.b", "light.c"]),
    ])
    func searchLooksAtNameDeviceAndArea(query: String, ids: [String]) {
        var state = State.live([
            .fixture("light.a", name: "Desk Lamp", section: "Büro"),
            .fixture("light.b", name: "Strip", section: "Büro", device: "Shelf"),
            .fixture("light.c", name: "Spot", section: "Hall", device: "Small Desk"),
        ])
        state.searchQuery = query
        #expect(sections(state)?.flatMap(\.groups).flatMap(\.entities).map(\.id) == ids)
    }

    @Test func aSearchOpensCollapsedAreasAndSaysWhenItFindsNothing() {
        var state = State.live([.fixture("light.a", name: "Lamp", section: "Office")])
        state.collapsedSections = ["Office"]
        state.searchQuery = "lamp"
        #expect(sections(state)?.map(\.isCollapsed) == [false])
        state.searchQuery = "xyz"
        #expect(state.page == .noMatches)
        state.searchQuery = " "
        #expect(sections(state)?.map(\.isCollapsed) == [true])
    }

    // MARK: Gallery

    @Test func theGalleryOffersTickedDevicesOfACompleteAnswer() {
        let placed = Entity.fixture("switch.hidden", control: .toggle, isSelected: false)
        let state = State.live([.lamp, placed, .plug], scope: .all(and: [placed.id]))
        #expect(state.offeredEntities == [.lamp, .plug])
        #expect(state.galleryNoticeKey == nil)
        // Also the last known ones, so that the home can be arranged meanwhile.
        #expect(State.live([.lamp], status: .offline).offeredEntities == [.lamp])
        #expect(State.live([.lamp], scope: .entities(["light.desk_lamp"])).offeredEntities.isEmpty)
        #expect(State.live([.lamp], status: .notConfigured).offeredEntities.isEmpty)
    }

    @Test func anEmptyGallerySaysWhy() {
        #expect(State.live([], status: .notConfigured).galleryNoticeKey == "Home Assistant is not set up")
        #expect(State.live([]).galleryNoticeKey
            == "Choose the devices to show here in the Home Assistant settings of OnlySwitch on your Mac.")
        #expect(State.live([], status: .offline).galleryNoticeKey == "Home Assistant is offline")
        #expect(State.live([], status: .needsAttention).galleryNoticeKey == "Home Assistant needs attention on your Mac")
        var old = State.live()
        old.snapshot = nil
        old.snapshotScope = nil
        #expect(old.galleryNoticeKey == nil)
        old.isUpgradeRequired = true
        #expect(old.galleryNoticeKey == "This Mac needs a newer OnlySwitch version to use Home Assistant.")
        old.connectionState = .offline(nil)
        #expect(old.galleryNoticeKey == "The selected Mac is offline.")
    }
}

struct RemoteHomeAssistantTileTests {
    private func tile(_ id: String, in state: State, title: String? = nil) -> RemoteHomeAssistantTile {
        state.tile(for: id, fallbackTitle: title)
    }

    @Test func aLampThatIsOn() {
        #expect(tile("light.desk_lamp", in: .live()) == .init(
            status: .ready, name: "Desk Lamp", symbol: "lightbulb", state: .key("Home Assistant State On"), noticeKey: nil,
            isOn: true, isActive: true, isDimmed: false, isEnabled: true, isSending: false, tap: .turnOff, percent: 40
        ))
    }

    @Test(arguments: [
        ("switch.coffee", RemoteHomeAssistantCommand.Action.turnOn), ("scene.movie", .run), ("button.restart", .press),
        ("sensor.temperature", nil),
    ])
    func aTapDoesWhatFitsTheEntity(id: String, tap: RemoteHomeAssistantCommand.Action?) {
        let tile = tile(id, in: .live())
        #expect(tile.status == .ready)
        #expect(tile.tap == tap)
        #expect(tile.isEnabled == (tap != nil))
        #expect(tile.percent == nil)
        #expect(tile.isActive == false)
        #expect((tile.isOn == nil) == (id != "switch.coffee"))
    }

    /// Their state is only the time of the last run.
    @Test func scenesAndButtonsHaveNoState() {
        #expect(tile("scene.movie", in: .live()).state == nil)
        #expect(tile("button.restart", in: .live()).state == nil)
        let gone = Entity.fixture("scene.movie", state: "unavailable", control: .run, canOperate: false)
        #expect(tile("scene.movie", in: .live([gone])).state == .key("Unavailable"))
    }

    @Test func anUnavailableDeviceIsDimmedAndDoesNothing() {
        let old = Entity.fixture("switch.old", name: "Old Plug", state: "unavailable", control: .toggle, canOperate: false)
        let tile = tile("switch.old", in: .live([old]))
        #expect(tile.status == .ready)
        #expect(tile.state == .key("Unavailable"))
        #expect(tile.isDimmed)
        #expect(tile.isActive == false)
        #expect(tile.isEnabled == false)
        #expect(tile.tap == nil)
    }

    @Test func withoutPlusTheTapStaysSoThatItCanAskForIt() {
        let tile = tile("switch.coffee", in: .live(isEntitled: false))
        #expect(tile.tap == .turnOn)
        #expect(tile.isEnabled)
    }

    // MARK: Connection

    @Test func everyReasonIsItsOwnStatus() {
        let id = "light.desk_lamp"
        var state = State()
        state.selectedMacID = State.testMacID
        state.connectionState = .offline(nil)
        #expect(tile(id, in: state).status == .macOffline)
        state.connectionState = .authenticated
        #expect(tile(id, in: state).status == .loading)
        state.isUpgradeRequired = true
        #expect(tile(id, in: state).status == .needsUpgrade)
        #expect(tile(id, in: .live([], status: .notConfigured)).status == .notConfigured)
        #expect(tile(id, in: .live(status: .connecting)).status == .connecting)
        #expect(tile(id, in: .live(status: .offline)).status == .offline)
        #expect(tile(id, in: .live(status: .needsAttention)).status == .needsAttention)
        #expect(tile(id, in: .live([.plug], scope: .entities([id]))).status == .missing)
    }

    @Test(arguments: [RemoteHomeAssistantSnapshot.Status.connecting, .offline, .needsAttention])
    func withoutHomeAssistantAnOldStateIsNotShownAsThePresentOne(status: RemoteHomeAssistantSnapshot.Status) {
        let state = State.live([.fixture(name: "Desk Lamp", state: "on", brightness: 40, symbol: "lightbulb.fill")], status: status)
        let tile = tile("light.desk_lamp", in: state)
        #expect(tile.name == "Desk Lamp")
        #expect(tile.symbol == "lightbulb")
        #expect(tile.state == nil)
        #expect(tile.noticeKey == RemoteHomeAssistantStrings.key(for: tile.status))
        #expect(tile.noticeKey != nil)
        #expect(tile.isActive == false)
        #expect(tile.isDimmed)
        #expect(tile.isEnabled == false)
        #expect(tile.tap == nil)
    }

    /// An answer that was not asked for the entity says nothing about it.
    @Test func aNewlyPlacedEntityIsLoadingAndNotMissing() {
        let tile = tile("switch.new", in: .live([.lamp], scope: .entities(["light.desk_lamp"])), title: "New Plug")
        #expect(tile.status == .loading)
        #expect(tile.name == "New Plug")
        #expect(tile.noticeKey == nil)
        #expect(tile.isEnabled == false)
    }

    @Test func anEntityThatIsGoneKeepsTheNameItWasPlacedWith() {
        let state = State.live([], scope: .entities(["light.desk_lamp"]))
        let placed = tile("light.desk_lamp", in: state, title: "My Lamp")
        #expect(placed.name == "My Lamp")
        #expect(placed.symbol == "lightbulb")
        #expect(placed.noticeKey == "Not found in Home Assistant")
        #expect(placed.isDimmed)
        #expect(placed.tap == nil)
        #expect(tile("light.desk_lamp", in: state).name == "Desk Lamp")
    }

    // MARK: Commands

    @Test func aFailureReplacesTheStateOfAModuleAndStandsBesideThatOfARow() {
        var state = State.live()
        state.failures = ["switch.coffee": .rejected]
        let module = tile("switch.coffee", in: state)
        #expect(module.noticeKey == "Home Assistant refused the command.")
        #expect(module.state == nil)
        #expect(module.tap == .turnOn)
        #expect(module.isDimmed == false)
        let row = state.row(for: .plug)
        #expect(row.noticeKey == "Home Assistant refused the command.")
        #expect(row.state == .key("Home Assistant State Off"))
    }

    @Test func aRunningCommandShowsProgressButNotTheWish() {
        var state = State.live()
        state.pending = [UUID(): "switch.coffee"]
        #expect(tile("switch.coffee", in: state).isSending)
        #expect(tile("switch.coffee", in: state).isOn == false)
        #expect(tile("light.desk_lamp", in: state).isSending == false)
        #expect(state.row(for: .plug).isSending)
    }

    @Test func theSliderShowsTheDraft() {
        var state = State.live()
        state.drafts = ["light.desk_lamp": .init(percent: 75, isDragging: true)]
        #expect(tile("light.desk_lamp", in: state).percent == 75)
        #expect(state.row(for: .lamp).percent == 75)
    }

    // MARK: Rows

    @Test func aRowKeepsTheLastStateWithoutRepeatingTheNoticeOfThePage() {
        let row = State.live(status: .offline).row(for: .lamp)
        #expect(row.status == .offline)
        #expect(row.state == .key("Home Assistant State On"))
        #expect(row.noticeKey == nil)
        #expect(row.isOn == true)
        #expect(row.isActive == false)
        #expect(row.isDimmed)
        #expect(row.isEnabled == false)
        #expect(row.tap == nil)
        #expect(row.percent == 40)
    }

    @Test func aRowIsTheModuleWhileEverythingWorks() {
        let state = State.live()
        for entity in Entity.home {
            #expect(state.row(for: entity) == tile(entity.id, in: state), "\(entity.id)")
        }
    }
}

struct RemoteHomeAssistantTextTests {
    private func text(_ state: String, unit: String? = nil, deviceClass: String? = nil) -> RemoteHomeAssistantText {
        .state(state, unit: unit, deviceClass: deviceClass, locale: Locale(identifier: "de_DE"), timeZone: .gmt)
    }

    @Test(arguments: [
        ("on", "Home Assistant State On"), ("off", "Home Assistant State Off"), ("unknown", "Home Assistant State Unknown"),
        ("unavailable", "Unavailable"), ("open", "Home Assistant State Open"), ("closed", "Home Assistant State Closed"),
        ("locked", "Home Assistant State Locked"), ("unlocked", "Home Assistant State Unlocked"),
        ("home", "Home Assistant State Home"), ("not_home", "Home Assistant State Away"),
    ])
    func knownWordsAreTranslated(state: String, key: String) {
        #expect(text(state) == .key(key))
        #expect(RemoteHomeAssistantStrings.key(forState: state) == key)
        // A sensor without a value has a unit, too.
        #expect(text(state, unit: "°C") == .key(key))
    }

    @Test(arguments: [
        ("21.5", "21,5 °C"), ("-3.50", "-3,50 °C"), ("1234", "1.234 °C"), ("nan", "nan °C"), ("0x1A", "0x1A °C"),
    ])
    func numbersWithAUnitUseTheLocale(value: String, expected: String) {
        #expect(text(value, unit: "°C") == .verbatim(expected))
    }

    @Test(arguments: ["0012", "heat_cool", "21.5", "On", ""])
    func anythingElseStaysAsSent(value: String) {
        #expect(text(value) == .verbatim(value))
    }

    @Test(arguments: ["2027-01-02T13:45:00+00:00", "2027-01-02T13:45:00.123456+00:00"])
    func timestampsAreShownAsDates(value: String) {
        let shown = text(value, deviceClass: "timestamp").localized
        #expect(shown != value)
        #expect(shown.contains("13:45"))
        #expect(shown.contains("2027"))
        #expect(text(value) == .verbatim(value))
        #expect(text("soon", deviceClass: "timestamp") == .verbatim("soon"))
    }

    @Test(arguments: [
        ("light.desk_lamp", "Desk Lamp", "lightbulb"), ("switch.coffee", "Coffee", "power"),
        ("input_boolean.guests", "Guests", "power"), ("fan.attic", "Attic", "fan"), ("scene.movie", "Movie", "theatermasks"),
        ("script.good_night", "Good Night", "scroll"), ("button.restart", "Restart", "button.programmable"),
        ("lock.front_door", "Front Door", "lock"), ("sensor.power_2", "Power 2", "sensor"),
        ("binary_sensor.window", "Window", "sensor"), ("vacuum.robot", "Robot", "circle.grid.2x2"),
    ])
    func anEntityIDGivesANameAndASymbol(id: String, name: String, symbol: String) {
        #expect(RemoteHomeAssistantEntityID.readableName(of: id) == name)
        #expect(RemoteHomeAssistantEntityID.symbol(of: id) == symbol)
    }
}
