# OnlyRemote Customize Page Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Customize page to OnlyRemote, similar to OnlyControl's new main page. Users can place switches, buttons and sliders from the other tabs on a per-Mac grid. Users without a subscription can place Plus sliders, but operating one opens the paywall. The plan also bumps OnlyRemote to 1.10.0.

**Architecture:**
- **Customize owns only the arrangement.** A new `RemoteCustomizeFeature` (TCA) holds a per-Mac `MacCustomizeLayout`, saved through `RemotePersistenceClient` as `customize-layout.json`.
- **The source tabs keep the behavior.**
  - Operating a module emits `.delegate(.operate(RemoteCustomizeOperation))`.
  - The root maps that to the owning tab's existing action: `.dashboard(.tileTapped)`, `.soundMixer(.volumeChanged/…)` or `.brightness(.levelChanged/…)`.
  - Those tabs' existing send paths, debounce, destructive confirmation and `needsPlus → .delegate(.plusRequired) → presentPaywall` gate therefore apply unchanged.
- **Streaming and subscriptions follow demand.**
  - Sound Mixer and Brightness stream while Customize is selected and holds their sliders, or while the gallery is open.
  - The control IDs placed on Customize are unioned into the Controls subscription.

**Tech Stack:**
- Swift 6 and SwiftUI on iOS 18 or later, iPhone and iPad.
- A custom `Layout`. Liquid Glass (`glassEffect`, `GlassEffectContainer`) on iOS 26, with material fallbacks.
- TCA and swift-dependencies, tested with Swift Testing `TestStore`.
- The existing pure-SwiftUI `Reorderable` package target for drag-reordering.
- OSLog `Logger`.

## Global Constraints

- The user-facing request (translated): "Build a Customize page for OnlyRemote, similar to OnlyControl's new main interface: users can freely place switches, buttons, or sliders from other tabs. Note: non-subscribed users can still place controls that come from subscription-required tabs, but when they operate them a paywall must pop up. Also bump OnlyRemote's version to 1.10.0."
- Customize is a **new** tab, `RemoteAppPage.customize`. It is the **first** case of the enum, so it is the first tab in the bar.
  - The existing Controls tab stays.
  - Customize can be hidden in Settings → Tabs through `RemoteTabConfiguration.showsCustomize` (UserDefaults key `tabs.showsCustomize`, missing means visible). It is **not** `requiresPlus`.
- The app launches on the first visible page, which is Customize unless it is hidden.
  - A Mac with no saved Customize layout is seeded once from that Mac's Controls tab selection and order (`MacDashboardLayout`), so existing users do not land on an empty page.
- Free vs Plus:
  - Control tiles (switches, Shortcuts, Evolutions, players) are free.
  - System volume and app volume sliders need Plus as `RemotePlusFeature.soundMixer`. Brightness sliders need Plus as `RemotePlusFeature.brightness`.
  - Adding, removing, moving or resizing any module never needs Plus.
  - Operating a Plus module without the entitlement opens the paywall with the matching feature. It sends nothing to the Mac.
- Version: change **only** `MARKETING_VERSION` of the `OnlySwitchRemote` target in `OnlySwitch.xcodeproj/project.xcproj` (line 461) from `1.9.0` to `1.10.0`. Do **not** change `CURRENT_PROJECT_VERSION` or any other target.
- Platform: `OnlyRemoteFeature` is iOS-only (iOS 18 minimum, iPhone and iPad).
  - Liquid Glass only behind `if #available(iOS 26, *)`, with `.thinMaterial` as the fallback.
  - `accessibilityReduceTransparency` uses an opaque surface. Every view must work in light and dark mode.
- All code goes in `Modules/Sources/OnlyRemoteFeature`; Xcode targets stay thin. Run `Scripts/check-thin-targets.sh` at the end.
- No Swift source file may exceed 500 lines (test files are exempt). `App/RemoteAppFeature.swift` is 430 lines. Add at most ~10 lines there; all new root logic goes in `App/RemoteAppFeature+Customize.swift`.
- Business logic stays out of SwiftUI views.
  - Layout editing, seeding, unreadable-data policy, catalog building, packing, slider status and demand belong to pure types and reducers.
  - Views render state and send actions.
- Swift 6 concurrency: new models are `Sendable`, and dependency closures are `@Sendable`.
- Logging: use OSLog `Logger` only (no `print`/`debugPrint`/`dump`/`NSLog`).
  - Use a file-private `Logger(subsystem: "jacklandrin.OnlySwitchRemote", category: "Customize")`, because `OnlyRemoteFeature` does not depend on `Extensions`.
  - Never log app bundle IDs or titles at public privacy.
- Persistence must never lose data. A Customize layout that cannot be loaded (decode or IO error), or whose `version` is newer than this build, is never overwritten automatically. The page shows an in-memory empty layout and a "Reset Layout" button, and that explicit tap is the only write.
  - Entries whose source is missing (control not in the catalog, app not running, display disconnected) are kept and rendered as placeholders.
  - Unknown kinds from newer builds are kept in storage and not rendered.
- Persisted identifiers (`MacCustomizeLayout.Entry.id`, `RemoteCustomizeModuleSize` raw values, file name `customize-layout.json`, key `tabs.showsCustomize`) are a persistence contract and must never be renamed.
- Localization: every new user-facing string is added by hand to `OnlySwitchRemote/Localizable.xcstrings` with `"extractionState" : "manual"`. Each gets a `translated` value in all 20 languages: cs, de, en, es, fil, fr, hr, it, ja, ko, nl, pl, pt-BR, ru, sk, so, tr, uk, zh-Hans, zh-Hant.
  - Never run "Remove stale strings".
  - `RemoteCustomizeLocalizationTests` (Task 9) enforces this.
- Accessibility:
  - Every module has an accessibility label.
  - Sliders keep `RemoteMixerSlider`'s adjustable action.
  - In edit mode, each module offers the actions "Remove", "Move Earlier", "Move Later" and one per allowed size.
  - Reduce Motion disables the edit wiggle and uses a short cross-fade for layout changes.
  - Edit-mode hit targets are at least 44×44 pt.
- Do not evaluate against App Store constraints.
- Do not add a Settings page; `SettingsItem.newItems` is a macOS concept and is not touched.
- TDD: in every task with tests, write the tests first, run them and see them fail, then implement.
  - The tests were written up front (workflow phase 5) and are already in `Modules/Tests/OnlyRemoteFeatureTests/`. Each task's "Write the failing tests" step is therefore done: those files are the source of truth and contain more cases than the sketches below. Do not weaken them; implement until they pass.
  - Every `@DependencyClient` endpoint (`remotePersistence`, `remoteConnection`) reports an "Unimplemented" issue when a test calls it without an override, even if the property has a default value. Tests must override every endpoint the code path reaches.
- Build and test through Xcode, because `swift test` in `Modules/` cannot resolve the package graph (ARCHITECTURE.md).
  - Test command template (two "iPhone 17 Pro" simulators exist, iOS 26.1 and 26.5, so pin the OS):
    `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/<SuiteStruct>`
  - If that destination is unavailable, run `xcrun simctl list devices available` and pick any iOS 26.x iPhone.
  - New test files in `Modules/Tests/OnlyRemoteFeatureTests/` are picked up automatically.
  - Build-only command: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' build`
- Commit directly on `main` (project memory) after each task. End every commit message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Do not commit the unrelated working-tree changes (`StreamDeck/.../manifest.json`, `Styled/`); stage files explicitly by path.

---

## Background facts (verified in code)

| Topic | Fact | Location (`M/` = `Modules/Sources/OnlyRemoteFeature/`) |
| --- | --- | --- |
| Pages | `enum RemoteAppPage: Hashable, Sendable, CaseIterable` (controls, trackpad, systemMonitor, soundMixer, brightness, screenshots, codexUsage, claudeUsage, aphrodite). The tab order and `visiblePages` follow `allCases`. `State.selectedPage` defaults to `.controls`. | `M/App/RemoteAppFeature.swift:4-14,30` |
| Page presentation | `title`, `tabSymbol`, `tabImageName` (exactly one of the two is non-nil), `requiresPlus`, `isAlwaysVisible` (only `.controls`). | `M/Models/RemoteAppPage+Presentation.swift` |
| Tab visibility | `RemoteTabConfiguration` stores the `shows*` flags; its memberwise init is called by `RemoteTabPreferencesClient.preferenceSeed` with labels in property order. Keys are `tabs.shows<Name>`. Hiding the selected page sends `.pageSelected(.controls)` (`reduceTabConfigurationChanged`). The Settings toggles iterate `RemoteAppPage.allCases`. | `M/Models/RemoteTabConfiguration.swift`, `M/Dependencies/RemoteTabPreferencesClient.swift`, `M/App/RemoteAppFeature+Navigation.swift:200-211`, `M/Features/Settings/RemoteTabSettingsView.swift` |
| Routing | `RemotePageContent` switches over the page and scopes the child store. | `M/Features/Navigation/RemotePageContent.swift` |
| Root body | Wraps `core` in a `Reduce` that computes `ScreenshotsContext` before and after and merges `syncScreenshotsContext`. | `M/App/RemoteAppFeature.swift:192-198` |
| Controls tab | `DashboardFeature` holds the whole catalog in `descriptors` and the shown tiles in `orderedSelectedIDs`. It subscribes to `subscriptionControlIDs` (= visible descriptors) via `remoteConnection.subscribe`, only after `hasAcceptedLiveCatalog`. `.tileTapped(id)` checks `canTrigger(id)`, confirms destructive controls with `alert`, and sends `RemoteActionInvocation`. The dashboard gets events only while `isActive`, which `.task` sets, so it is started by `DashboardView.task`; the root intercepts `.dashboard(.task)` in `reduceDashboardTask` to sync. The destructive alert is attached in `DashboardView` (`.alert($store.scope(state: \.alert, action: \.alert))`). | `M/Features/Dashboard/DashboardFeature*.swift`, `DashboardView.swift:117` |
| Sound Mixer | `RemoteSoundMixerFeature`. `isVisible` gates streaming (`shouldStream`) and event forwarding (`forwardToDashboard`). `if action.needsPlus && !isEntitled → .delegate(.plusRequired)` runs **before** any other check. Volumes run 0…100. `systemKey = "__system__"`. Has `volume(for:)` and `canSendCommands`. | `M/Features/SoundMixer/RemoteSoundMixerFeature.swift` |
| Brightness | `RemoteBrightnessFeature`, same pattern. Only `.levelChanged` is gated. Levels run 0…1. Has `level(for:)`. Display `control == .unavailable` cannot be changed. | `M/Features/Brightness/RemoteBrightnessFeature.swift` |
| Visibility | `soundMixerVisibility(state:)`/`brightnessVisibility(state:)` compute `isForegrounded && selectedPage == .x` and send `.visibilityChanged` only on change. They are called from `reducePageSelected` and `reduceScenePhaseChanged`. | `M/App/RemoteAppFeature+Sync.swift:157-205`, `+Navigation.swift:47-108` |
| Paywall | `.soundMixer/.brightness(.delegate(.plusRequired))` → `presentPaywall(.soundMixer/.brightness)`, deduped while a paywall is up. Entitlement is pushed by `reducePlusAccessEntitlementChanged`. | `M/App/RemoteAppFeature.swift:368-375`, `+Navigation.swift:151-182` |
| Selection changes | `paired`, `select`, `clearedSelection`, launch and metadata refresh all change `selectedMacID`. Each only sends `.dashboard(.task)` when `dashboard.isActive`. | `M/App/RemoteAppFeature+Selection.swift`, `+Launch.swift` |
| Persistence | `@DependencyClient RemotePersistenceClient`. The memberwise argument order must match the property order in all three constructors (`inMemory`, `fileBacked`, `reviewDemo`). The file store's generic `load(_:macID:name:)` **throws on undecodable data** and returns nil when the file is missing. `save` writes atomically and is a no-op for tombstoned Macs. `forgetMac` → `removeCaches` deletes the whole per-Mac directory, so a new file in it needs no extra cleanup. | `M/Dependencies/RemotePersistenceClient.swift`, `RemoteFilePersistenceStore.swift:118-130,168-173` |
| In-memory and demo stores | `InMemoryRemotePersistenceStore` (actor, per-Mac dictionaries, `forget` clears them). The review demo runtime (`actor RemoteReviewDemoRuntime`, `reset()` → `restoreCanonicalSeed()`) keeps `layouts`/`systemMonitorLayouts`; its persistence methods live in `RemoteReviewDemoRuntime+Persistence.swift` and are wired in `RemoteReviewDemoClients.swift:96-130`. | `M/Dependencies/…` |
| Reorderable | `Modules/Sources/Reorderable` is pure SwiftUI (`onDrag`/`onDrop`, `NSItemProvider`), with no AppKit or UIKit. It works on iOS (drag within the app is supported since iOS 15). It is a package target that `OnlyRemoteFeature` does not yet depend on. | `Modules/Sources/Reorderable/*.swift`, `Modules/Package.swift:189-198,275` |
| OnlyControl reference | `OnlyControlGridPacker` (dense first fit), `OnlyControlLayout+Editing` (`move(displayedIDs:…)` keeps undisplayed entries at the end), `OnlyControlGridLayout` (`Layout` + `LayoutValueKey` span), `OnlyControlModuleEditChrome` (tap-absorbing overlay, remove badge, size menu, wiggle, accessibility actions). These are macOS-only and live in a module that depends on `Switches`/`Extensions`/AppKit, so they cannot be linked into OnlyRemote. | `Modules/Sources/OnlyControl/Layout`, `/Views` |
| Strings | `OnlySwitchRemote/Localizable.xcstrings` round-trips exactly through `json.dumps(d, indent=2, separators=(',', ' : '), ensure_ascii=False)` with **no trailing newline**. Several keys already exist (fully translated): "Done", "Controls", "Sound Mixer", "Brightness", "System Volume", "Mute", "Unmute", "Unavailable", "Plus", "No Mac Selected", "Select a paired Mac from the navigation bar.". The macOS catalog `Localization/Localizable.xcstrings` has fully translated "Edit", "Remove", "Move Earlier", "Move Later", "Size", "Small", "Wide", "Full Width", "Reset Layout", "Not Running". | |
| Version | `"MARKETING_VERSION": "1.9.0",` appears exactly once (line 461, OnlySwitchRemote build settings). Info.plist uses `$(MARKETING_VERSION)`. | `OnlySwitch.xcodeproj/project.xcproj` |

## Design decisions

1. **Port, not share, the grid logic.**
   - The OnlyControl `Layout` types live in the macOS-only `OnlyControl` module, which depends on `Switches`, `Extensions` and AppKit. Its module kinds are macOS-specific too.
   - The reusable part is ~80 lines of pure code: the packer, the span and the move helper.
   - Extracting a shared module now would change OnlyControl right after its 3.9.0 release, and its persisted types and tests with it. That is more risk than the duplication.
   - So we port a trimmed, remote-specific copy into `M/Features/Customize/`. The persisted formats are independent by design, so a later extraction stays possible. ARCHITECTURE.md records the decision.
   - The drag-reordering view **is** shared: `OnlyRemoteFeature` gains a dependency on the existing `Reorderable` target.
2. **Module kinds and persistent IDs** (`RemoteCustomizeModuleKind`):

   | Kind | `persistentID` | Category | Plus | Allowed sizes | Default |
   | --- | --- | --- | --- | --- | --- |
   | `.control(RemoteControlID)` | `control.<kind.rawValue>.<value>` (value may contain dots) | controls | – | small, wide | small |
   | `.systemVolume` | `mixer.system` | soundMixer | `.soundMixer` | wide, banner | wide |
   | `.appVolume(appID:)` | `mixer.app.<bundleID>` | soundMixer | `.soundMixer` | wide, banner | wide |
   | `.brightness(displayID:)` | `brightness.<UInt32>` | brightness | `.brightness` | wide, banner | wide |

   A stored size that is not allowed is clamped to the default when displayed.
3. **Grid.** Sizes are `.small` 1×1, `.wide` 2×1 and `.banner` (spans `maximumColumns` = 8, clamped by the packer to the full row).
   - The column count follows the width: `floor((width + 12) / (minCell + 12))`, clamped to 2…8.
   - `minCell` is 76 pt at standard Dynamic Type (4 columns on every iPhone in portrait, 8 on iPad and landscape) and 150 pt at accessibility sizes (2 on iPhone, 4 on iPad).
   - Cells are square, spacing is 12 pt and packing is dense row-major first fit (same algorithm as OnlyControl).
4. **Rendering = stored order.**
   - Every entry with a known kind is displayed. A missing source shows a placeholder (control: "Unavailable"; app: "Not Running"; display: "Disconnected") and uses `Entry.title`, saved when the module was added.
   - The reducer therefore never needs live data to edit. `move` keeps unknown or duplicate entries at the end.
5. **Seeding.** When `loadCustomizeLayout` returns `nil`, the reducer seeds the layout from the Mac's `MacDashboardLayout` and saves it.
   - Order: `order` filtered to the selected IDs, then the remaining selected IDs sorted by persistent ID.
   - Titles come from the cached catalog.
   - If there is no dashboard layout, the result is an empty layout and the page shows an "Add Controls" call to action.
6. **Unreadable data.**
   - A load that throws, or a version newer than `MacCustomizeLayout.currentVersion`, sets `storage = .unreadable` with an in-memory empty layout.
   - Edit mode is disabled, and a banner offers "Reset Layout", the only write.
7. **Operation routing (the paywall requirement).**
   - Views send `.moduleOperated(op)`. The reducer drops it while editing; otherwise it emits `.delegate(.operate(op))`.
   - The root sends `op.ownerAction`. The owning tab then applies its usual Plus gate, which raises `.delegate(.plusRequired)`, and the root's existing handlers present the paywall.
   - Slider presentations are **enabled for non-subscribers** whenever the slider has live data (same as the Sound Mixer and Brightness tabs), so a touch reaches the gate.
   - The Plus badge is shown on Plus modules and gallery sections when the user is not entitled.
8. **Demand.**
   - `customize.demandsSoundMixer = isGalleryPresented || modules contain a soundMixer kind`, computed from **stored** entries. App rows only exist once a snapshot arrives, so resolving them first would be circular.
   - `demandsBrightness` works the same way.
   - `soundMixerVisibility`/`brightnessVisibility` add `|| (selectedPage == .customize && demands…)`. They are recomputed after every `.customize` action and on page and scene changes.
   - `DashboardFeature` gains `extraSubscriptionControlIDs` (set by the root from `customize.placedControlIDs` after every `.customize` action). They are unioned into `subscriptionControlIDs`, filtered to the known descriptors.
9. **Activation and selection.**
   - `RemoteCustomizeView.task` sends `.customize(.task)`, which sets `isActive`. The root answers with `.dashboard(.task)`, so the Controls catalog and statuses load even if the Controls tab was never opened.
   - The root body wrapper sends `.customize(.selectedMacChanged(selectedMacID))` whenever `customize.isActive && customize.macID != selectedMacID`. This one rule covers every selection path (launch, select, pair, forget).
   - Inactive Customize (as in all existing tests) sees no new effects.
10. **Gallery.** It is presented as a sheet with `ConfigurationSheetPresentation`, a searchable `List` with three sections: Controls, Sound Mixer (Plus) and Brightness (Plus).
    - While it is open, the root wrapper refreshes `customize.catalog` from `dashboard.descriptors`, `soundMixer.snapshot` and `brightness.snapshot` after every action. The demand from rule 8 starts the streams that fill it.
    - Adding keeps the sheet open, so users can add several modules.
11. **Edit mode.**
    - Edit/Done and "Add Controls" (+) are toolbar buttons on the Customize page. The empty state's button opens edit mode and the gallery.
    - Modules show a remove badge, a size menu (when there is more than one size), a gentle wiggle (off with Reduce Motion) and drag reorder via `ReorderableForeach` (long-press drag).
    - The accessibility actions are "Move Earlier" and "Move Later".
    - Leaving the page ends edit mode.
12. **Placed sliders do not depend on tab visibility.** A Sound Mixer slider on Customize works even when the Sound Mixer tab is hidden in Settings → Tabs.

## File structure

New files (`M/` = `Modules/Sources/OnlyRemoteFeature/`):

| File | Responsibility |
| --- | --- |
| `M/Features/Customize/RemoteCustomizeModuleKind.swift` | Kind and category enums, `persistentID` encode/parse, Plus feature, allowed/default/clamped sizes |
| `M/Features/Customize/RemoteCustomizeModuleSize.swift` | `RemoteCustomizeModuleSize`, `RemoteCustomizeGridSpan` |
| `M/Features/Customize/RemoteCustomizeGridPacker.swift` | Pure first-fit packer, width → column count |
| `M/Models/MacCustomizeLayout.swift` | Persisted, forward-compatible layout model |
| `M/Features/Customize/MacCustomizeLayout+Editing.swift` | `modules`, seeding, add/remove/resize/move |
| `M/Features/Customize/RemoteCustomizeCatalog.swift` | Gallery items and sections (pure) |
| `M/Features/Customize/RemoteCustomizeSliderPresentation.swift` | Slider title/value/status from the Sound Mixer and Brightness states (pure) |
| `M/Features/Customize/RemoteCustomizeOperation.swift` | Operations forwarded to the owning tab |
| `M/Features/Customize/RemoteCustomizeFeature.swift` | Edit-mode reducer |
| `M/Features/Customize/RemoteCustomizeFeature+Persistence.swift` | Load/seed/save effects, unreadable policy, Logger |
| `M/Features/Customize/RemoteCustomizeStrings.swift` | Every localized key the page uses (for the localization test) |
| `M/Features/Customize/Views/RemoteCustomizeTitles.swift` | `LocalizedStringKey` titles for sizes and categories |
| `M/Features/Customize/Views/RemoteCustomizeModuleSurface.swift` | Glass/material/opaque card background |
| `M/Features/Customize/Views/RemoteCustomizeGridLayout.swift` | SwiftUI `Layout` + span `LayoutValueKey` |
| `M/Features/Customize/Views/RemoteCustomizeModuleGrid.swift` | Grid with reorder in edit mode |
| `M/Features/Customize/Views/RemoteCustomizeEditChrome.swift` | Remove badge, size menu, wiggle, accessibility actions |
| `M/Features/Customize/Views/RemoteCustomizeControlTile.swift` | Compact control tile (small/wide) |
| `M/Features/Customize/Views/RemoteCustomizeSliderModule.swift` | Volume/brightness slider card |
| `M/Features/Customize/Views/RemoteCustomizeModuleView.swift` | Dispatch by kind to tile/slider |
| `M/Features/Customize/Views/RemoteCustomizeGalleryView.swift` | Add-module sheet |
| `M/Features/Customize/Views/RemoteCustomizeToolbarButtons.swift` | Edit/Done/Add toolbar buttons |
| `M/Features/Customize/Views/RemoteCustomizeView.swift` | The page |
| `M/App/RemoteAppFeature+Customize.swift` | Root glue: operation routing, demand, selection, gallery refresh |

New tests (`Modules/Tests/OnlyRemoteFeatureTests/`): `RemoteCustomizeModuleKindTests.swift`, `RemoteCustomizeGridPackerTests.swift`, `MacCustomizeLayoutTests.swift`, `RemoteCustomizeLayoutPersistenceTests.swift`, `RemoteCustomizeCatalogTests.swift`, `RemoteCustomizeSliderPresentationTests.swift`, `RemoteCustomizeFeatureTests.swift`, `RemoteAppFeatureCustomizeTests.swift`, `RemoteCustomizeLocalizationTests.swift`.

Modified:
- `Modules/Package.swift`
- `M/App/RemoteAppFeature.swift`, `+Navigation.swift` and `+Sync.swift`
- `M/App/RemoteAppView.swift`
- `M/Features/Dashboard/DashboardFeature.swift`
- `M/Models/RemoteTabConfiguration.swift` and `RemoteAppPage+Presentation.swift`
- `M/Dependencies/RemoteTabPreferencesClient.swift`, `RemotePersistenceClient.swift` and `InMemoryRemotePersistenceStore.swift`
- `M/Dependencies/RemoteReviewDemoClient.swift`, `RemoteReviewDemoRuntime+Persistence.swift` and `RemoteReviewDemoClients.swift`
- `M/Features/Navigation/RemotePageContent.swift`
- `Modules/Tests/OnlyRemoteFeatureTests/RemoteTabConfigurationTests.swift`, `GlobalSettingsFeatureTests.swift` and `DashboardFeatureTests.swift`
- `OnlySwitchRemote/Localizable.xcstrings`
- `OnlySwitch.xcodeproj/project.xcproj`
- `ARCHITECTURE.md`

`RemoteFilePersistenceStore.swift` is **not** modified: its generic `load`/`save` already cover a new file name, and forgetting a Mac deletes the whole folder.

---

### Task 1: Module kinds, sizes and grid packer

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleSize.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleKind.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeGridPacker.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeGridPackerTests.swift`

**Interfaces:**
- Consumes: `RemoteControlID` (RemoteCore), `RemotePlusFeature` (`M/Features/Subscription/RemotePlusFeature.swift`), test fixtures `RemoteControlID.darkMode/.mute/.airPods/.emptyTrash` (`RemoteTestValues.swift`).
- Produces:
  - `enum RemoteCustomizeModuleSize: String, Codable, CaseIterable, Hashable, Sendable { case small, wide, banner; var span: RemoteCustomizeGridSpan }`
  - `struct RemoteCustomizeGridSpan: Equatable, Hashable, Sendable { let columns: Int; let rows: Int }`
  - `enum RemoteCustomizeModuleCategory: CaseIterable, Hashable, Sendable { case controls, soundMixer, brightness; var plusFeature: RemotePlusFeature? }`
  - `enum RemoteCustomizeModuleKind: Hashable, Sendable { case control(RemoteControlID), systemVolume, appVolume(appID: String), brightness(displayID: UInt32) }` with `init?(persistentID:)`, `persistentID`, `category`, `plusFeature`, `allowedSizes: [RemoteCustomizeModuleSize]`, `defaultSize`, `clampedSize(_:)`
  - `struct RemoteCustomizeGridPlacement: Equatable, Sendable { let column: Int; let row: Int; let span: RemoteCustomizeGridSpan }`
  - `enum RemoteCustomizeGridPacker { static let minimumColumns = 2; static let maximumColumns = 8; static let spacing: CGFloat = 12; struct Result; static func pack(_:columns:) -> Result; static func columns(forWidth:minimumCellSide:spacing:) -> Int }`

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests.swift`:

```swift
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeModuleKindTests {
    @Test(arguments: [
        (RemoteCustomizeModuleKind.control(.init(kind: .builtIn, value: "2")), "control.builtIn.2"),
        (.control(.init(kind: .shortcut, value: "Focus.Mode v2")), "control.shortcut.Focus.Mode v2"),
        (.control(.init(kind: .evolution, value: "0A1B")), "control.evolution.0A1B"),
        (.systemVolume, "mixer.system"),
        (.appVolume(appID: "com.apple.Music"), "mixer.app.com.apple.Music"),
        (.brightness(displayID: 4_294_967_295), "brightness.4294967295"),
    ])
    func persistentIDRoundTrips(kind: RemoteCustomizeModuleKind, id: String) {
        #expect(kind.persistentID == id)
        #expect(RemoteCustomizeModuleKind(persistentID: id) == kind)
    }

    @Test(arguments: [
        "", "control.", "control.builtIn", "control.builtIn.", "control.unknown.2",
        "mixer.app.", "mixer.systems", "brightness.", "brightness.-1", "brightness.abc", "widget.clock",
    ])
    func malformedIDsAreRejected(id: String) {
        #expect(RemoteCustomizeModuleKind(persistentID: id) == nil)
    }

    @Test func controlsAreFreeAndSlidersNeedTheirPlusFeature() {
        #expect(RemoteCustomizeModuleKind.control(.darkMode).plusFeature == nil)
        #expect(RemoteCustomizeModuleKind.systemVolume.plusFeature == .soundMixer)
        #expect(RemoteCustomizeModuleKind.appVolume(appID: "a").plusFeature == .soundMixer)
        #expect(RemoteCustomizeModuleKind.brightness(displayID: 1).plusFeature == .brightness)
        #expect(RemoteCustomizeModuleCategory.allCases == [.controls, .soundMixer, .brightness])
    }

    @Test func sizesAreLimitedPerKind() {
        let control = RemoteCustomizeModuleKind.control(.darkMode)
        #expect(control.allowedSizes == [.small, .wide])
        #expect(control.defaultSize == .small)
        #expect(control.clampedSize(.banner) == .small)
        #expect(control.clampedSize(.wide) == .wide)
        for slider in [RemoteCustomizeModuleKind.systemVolume, .appVolume(appID: "a"), .brightness(displayID: 1)] {
            #expect(slider.allowedSizes == [.wide, .banner])
            #expect(slider.defaultSize == .wide)
            #expect(slider.clampedSize(.small) == .wide)
            #expect(slider.clampedSize(.banner) == .banner)
        }
    }

    @Test func sizeSpans() {
        #expect(RemoteCustomizeModuleSize.small.span == .init(columns: 1, rows: 1))
        #expect(RemoteCustomizeModuleSize.wide.span == .init(columns: 2, rows: 1))
        #expect(RemoteCustomizeModuleSize.banner.span == .init(columns: RemoteCustomizeGridPacker.maximumColumns, rows: 1))
        #expect(RemoteCustomizeModuleSize.allCases.map(\.rawValue) == ["small", "wide", "banner"])
    }
}
```

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeGridPackerTests.swift`:

```swift
import CoreGraphics
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeGridPackerTests {
    private let small = RemoteCustomizeModuleSize.small.span
    private let wide = RemoteCustomizeModuleSize.wide.span
    private let banner = RemoteCustomizeModuleSize.banner.span

    @Test func denseFirstFitFillsHolesInReadingOrder() {
        let result = RemoteCustomizeGridPacker.pack([wide, small, wide, small], columns: 4)
        #expect(result.placements.map { [$0.column, $0.row] } == [[0, 0], [2, 0], [0, 1], [3, 0]])
        #expect(result.rowCount == 2)
    }

    @Test func bannerSpansTheWholeRowAtAnyColumnCount() {
        for columns in [2, 4, 7, 8] {
            let result = RemoteCustomizeGridPacker.pack([small, banner], columns: columns)
            #expect(result.placements[1] == .init(column: 0, row: 1, span: .init(columns: columns, rows: 1)))
            #expect(result.rowCount == 2)
        }
    }

    @Test func emptyInputHasNoRows() {
        #expect(RemoteCustomizeGridPacker.pack([], columns: 4) == .init(placements: [], rowCount: 0))
    }

    @Test(arguments: [
        (343.0, 76.0, 4), (361, 76, 4), (750, 76, 8), (1100, 76, 8),
        (361, 150, 2), (780, 150, 4), (100, 76, 2), (0, 76, 2),
    ])
    func columnsFollowTheAvailableWidth(width: Double, minimum: Double, expected: Int) {
        #expect(RemoteCustomizeGridPacker.columns(
            forWidth: CGFloat(width), minimumCellSide: CGFloat(minimum), spacing: 12
        ) == expected)
    }
}
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeGridPackerTests`
Expected: build FAILS with "cannot find 'RemoteCustomizeModuleKind' in scope".

- [ ] **Step 3: Implement**

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleSize.swift`:

```swift
struct RemoteCustomizeGridSpan: Equatable, Hashable, Sendable {
    let columns: Int
    let rows: Int
}

/// Persisted raw values; never rename.
enum RemoteCustomizeModuleSize: String, Codable, CaseIterable, Hashable, Sendable {
    case small, wide, banner

    var span: RemoteCustomizeGridSpan {
        switch self {
        case .small: .init(columns: 1, rows: 1)
        case .wide: .init(columns: 2, rows: 1)
        // Wider than any grid; the packer clamps it to the full row.
        case .banner: .init(columns: RemoteCustomizeGridPacker.maximumColumns, rows: 1)
        }
    }
}
```

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleKind.swift`:

```swift
import Foundation
import RemoteCore

/// The tab a Customize module comes from; it owns the module's live state and behavior.
enum RemoteCustomizeModuleCategory: CaseIterable, Hashable, Sendable {
    case controls, soundMixer, brightness

    /// The Plus feature needed to operate modules of this category; `nil` for free controls.
    var plusFeature: RemotePlusFeature? {
        switch self {
        case .controls: nil
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        }
    }
}

/// One placeable module. `persistentID` is a persistence contract; never change its format.
enum RemoteCustomizeModuleKind: Hashable, Sendable {
    case control(RemoteControlID)
    case systemVolume
    case appVolume(appID: String)
    case brightness(displayID: UInt32)

    init?(persistentID: String) {
        if let rest = persistentID.droppingPrefix("control.") {
            let parts = rest.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let kind = RemoteControlID.Kind(rawValue: String(parts[0])),
                  parts[1].isEmpty == false else { return nil }
            self = .control(RemoteControlID(kind: kind, value: String(parts[1])))
        } else if persistentID == "mixer.system" {
            self = .systemVolume
        } else if let appID = persistentID.droppingPrefix("mixer.app."), appID.isEmpty == false {
            self = .appVolume(appID: appID)
        } else if let raw = persistentID.droppingPrefix("brightness."), let displayID = UInt32(raw) {
            self = .brightness(displayID: displayID)
        } else {
            return nil
        }
    }

    var persistentID: String {
        switch self {
        case let .control(id): "control.\(id.kind.rawValue).\(id.value)"
        case .systemVolume: "mixer.system"
        case let .appVolume(appID): "mixer.app.\(appID)"
        case let .brightness(displayID): "brightness.\(displayID)"
        }
    }

    var category: RemoteCustomizeModuleCategory {
        switch self {
        case .control: .controls
        case .systemVolume, .appVolume: .soundMixer
        case .brightness: .brightness
        }
    }

    var plusFeature: RemotePlusFeature? { category.plusFeature }

    var allowedSizes: [RemoteCustomizeModuleSize] {
        switch self {
        case .control: [.small, .wide]
        case .systemVolume, .appVolume, .brightness: [.wide, .banner]
        }
    }

    var defaultSize: RemoteCustomizeModuleSize { allowedSizes[0] }

    func clampedSize(_ size: RemoteCustomizeModuleSize) -> RemoteCustomizeModuleSize {
        allowedSizes.contains(size) ? size : defaultSize
    }
}

private extension String {
    func droppingPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
```

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeGridPacker.swift`:

```swift
import CoreGraphics

struct RemoteCustomizeGridPlacement: Equatable, Sendable {
    let column: Int
    let row: Int
    let span: RemoteCustomizeGridSpan
}

/// Dense first-fit packing in reading order, like Control Center (ported from `OnlyControlGridPacker`).
enum RemoteCustomizeGridPacker {
    static let minimumColumns = 2
    static let maximumColumns = 8
    static let spacing: CGFloat = 12

    struct Result: Equatable, Sendable {
        let placements: [RemoteCustomizeGridPlacement]
        let rowCount: Int
    }

    /// How many square cells of at least `minimumCellSide` fit, clamped to `minimumColumns...maximumColumns`.
    static func columns(
        forWidth width: CGFloat,
        minimumCellSide: CGFloat,
        spacing: CGFloat = RemoteCustomizeGridPacker.spacing
    ) -> Int {
        guard width.isFinite, width > 0, minimumCellSide > 0 else { return minimumColumns }
        let fitting = Int(((width + spacing) / (minimumCellSide + spacing)).rounded(.down))
        return min(max(fitting, minimumColumns), maximumColumns)
    }

    static func pack(_ spans: [RemoteCustomizeGridSpan], columns requestedColumns: Int) -> Result {
        let columns = max(requestedColumns, 1)
        var occupied: [[Bool]] = []
        var placements: [RemoteCustomizeGridPlacement] = []

        func isFree(_ column: Int, _ row: Int, _ span: RemoteCustomizeGridSpan) -> Bool {
            for r in row..<(row + span.rows) where r < occupied.count {
                for c in column..<(column + span.columns) where occupied[r][c] { return false }
            }
            return true
        }

        for raw in spans {
            let span = RemoteCustomizeGridSpan(columns: min(max(raw.columns, 1), columns), rows: max(raw.rows, 1))
            var row = 0
            placing: while true {
                for column in 0...(columns - span.columns) where isFree(column, row, span) {
                    while occupied.count < row + span.rows {
                        occupied.append(Array(repeating: false, count: columns))
                    }
                    for r in row..<(row + span.rows) {
                        for c in column..<(column + span.columns) { occupied[r][c] = true }
                    }
                    placements.append(.init(column: column, row: row, span: span))
                    break placing
                }
                row += 1
            }
        }
        return Result(placements: placements, rowCount: occupied.count)
    }
}
```

- [ ] **Step 4: Run the tests and verify they pass**

Run the Step 2 command. Expected: PASS (both suites).

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleSize.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleKind.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeGridPacker.swift Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests.swift Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeGridPackerTests.swift
git commit -m "OnlyRemote Customize: module kinds, sizes and grid packer

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Layout model, seeding and editing

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Models/MacCustomizeLayout.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/MacCustomizeLayout+Editing.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/MacCustomizeLayoutTests.swift`

**Interfaces:**
- Consumes: Task 1 types. `MacDashboardLayout`, `RemoteCatalogCache` (`M/Models/MacDashboardLayout.swift`). `RemoteControlDescriptor.localizedTitle` (`M/Features/Settings/ControlSelectionRow.swift:81`).
- Produces:
  - `struct MacCustomizeLayout: Codable, Equatable, Sendable { static let currentVersion = 1; struct Entry { var id: String; var size: RemoteCustomizeModuleSize; var title: String?; init(id:size:title: = nil) }; let macID: UUID; var version: Int; var entries: [Entry]; init(macID:version: = currentVersion, entries: = []) }`
  - `struct RemoteCustomizeModule: Equatable, Identifiable, Sendable { let id: String; let kind: RemoteCustomizeModuleKind; let size: RemoteCustomizeModuleSize; let title: String? }`
  - In the extension: `var modules: [RemoteCustomizeModule]`, `static func seeded(macID: UUID, dashboard: MacDashboardLayout?, catalog: RemoteCatalogCache?) -> Self`, `mutating func add(_ kind: RemoteCustomizeModuleKind, title: String?)`, `mutating func remove(id: String)`, `mutating func resize(id: String, to: RemoteCustomizeModuleSize)`, `mutating func move(fromOffsets: IndexSet, toOffset: Int)`, `mutating func moveByOne(id: String, forward: Bool)`

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/MacCustomizeLayoutTests.swift`:

```swift
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct MacCustomizeLayoutTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000301")!

    @Test func decodingKeepsUnknownModulesAndClampsDisplayedSizes() throws {
        let json = """
        {"macID":"00000000-0000-0000-0000-000000000301","version":1,"entries":[
          {"id":"control.builtIn.2","size":"huge"},
          {"id":"widget.clock","size":"small"},
          {"id":"mixer.system","size":"small","title":"System Volume"},
          {"id":"control.builtIn.2","size":"wide"}
        ]}
        """
        let layout = try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(json.utf8))
        #expect(layout.entries.count == 4)
        #expect(layout.entries[0].size == .small)
        #expect(layout.modules.map(\.id) == ["control.builtIn.2", "mixer.system"])
        #expect(layout.modules.map(\.size) == [.small, .wide])
        #expect(layout.modules[1].title == "System Volume")
        #expect(layout.modules[1].kind == .systemVolume)
    }

    @Test func missingVersionDecodesAsVersionOneAndEncodingRoundTrips() throws {
        let json = #"{"macID":"00000000-0000-0000-0000-000000000301","entries":[]}"#
        let decoded = try JSONDecoder().decode(MacCustomizeLayout.self, from: Data(json.utf8))
        #expect(decoded == MacCustomizeLayout(macID: mac))
        let layout = MacCustomizeLayout(macID: mac, entries: [.init(id: "brightness.1", size: .banner, title: "Studio Display")])
        #expect(try JSONDecoder().decode(MacCustomizeLayout.self, from: JSONEncoder().encode(layout)) == layout)
    }

    @Test func addingSkipsDuplicatesAndUsesTheDefaultSize() {
        var layout = MacCustomizeLayout(macID: mac)
        layout.add(.systemVolume, title: "System Volume")
        layout.add(.systemVolume, title: "System Volume")
        layout.add(.control(.darkMode), title: "Dark Mode")
        #expect(layout.entries == [
            .init(id: "mixer.system", size: .wide, title: "System Volume"),
            .init(id: "control.builtIn.2", size: .small, title: "Dark Mode"),
        ])
    }

    @Test func removingAndResizingOnlyTouchTheTarget() {
        var layout = MacCustomizeLayout(macID: mac, entries: [
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "mixer.system", size: .wide),
        ])
        layout.resize(id: "mixer.system", to: .banner)
        layout.resize(id: "mixer.system", to: .small)          // not allowed for sliders: ignored
        layout.resize(id: "control.builtIn.2", to: .wide)
        layout.resize(id: "widget.clock", to: .wide)           // unknown: ignored
        #expect(layout.entries.map(\.size) == [.wide, .banner])
        layout.remove(id: "control.builtIn.2")
        #expect(layout.entries.map(\.id) == ["mixer.system"])
    }

    @Test func movingKeepsUndisplayedEntriesAtTheEnd() {
        var layout = MacCustomizeLayout(macID: mac, entries: [
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "future.thing", size: .small),
            .init(id: "mixer.system", size: .wide),
            .init(id: "brightness.1", size: .wide),
        ])
        layout.move(fromOffsets: [2], toOffset: 0)
        #expect(layout.entries.map(\.id) == ["brightness.1", "control.builtIn.2", "mixer.system", "future.thing"])
        layout.moveByOne(id: "brightness.1", forward: true)
        #expect(layout.entries.map(\.id) == ["control.builtIn.2", "brightness.1", "mixer.system", "future.thing"])
        layout.moveByOne(id: "control.builtIn.2", forward: false)   // already first
        layout.moveByOne(id: "mixer.system", forward: true)         // already last displayed
        #expect(layout.entries.map(\.id) == ["control.builtIn.2", "brightness.1", "mixer.system", "future.thing"])
    }

    @Test func seedingCopiesTheControlsTabSelectionInOrderWithTitles() {
        let dashboard = MacDashboardLayout(
            macID: mac,
            selectedControlIDs: [.darkMode, .mute, .airPods],
            order: [.mute, .emptyTrash, .darkMode]
        )
        let catalog = RemoteCatalogCache(revision: 1, controls: [
            Self.descriptor(.darkMode, "Dark Mode"), Self.descriptor(.mute, "Mute"),
        ])
        let layout = MacCustomizeLayout.seeded(macID: mac, dashboard: dashboard, catalog: catalog)
        #expect(layout.macID == mac)
        #expect(layout.entries == [
            .init(id: "control.builtIn.8", size: .small, title: "Mute"),
            .init(id: "control.builtIn.2", size: .small, title: "Dark Mode"),
            .init(id: "control.builtIn.512", size: .small, title: nil),
        ])
        #expect(MacCustomizeLayout.seeded(macID: mac, dashboard: nil, catalog: catalog).entries.isEmpty)
    }

    private static func descriptor(_ id: RemoteControlID, _ title: String) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: .switch, icon: .systemSymbol("switch.2"), isAvailable: true,
              unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: false)
    }
}
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/MacCustomizeLayoutTests`
Expected: build FAILS with "cannot find 'MacCustomizeLayout' in scope".

- [ ] **Step 3: Implement**

`Modules/Sources/OnlyRemoteFeature/Models/MacCustomizeLayout.swift`:

```swift
import Foundation

/// The Customize page arrangement for one Mac, stored as `customize-layout.json` in that Mac's folder.
/// Decoding is forward compatible: unknown sizes fall back, unknown module ids are kept.
struct MacCustomizeLayout: Codable, Equatable, Sendable {
    static let currentVersion = 1

    struct Entry: Codable, Equatable, Sendable {
        /// `RemoteCustomizeModuleKind.persistentID`. Ids this build does not know are kept for newer builds.
        var id: String
        var size: RemoteCustomizeModuleSize
        /// The name last seen for the module, shown while its source is unavailable.
        var title: String?

        init(id: String, size: RemoteCustomizeModuleSize, title: String? = nil) {
            self.id = id
            self.size = size
            self.title = title
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            size = (try? container.decode(RemoteCustomizeModuleSize.self, forKey: .size)) ?? .small
            title = try container.decodeIfPresent(String.self, forKey: .title)
        }
    }

    let macID: UUID
    var version: Int
    var entries: [Entry]

    init(macID: UUID, version: Int = Self.currentVersion, entries: [Entry] = []) {
        self.macID = macID
        self.version = version
        self.entries = entries
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        macID = try container.decode(UUID.self, forKey: .macID)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        entries = try container.decode([Entry].self, forKey: .entries)
    }
}
```

`Modules/Sources/OnlyRemoteFeature/Features/Customize/MacCustomizeLayout+Editing.swift`:

```swift
import Foundation
import RemoteCore

/// A displayed module: a stored entry whose kind this build knows, with its size clamped to the kind.
struct RemoteCustomizeModule: Equatable, Identifiable, Sendable {
    let id: String
    let kind: RemoteCustomizeModuleKind
    let size: RemoteCustomizeModuleSize
    let title: String?
}

extension MacCustomizeLayout {
    /// Modules in display order: known kinds only, the first entry of each id, sizes clamped.
    var modules: [RemoteCustomizeModule] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            guard seen.insert(entry.id).inserted,
                  let kind = RemoteCustomizeModuleKind(persistentID: entry.id) else { return nil }
            return RemoteCustomizeModule(id: entry.id, kind: kind, size: kind.clampedSize(entry.size), title: entry.title)
        }
    }

    /// The first layout for a Mac: the Controls tab's tiles in their order, so the page is not empty.
    static func seeded(macID: UUID, dashboard: MacDashboardLayout?, catalog: RemoteCatalogCache?) -> Self {
        guard let dashboard else { return Self(macID: macID) }
        let ordered = dashboard.order.filter(dashboard.selectedControlIDs.contains)
        let remaining = dashboard.selectedControlIDs.subtracting(ordered).sorted {
            RemoteCustomizeModuleKind.control($0).persistentID < RemoteCustomizeModuleKind.control($1).persistentID
        }
        let titles = Dictionary(
            (catalog?.controls ?? []).map { ($0.id, $0.localizedTitle) },
            uniquingKeysWith: { first, _ in first }
        )
        var seen = Set<RemoteControlID>()
        let entries = (ordered + remaining).filter { seen.insert($0).inserted }.map { id in
            let kind = RemoteCustomizeModuleKind.control(id)
            return Entry(id: kind.persistentID, size: kind.defaultSize, title: titles[id])
        }
        return Self(macID: macID, entries: entries)
    }

    mutating func add(_ kind: RemoteCustomizeModuleKind, title: String?) {
        guard entries.contains(where: { $0.id == kind.persistentID }) == false else { return }
        entries.append(.init(id: kind.persistentID, size: kind.defaultSize, title: title))
    }

    mutating func remove(id: String) {
        entries.removeAll { $0.id == id }
    }

    mutating func resize(id: String, to size: RemoteCustomizeModuleSize) {
        guard let kind = RemoteCustomizeModuleKind(persistentID: id),
              kind.allowedSizes.contains(size),
              let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].size = size
    }

    /// Offsets index `modules` (what the user sees), with `Array.move(fromOffsets:toOffset:)` semantics.
    /// Entries that are not displayed (unknown kinds, duplicates) move to the end and are never lost.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var order = modules.map(\.id)
        order.moveElements(fromOffsets: source, toOffset: destination)
        var remaining = entries
        var moved: [Entry] = []
        for id in order {
            if let index = remaining.firstIndex(where: { $0.id == id }) {
                moved.append(remaining.remove(at: index))
            }
        }
        entries = moved + remaining
    }

    mutating func moveByOne(id: String, forward: Bool) {
        let displayed = modules.map(\.id)
        guard let index = displayed.firstIndex(of: id),
              forward ? index + 1 < displayed.count : index > 0 else { return }
        // `toOffset` follows `Array.move` semantics: one step forward is `index + 2`.
        move(fromOffsets: [index], toOffset: forward ? index + 2 : index - 1)
    }
}

private extension Array {
    /// Same semantics as SwiftUI's `move(fromOffsets:toOffset:)`, without importing SwiftUI.
    mutating func moveElements(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { self[$0] }
        let adjusted = destination - source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { remove(at: index) }
        insert(contentsOf: moving, at: Swift.min(Swift.max(adjusted, 0), count))
    }
}
```

- [ ] **Step 4: Run the tests and verify they pass**

Run the Step 2 command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Models/MacCustomizeLayout.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/MacCustomizeLayout+Editing.swift Modules/Tests/OnlyRemoteFeatureTests/MacCustomizeLayoutTests.swift
git commit -m "OnlyRemote Customize: per-Mac layout model, seeding and editing

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Persistence (client, in-memory, file-backed, review demo)

**Files:**
- Modify: `Modules/Sources/OnlyRemoteFeature/Dependencies/RemotePersistenceClient.swift` (the property list after `saveSystemMonitorLayout`, line ~26, plus the `inMemory` and `fileBacked` constructors)
- Modify: `Modules/Sources/OnlyRemoteFeature/Dependencies/InMemoryRemotePersistenceStore.swift` (stored dictionaries ~line 16, accessors ~line 70, `forget` ~line 108)
- Modify: `Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoClient.swift` (stored property ~line 23 and `restoreCanonicalSeed()` ~line 364)
- Modify: `Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoRuntime+Persistence.swift` (accessors after `setSystemMonitorLayout`, `forget`)
- Modify: `Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoClients.swift` (the persistence constructor, line ~112)
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLayoutPersistenceTests.swift`

**Interfaces:**
- Consumes: `MacCustomizeLayout` (Task 2).
- Produces: `RemotePersistenceClient.loadCustomizeLayout: @Sendable (UUID) async throws -> MacCustomizeLayout?` (default `{ _ in nil }`) and `saveCustomizeLayout: @Sendable (MacCustomizeLayout) async throws -> Void` (default throws `RemoteDependencyError.unimplemented`). The file name is `customize-layout.json`.

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLayoutPersistenceTests.swift`:

```swift
import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeLayoutPersistenceTests {
    private let firstMac = UUID(uuidString: "00000000-0000-0000-0000-000000000311")!
    private let secondMac = UUID(uuidString: "00000000-0000-0000-0000-000000000312")!

    private func layout(_ macID: UUID, _ id: String) -> MacCustomizeLayout {
        MacCustomizeLayout(macID: macID, entries: [.init(id: id, size: .wide, title: "Title")])
    }

    @Test func inMemoryLayoutsArePerMacAndForgettingRemovesOnlyThatMac() async throws {
        let persistence = RemotePersistenceClient.inMemory()
        try await persistence.saveCustomizeLayout(layout(firstMac, "mixer.system"))
        try await persistence.saveCustomizeLayout(layout(secondMac, "brightness.1"))
        #expect(try await persistence.loadCustomizeLayout(firstMac) == layout(firstMac, "mixer.system"))
        #expect(try await persistence.loadCustomizeLayout(secondMac) == layout(secondMac, "brightness.1"))

        try await persistence.forgetMac(firstMac)

        #expect(try await persistence.loadCustomizeLayout(firstMac) == nil)
        #expect(try await persistence.loadCustomizeLayout(secondMac) == layout(secondMac, "brightness.1"))
    }

    @Test func fileBackedLayoutRoundTripsAndCorruptDataThrowsInsteadOfLookingMissing() async throws {
        let suite = "RemoteCustomizeLayoutPersistenceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RemoteFilePersistenceStore(defaultsSuiteName: suite, rootURL: root)
        let client = RemotePersistenceClient.fileBacked(store: store, keychain: .inMemory())

        #expect(try await client.loadCustomizeLayout(firstMac) == nil)
        try await client.saveCustomizeLayout(layout(firstMac, "mixer.system"))
        #expect(try await client.loadCustomizeLayout(firstMac) == layout(firstMac, "mixer.system"))

        let file = root
            .appendingPathComponent(firstMac.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent("customize-layout.json")
        #expect(FileManager.default.fileExists(atPath: file.path))
        try Data("not json".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await client.loadCustomizeLayout(firstMac) }
    }

    @Test func reviewDemoKeepsLayoutsUntilReset() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let persistence = RemotePersistenceClient.reviewDemo(runtime: runtime)
        let mac = RemoteReviewDemoRuntime.studioMacID
        #expect(try await persistence.loadCustomizeLayout(mac) == nil)
        try await persistence.saveCustomizeLayout(layout(mac, "mixer.system"))
        #expect(try await persistence.loadCustomizeLayout(mac) == layout(mac, "mixer.system"))
        await runtime.reset()
        #expect(try await persistence.loadCustomizeLayout(mac) == nil)
    }
}
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeLayoutPersistenceTests`
Expected: build FAILS with "value of type 'RemotePersistenceClient' has no member 'saveCustomizeLayout'".

- [ ] **Step 3: Implement**

`RemotePersistenceClient.swift`: in the struct, insert directly after the `saveSystemMonitorLayout` property:

```swift
    var loadCustomizeLayout: @Sendable (UUID) async throws -> MacCustomizeLayout? = { _ in nil }
    var saveCustomizeLayout: @Sendable (MacCustomizeLayout) async throws -> Void = { _ in
        throw RemoteDependencyError.unimplemented
    }
```

In `inMemory(...)`, insert after `saveSystemMonitorLayout: { await store.setSystemMonitorLayout($0) },`:

```swift
            loadCustomizeLayout: { await store.loadCustomizeLayout($0) },
            saveCustomizeLayout: { await store.setCustomizeLayout($0) },
```

In `fileBacked(...)`, insert after the `saveSystemMonitorLayout:` closure:

```swift
            loadCustomizeLayout: {
                try await store.load(MacCustomizeLayout.self, macID: $0, name: "customize-layout.json")
            },
            saveCustomizeLayout: {
                try await store.save($0, macID: $0.macID, name: "customize-layout.json")
            },
```

`InMemoryRemotePersistenceStore.swift`:
- After `var systemMonitorLayouts: [UUID: MacSystemMonitorLayout] = [:]`, add `var customizeLayouts: [UUID: MacCustomizeLayout] = [:]`.
- After `loadSystemMonitorLayout(_:)`, add:

```swift
    func setCustomizeLayout(_ value: MacCustomizeLayout) {
        guard tombstones.contains(value.macID) == false else { return }
        customizeLayouts[value.macID] = value
    }
    func loadCustomizeLayout(_ id: UUID) -> MacCustomizeLayout? {
        tombstones.contains(id) ? nil : customizeLayouts[id]
    }
```

- In `forget(_:)`, after `systemMonitorLayouts[id] = nil`, add `customizeLayouts[id] = nil`.

`RemoteReviewDemoClient.swift`:
- After `var systemMonitorLayouts: [UUID: MacSystemMonitorLayout] = [:]`, add `var customizeLayouts: [UUID: MacCustomizeLayout] = [:]`.
- In `restoreCanonicalSeed()`, after the `systemMonitorLayouts = [...]` assignment, add `customizeLayouts = [:]`. A reset demo then re-seeds from its Controls layout, the same way a first launch does.

`RemoteReviewDemoRuntime+Persistence.swift`:
- After `setSystemMonitorLayout(_:)`, add:

```swift
    func customizeLayout(for id: UUID) -> MacCustomizeLayout? {
        tombstones.contains(id) ? nil : customizeLayouts[id]
    }
    func setCustomizeLayout(_ layout: MacCustomizeLayout) {
        if tombstones.contains(layout.macID) == false { customizeLayouts[layout.macID] = layout }
    }
```

- In `forget(_:)`, after `systemMonitorLayouts[id] = nil`, add `customizeLayouts[id] = nil`.

`RemoteReviewDemoClients.swift`: in the persistence constructor, after `saveSystemMonitorLayout: { await runtime.setSystemMonitorLayout($0) },`, add:

```swift
            loadCustomizeLayout: { await runtime.customizeLayout(for: $0) },
            saveCustomizeLayout: { await runtime.setCustomizeLayout($0) },
```

- [ ] **Step 4: Run the tests and verify they pass**

Run the Step 2 command, then `-only-testing:OnlyRemoteFeatureTests/RemotePersistenceClientTests` to confirm nothing regressed.
Expected: PASS. If the argument order is wrong, the build fails with "argument 'loadCustomizeLayout' must precede…"; fix the order to match the property order.

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Dependencies/RemotePersistenceClient.swift Modules/Sources/OnlyRemoteFeature/Dependencies/InMemoryRemotePersistenceStore.swift Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoClient.swift Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoRuntime+Persistence.swift Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoClients.swift Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLayoutPersistenceTests.swift
git commit -m "OnlyRemote Customize: persist the layout per Mac

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Gallery catalog and slider presentation (pure)

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeCatalog.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeSliderPresentation.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeCatalogTests.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeSliderPresentationTests.swift`

**Interfaces:**
- Consumes: Task 1 kinds. `RemoteControlDescriptor` (+ `.localizedTitle`, `.icon: RemoteControlDescriptor.Icon`). `RemoteSoundMixerSnapshot`/`RemoteSoundMixerApp`, `RemoteBrightnessSnapshot`/`RemoteBrightnessDisplay` (RemoteCore). `RemoteSoundMixerFeature.State` (`snapshot`, `connectionState`, `canSendCommands`, `volume(for:)`, `systemKey`). `RemoteBrightnessFeature.State` (`snapshot`, `connectionState`, `canSendCommands`, `level(for:)`).
- Produces:
  - `struct RemoteCustomizeCatalogItem: Equatable, Identifiable, Sendable { let kind: RemoteCustomizeModuleKind; let title: String; let icon: RemoteControlDescriptor.Icon; var id: String; var isShortcut: Bool }`
  - `struct RemoteCustomizeGallerySection: Equatable, Identifiable, Sendable { let category: RemoteCustomizeModuleCategory; let items: [RemoteCustomizeCatalogItem] }`
  - `struct RemoteCustomizeCatalog: Equatable, Sendable { static let empty; var items; init(items:); init(descriptors:soundMixer:brightness:); func sections(excluding:query:) -> [RemoteCustomizeGallerySection] }`
  - `struct RemoteCustomizeSliderPresentation: Equatable, Sendable { enum Status { case ready, loading, notRunning, disconnected, unavailable }; var title: String; var symbol: String; var value: Double /*0...100*/; var isMuted: Bool?; var status: Status; var isEnabled: Bool; static func volume(target:fallbackTitle:state:) -> Self; static func brightness(displayID:fallbackTitle:state:) -> Self }`

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeCatalogTests.swift`:

```swift
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeCatalogTests {
    private let mixer = RemoteSoundMixerSnapshot(revision: 1, isEnabled: true, systemVolume: 40, output: nil, apps: [
        .init(id: "com.apple.Music", name: "Music", volume: 60, isMuted: false),
    ])
    private let displays = RemoteBrightnessSnapshot(revision: 1, displays: [
        .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.7, hasError: false),
        .init(id: 9, name: "TV", control: .unavailable, level: 1, hasError: false),
    ])

    @Test func offersControlsSystemVolumeRunningAppsAndControllableDisplays() {
        let catalog = RemoteCustomizeCatalog(
            descriptors: [Self.descriptor(.darkMode, "Dark Mode"), Self.descriptor(.init(kind: .shortcut, value: "Focus"), "Focus")],
            soundMixer: mixer,
            brightness: displays
        )
        #expect(catalog.items.map(\.id) == [
            "control.builtIn.2", "control.shortcut.Focus", "mixer.system", "mixer.app.com.apple.Music", "brightness.1",
        ])
        #expect(catalog.items.map(\.title) == ["Dark Mode", "Focus", "System Volume", "Music", "Built-in Retina Display"])
        #expect(catalog.items[1].isShortcut)
        #expect(catalog.items[0].isShortcut == false)
    }

    @Test func withoutSnapshotsOnlySystemVolumeIsOfferedForSliders() {
        let off = RemoteSoundMixerSnapshot(revision: 1, isEnabled: false, systemVolume: 0, output: nil, apps: mixer.apps)
        let catalog = RemoteCustomizeCatalog(descriptors: [], soundMixer: off, brightness: nil)
        #expect(catalog.items.map(\.kind) == [.systemVolume])
    }

    @Test func sectionsHidePlacedItemsFilterBySearchAndKeepCategoryOrder() {
        let catalog = RemoteCustomizeCatalog(descriptors: [Self.descriptor(.darkMode, "Dark Mode")], soundMixer: mixer, brightness: displays)
        let all = catalog.sections(excluding: ["mixer.system"], query: "")
        #expect(all.map(\.category) == [.controls, .soundMixer, .brightness])
        #expect(all[1].items.map(\.id) == ["mixer.app.com.apple.Music"])
        let searched = catalog.sections(excluding: [], query: "  music ")
        #expect(searched.map(\.category) == [.soundMixer])
        #expect(catalog.sections(excluding: [], query: "nothing matches").isEmpty)
    }

    private static func descriptor(_ id: RemoteControlID, _ title: String) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: .switch, icon: .systemSymbol("switch.2"), isAvailable: true,
              unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: false)
    }
}
```

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeSliderPresentationTests.swift`:

```swift
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeSliderPresentationTests {
    private let system = RemoteSoundMixerFeature.systemKey

    private func mixerState(_ snapshot: RemoteSoundMixerSnapshot?, streaming: Bool = true) -> RemoteSoundMixerFeature.State {
        var state = RemoteSoundMixerFeature.State()
        state.connectionState = .authenticated
        state.snapshot = snapshot
        state.isStreaming = streaming
        return state
    }

    @Test func volumeIsLoadingUntilTheFirstSnapshotAndUnavailableOffline() {
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: mixerState(nil)).status == .loading)
        var offline = mixerState(nil)
        offline.connectionState = .offline(nil)
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: offline).status == .unavailable)
    }

    @Test func systemVolumeIsReadyWhileStreamingAndPrefersTheDraft() {
        var state = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: []))
        let ready = RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: state)
        #expect(ready == .init(title: "System Volume", symbol: "speaker.wave.2.fill", value: 30, isMuted: nil, status: .ready))
        #expect(ready.isEnabled)
        state.draftVolumes[system] = 55
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: state).value == 55)
        let unsupported = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [], isSystemVolumeAvailable: false))
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: unsupported).status == .unavailable)
        let mixerOff = mixerState(.init(revision: 1, isEnabled: false, systemVolume: 30, output: nil, apps: []))
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: mixerOff).status == .unavailable)
    }

    @Test func appVolumeShowsTheAppOrNotRunningWithTheSavedTitle() {
        let state = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [
            .init(id: "com.apple.Music", name: "Music", volume: 70, isMuted: true),
        ]))
        let music = RemoteCustomizeSliderPresentation.volume(target: "com.apple.Music", fallbackTitle: "Old Name", state: state)
        #expect(music == .init(title: "Music", symbol: "app.badge", value: 70, isMuted: true, status: .ready))
        let gone = RemoteCustomizeSliderPresentation.volume(target: "com.spotify.client", fallbackTitle: "Spotify", state: state)
        #expect(gone.title == "Spotify")
        #expect(gone.status == .notRunning)
        #expect(gone.isEnabled == false)
    }

    @Test func brightnessUsesPercentAndReportsDisconnectedOrUncontrollableDisplays() {
        var state = RemoteBrightnessFeature.State()
        state.connectionState = .authenticated
        state.isStreaming = true
        state.snapshot = .init(revision: 1, displays: [
            .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.7, hasError: false),
            .init(id: 2, name: "TV", control: .unavailable, level: 1, hasError: false),
        ])
        let builtIn = RemoteCustomizeSliderPresentation.brightness(displayID: 1, fallbackTitle: nil, state: state)
        #expect(builtIn.title == "Built-in Retina Display")
        #expect(builtIn.symbol == "laptopcomputer")
        #expect(abs(builtIn.value - 70) < 0.0001)
        #expect(builtIn.status == .ready)
        #expect(RemoteCustomizeSliderPresentation.brightness(displayID: 2, fallbackTitle: nil, state: state).status == .unavailable)
        let missing = RemoteCustomizeSliderPresentation.brightness(displayID: 3, fallbackTitle: "Studio Display", state: state)
        #expect(missing.title == "Studio Display")
        #expect(missing.status == .disconnected)
    }

    @Test func readySlidersIgnoreEntitlementSoATouchReachesThePaywallGate() {
        var state = mixerState(.init(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: []))
        state.isEntitled = false
        #expect(RemoteCustomizeSliderPresentation.volume(target: system, fallbackTitle: nil, state: state).isEnabled)
    }
}
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeCatalogTests -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeSliderPresentationTests`
Expected: build FAILS with "cannot find 'RemoteCustomizeCatalog' in scope".

- [ ] **Step 3: Implement**

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeCatalog.swift`:

```swift
import Foundation
import RemoteCore

struct RemoteCustomizeCatalogItem: Equatable, Identifiable, Sendable {
    let kind: RemoteCustomizeModuleKind
    let title: String
    let icon: RemoteControlDescriptor.Icon

    var id: String { kind.persistentID }

    var isShortcut: Bool {
        if case let .control(id) = kind { return id.kind == .shortcut }
        return false
    }
}

struct RemoteCustomizeGallerySection: Equatable, Identifiable, Sendable {
    let category: RemoteCustomizeModuleCategory
    let items: [RemoteCustomizeCatalogItem]
    var id: RemoteCustomizeModuleCategory { category }
}

/// Everything the gallery can offer, built from the live Controls, Sound Mixer and Brightness tabs.
struct RemoteCustomizeCatalog: Equatable, Sendable {
    static let empty = Self(items: [])

    var items: [RemoteCustomizeCatalogItem]

    init(items: [RemoteCustomizeCatalogItem]) {
        self.items = items
    }

    init(
        descriptors: [RemoteControlDescriptor],
        soundMixer: RemoteSoundMixerSnapshot?,
        brightness: RemoteBrightnessSnapshot?
    ) {
        var items = descriptors.map {
            RemoteCustomizeCatalogItem(kind: .control($0.id), title: $0.localizedTitle, icon: $0.icon)
        }
        items.append(.init(
            kind: .systemVolume,
            title: String(localized: "System Volume"),
            icon: .systemSymbol("speaker.wave.2.fill")
        ))
        if let soundMixer, soundMixer.isEnabled {
            items += soundMixer.apps.map {
                RemoteCustomizeCatalogItem(kind: .appVolume(appID: $0.id), title: $0.name, icon: .systemSymbol("app.badge"))
            }
        }
        if let brightness {
            items += brightness.displays.filter { $0.control != .unavailable }.map {
                RemoteCustomizeCatalogItem(
                    kind: .brightness(displayID: $0.id),
                    title: $0.name,
                    icon: .systemSymbol($0.control == .native ? "laptopcomputer" : "display")
                )
            }
        }
        self.items = items
    }

    /// Items not yet placed, matching the search, grouped in `RemoteCustomizeModuleCategory.allCases` order.
    func sections(excluding placedIDs: Set<String>, query: String) -> [RemoteCustomizeGallerySection] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = items.filter {
            placedIDs.contains($0.id) == false && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
        return RemoteCustomizeModuleCategory.allCases.compactMap { category in
            let matching = candidates.filter { $0.kind.category == category }
            return matching.isEmpty ? nil : .init(category: category, items: matching)
        }
    }
}
```

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeSliderPresentation.swift`:

```swift
import Foundation
import RemoteCore

/// What a placed slider shows, derived from the tab that owns it. Entitlement is deliberately not an
/// input: a slider with live data stays enabled for non-subscribers, so touching it reaches the owning
/// tab's Plus gate, which opens the paywall.
struct RemoteCustomizeSliderPresentation: Equatable, Sendable {
    enum Status: Equatable, Sendable { case ready, loading, notRunning, disconnected, unavailable }

    var title: String
    var symbol: String
    /// 0...100.
    var value: Double
    /// App volume only.
    var isMuted: Bool?
    var status: Status

    var isEnabled: Bool { status == .ready }

    static func volume(target: String, fallbackTitle: String?, state: RemoteSoundMixerFeature.State) -> Self {
        let isSystem = target == RemoteSoundMixerFeature.systemKey
        let title = isSystem ? String(localized: "System Volume") : (fallbackTitle ?? target)
        let symbol = isSystem ? "speaker.wave.2.fill" : "app.badge"
        let liveStatus: Status = state.canSendCommands ? .ready : .loading
        guard let snapshot = state.snapshot else {
            return .init(title: title, symbol: symbol, value: 0, isMuted: nil,
                         status: state.connectionState == .authenticated ? .loading : .unavailable)
        }
        guard snapshot.isEnabled else {
            return .init(title: title, symbol: symbol, value: 0, isMuted: nil, status: .unavailable)
        }
        if isSystem {
            return .init(title: title, symbol: symbol, value: state.volume(for: target) ?? snapshot.systemVolume,
                         isMuted: nil, status: snapshot.isSystemVolumeAvailable ? liveStatus : .unavailable)
        }
        guard let app = snapshot.apps.first(where: { $0.id == target }) else {
            return .init(title: title, symbol: symbol, value: 0, isMuted: nil, status: .notRunning)
        }
        return .init(title: app.name, symbol: symbol, value: state.volume(for: target) ?? app.volume,
                     isMuted: app.isMuted, status: liveStatus)
    }

    static func brightness(displayID: UInt32, fallbackTitle: String?, state: RemoteBrightnessFeature.State) -> Self {
        let title = fallbackTitle ?? String(localized: "Brightness")
        guard let snapshot = state.snapshot else {
            return .init(title: title, symbol: "sun.max", value: 0, isMuted: nil,
                         status: state.connectionState == .authenticated ? .loading : .unavailable)
        }
        guard let display = snapshot.displays.first(where: { $0.id == displayID }) else {
            return .init(title: title, symbol: "display", value: 0, isMuted: nil, status: .disconnected)
        }
        let symbol = display.control == .native ? "laptopcomputer" : "display"
        let value = (state.level(for: displayID) ?? display.level) * 100
        guard display.control != .unavailable else {
            return .init(title: display.name, symbol: symbol, value: value, isMuted: nil, status: .unavailable)
        }
        return .init(title: display.name, symbol: symbol, value: value, isMuted: nil,
                     status: state.canSendCommands ? .ready : .loading)
    }
}
```

- [ ] **Step 4: Run the tests and verify they pass**

Run the Step 2 command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeCatalog.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeSliderPresentation.swift Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeCatalogTests.swift Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeSliderPresentationTests.swift
git commit -m "OnlyRemote Customize: gallery catalog and slider presentation

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: `RemoteCustomizeFeature` reducer (load, seed, unreadable, edit, operate)

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeOperation.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature+Persistence.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests.swift`

**Interfaces:**
- Consumes: Tasks 1–4. `@Dependency(\.remotePersistence)` with `loadCustomizeLayout`, `saveCustomizeLayout`, `loadLayout`, `loadCatalog`.
- Produces:
  - `enum RemoteCustomizeOperation: Equatable, Sendable { case controlTapped(RemoteControlID); volumeChanged(target: String, value: Double); volumeCommitted(target: String); muteToggled(appID: String); brightnessChanged(displayID: UInt32, level: Double); brightnessCommitted(displayID: UInt32) }`
  - `RemoteCustomizeFeature.State`: `isActive`, `macID: UUID?`, `layout: MacCustomizeLayout?`, `storage: Storage (.notLoaded/.loaded/.unreadable)`, `loadGeneration: UInt64`, `isEditing`, `isGalleryPresented`, `searchQuery`, `catalog: RemoteCustomizeCatalog`, `saveFailed`. Computed: `canEdit`, `modules`, `placedControlIDs: Set<RemoteControlID>`, `demandsSoundMixer`, `demandsBrightness`, `gallerySections`.
  - `RemoteCustomizeFeature.LoadResult: .loaded(MacCustomizeLayout) / .missing(seed: MacCustomizeLayout) / .unreadable`
  - `RemoteCustomizeFeature.Action`: `task`, `selectedMacChanged(UUID?)`, `layoutLoaded(UInt64, UUID, LoadResult)`, `saveFinished(Bool)`, `editTapped`, `doneTapped`, `addButtonTapped`, `galleryDismissed`, `resetTapped`, `moveEnded`, `searchQueryChanged(String)`, `addTapped(RemoteCustomizeCatalogItem)`, `removeTapped(id: String)`, `resizeTapped(id: String, size: RemoteCustomizeModuleSize)`, `moveModules(fromOffsets: IndexSet, toOffset: Int)`, `moveByOne(id: String, forward: Bool)`, `moduleOperated(RemoteCustomizeOperation)`, `delegate(Delegate)` with `Delegate.operate(RemoteCustomizeOperation)`

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests.swift`:

```swift
import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteCustomizeFeatureTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000401")!
    private let other = UUID(uuidString: "00000000-0000-0000-0000-000000000402")!
    private struct LoadFailure: Error {}

    private func loadedState(_ entries: [MacCustomizeLayout.Entry]) -> RemoteCustomizeFeature.State {
        var state = RemoteCustomizeFeature.State()
        state.isActive = true
        state.macID = mac
        state.loadGeneration = 1
        state.layout = MacCustomizeLayout(macID: mac, entries: entries)
        state.storage = .loaded
        return state
    }

    @Test func activatingThenSelectingAMacLoadsItsStoredLayout() async {
        let stored = MacCustomizeLayout(macID: mac, entries: [.init(id: "mixer.system", size: .wide)])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in stored }
        }
        await store.send(.task) { $0.isActive = true }
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .loaded(stored))) {
            $0.layout = stored
            $0.storage = .loaded
        }
        await store.send(.selectedMacChanged(mac))   // same Mac: nothing reloads
    }

    @Test func missingLayoutIsSeededFromTheControlsTabAndSaved() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let dashboard = MacDashboardLayout(macID: mac, selectedControlIDs: [.darkMode], order: [.darkMode])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.loadLayout = { _ in dashboard }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        let seed = MacCustomizeLayout(macID: mac, entries: [.init(id: "control.builtIn.2", size: .small)])
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .missing(seed: seed))) {
            $0.layout = seed
            $0.storage = .loaded
        }
        await store.receive(.saveFinished(true))
        #expect(saved.value == [seed])
    }

    @Test func unreadableLayoutIsNeverOverwrittenUntilReset() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in throw LoadFailure() }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        await store.send(.selectedMacChanged(mac)) {
            $0.macID = mac
            $0.loadGeneration = 1
        }
        await store.receive(.layoutLoaded(1, mac, .unreadable)) {
            $0.layout = MacCustomizeLayout(macID: self.mac)
            $0.storage = .unreadable
        }
        await store.send(.editTapped)
        await store.send(.addButtonTapped)
        await store.send(.addTapped(.init(kind: .systemVolume, title: "System Volume", icon: .systemSymbol("speaker.wave.2.fill"))))
        #expect(saved.value.isEmpty)

        await store.send(.resetTapped) { $0.storage = .loaded }
        await store.receive(.saveFinished(true))
        #expect(saved.value == [MacCustomizeLayout(macID: mac)])
    }

    @Test func newerLayoutVersionIsTreatedAsUnreadable() async {
        let future = MacCustomizeLayout(macID: mac, version: MacCustomizeLayout.currentVersion + 1, entries: [.init(id: "mixer.system", size: .wide)])
        var state = RemoteCustomizeFeature.State()
        state.macID = mac
        state.loadGeneration = 1
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.layoutLoaded(1, mac, .loaded(future))) {
            $0.layout = MacCustomizeLayout(macID: self.mac)
            $0.storage = .unreadable
        }
    }

    @Test func editingAddsPlusModulesWithoutAskingForASubscription() async {
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        await store.send(.addButtonTapped) {
            $0.isEditing = true
            $0.isGalleryPresented = true
        }
        await store.send(.addTapped(.init(kind: .brightness(displayID: 1), title: "Built-in Retina Display", icon: .systemSymbol("laptopcomputer")))) {
            $0.layout?.entries = [.init(id: "brightness.1", size: .wide, title: "Built-in Retina Display")]
        }
        await store.receive(.saveFinished(true))
        await store.send(.searchQueryChanged("mu")) { $0.searchQuery = "mu" }
        await store.send(.galleryDismissed) {
            $0.isGalleryPresented = false
            $0.searchQuery = ""
        }
        await store.send(.doneTapped) { $0.isEditing = false }
    }

    @Test func removeResizeAndMoveByOneSaveEachChange() async {
        let store = TestStore(initialState: loadedState([
            .init(id: "control.builtIn.2", size: .small),
            .init(id: "mixer.system", size: .wide),
        ])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        await store.send(.resizeTapped(id: "mixer.system", size: .banner)) {
            $0.layout?.entries[1].size = .banner
        }
        await store.receive(.saveFinished(true))
        await store.send(.resizeTapped(id: "mixer.system", size: .small))     // not allowed: no change, no save
        await store.send(.moveByOne(id: "mixer.system", forward: false)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .banner), .init(id: "control.builtIn.2", size: .small)]
        }
        await store.receive(.saveFinished(true))
        await store.send(.removeTapped(id: "control.builtIn.2")) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .banner)]
        }
        await store.receive(.saveFinished(true))
    }

    @Test func dragReorderSavesOnlyWhenTheDragEnds() async {
        var state = loadedState([.init(id: "control.builtIn.2", size: .small), .init(id: "mixer.system", size: .wide)])
        state.isEditing = true
        let saved = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in saved.withValue { $0 += 1 } }
        }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0)) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide), .init(id: "control.builtIn.2", size: .small)]
        }
        #expect(saved.value == 0)
        await store.send(.moveEnded)
        await store.receive(.saveFinished(true))
        #expect(saved.value == 1)
    }

    @Test func operatingAModuleIsForwardedOnlyOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([.init(id: "mixer.system", size: .wide)])) { RemoteCustomizeFeature() }
        let operation = RemoteCustomizeOperation.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40)
        await store.send(.moduleOperated(operation))
        await store.receive(.delegate(.operate(operation)))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.send(.moduleOperated(.controlTapped(.darkMode)))   // absorbed while arranging
    }

    @Test func switchingMacsDropsTheOldLayoutAndIgnoresLateLoads() async {
        var state = loadedState([.init(id: "mixer.system", size: .wide)])
        state.isEditing = true
        state.isGalleryPresented = true
        state.searchQuery = "x"
        state.saveFailed = true
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in try await Task.never() }
        }
        await store.send(.selectedMacChanged(other)) {
            $0.macID = self.other
            $0.loadGeneration = 2
            $0.layout = nil
            $0.storage = .notLoaded
            $0.isEditing = false
            $0.isGalleryPresented = false
            $0.searchQuery = ""
            $0.saveFailed = false
        }
        await store.send(.layoutLoaded(1, mac, .loaded(MacCustomizeLayout(macID: mac))))   // stale: ignored
        await store.send(.selectedMacChanged(nil)) {
            $0.macID = nil
            $0.loadGeneration = 3
        }
    }

    @Test func saveFailureIsReportedAndClearedByTheNextSave() async {
        struct SaveFailure: Error {}
        let fails = LockIsolated(true)
        let store = TestStore(initialState: loadedState([])) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in if fails.value { throw SaveFailure() } }
        }
        await store.send(.addTapped(.init(kind: .systemVolume, title: "System Volume", icon: .systemSymbol("speaker.wave.2.fill")))) {
            $0.layout?.entries = [.init(id: "mixer.system", size: .wide, title: "System Volume")]
        }
        await store.receive(.saveFinished(false)) { $0.saveFailed = true }
        fails.setValue(false)
        await store.send(.removeTapped(id: "mixer.system")) { $0.layout?.entries = [] }
        await store.receive(.saveFinished(true)) { $0.saveFailed = false }
    }

    @Test func demandFollowsStoredModulesAndTheOpenGallery() {
        var state = loadedState([.init(id: "control.builtIn.2", size: .small), .init(id: "mixer.app.com.apple.Music", size: .wide)])
        #expect(state.demandsSoundMixer)
        #expect(state.demandsBrightness == false)
        #expect(state.placedControlIDs == [.darkMode])
        state.layout?.entries = []
        #expect(state.demandsSoundMixer == false)
        state.isGalleryPresented = true
        #expect(state.demandsSoundMixer && state.demandsBrightness)
    }
}
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests`
Expected: build FAILS with "cannot find 'RemoteCustomizeFeature' in scope".

- [ ] **Step 3: Implement**

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeOperation.swift`:

```swift
import RemoteCore

/// A user action on a placed module. The root forwards it to the tab that owns the module, so that
/// tab's send path, confirmation and Plus gate apply unchanged.
enum RemoteCustomizeOperation: Equatable, Sendable {
    case controlTapped(RemoteControlID)
    /// `target` is `RemoteSoundMixerFeature.systemKey` or an app id; `value` is 0...100.
    case volumeChanged(target: String, value: Double)
    case volumeCommitted(target: String)
    case muteToggled(appID: String)
    /// `level` is 0...1.
    case brightnessChanged(displayID: UInt32, level: Double)
    case brightnessCommitted(displayID: UInt32)
}
```

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature.swift`:

```swift
import ComposableArchitecture
import Foundation
import RemoteCore

/// The Customize page: a per-Mac grid of controls and sliders placed from the other tabs.
/// It owns only the arrangement; operating a module is delegated to the tab that owns its behavior.
@Reducer
struct RemoteCustomizeFeature {
    @ObservableState
    struct State: Equatable {
        enum Storage: Equatable, Sendable { case notLoaded, loaded, unreadable }

        /// The page has appeared; from then on the root forwards selected-Mac changes.
        var isActive = false
        var macID: UUID?
        var layout: MacCustomizeLayout?
        var storage: Storage = .notLoaded
        var loadGeneration: UInt64 = 0
        var isEditing = false
        var isGalleryPresented = false
        var searchQuery = ""
        /// What the gallery offers; the root refreshes it from the live tabs while the gallery is open.
        var catalog = RemoteCustomizeCatalog.empty
        var saveFailed = false

        /// Never true over unreadable data: only "Reset Layout" may replace it.
        var canEdit: Bool { storage == .loaded && layout != nil }

        var modules: [RemoteCustomizeModule] { layout?.modules ?? [] }

        var placedControlIDs: Set<RemoteControlID> {
            Set(modules.compactMap { module in
                if case let .control(id) = module.kind { return id }
                return nil
            })
        }

        /// From stored entries, not live data: app and display modules resolve only once streaming runs.
        var demandsSoundMixer: Bool {
            isGalleryPresented || modules.contains { $0.kind.category == .soundMixer }
        }

        var demandsBrightness: Bool {
            isGalleryPresented || modules.contains { $0.kind.category == .brightness }
        }

        var gallerySections: [RemoteCustomizeGallerySection] {
            catalog.sections(excluding: Set(layout?.entries.map(\.id) ?? []), query: searchQuery)
        }
    }

    enum LoadResult: Equatable, Sendable {
        case loaded(MacCustomizeLayout)
        case missing(seed: MacCustomizeLayout)
        case unreadable
    }

    enum Action: Equatable {
        case task
        case selectedMacChanged(UUID?)
        case layoutLoaded(UInt64, UUID, LoadResult)
        case saveFinished(Bool)
        case editTapped
        case doneTapped
        case addButtonTapped
        case galleryDismissed
        case resetTapped
        case moveEnded
        case searchQueryChanged(String)
        case addTapped(RemoteCustomizeCatalogItem)
        case removeTapped(id: String)
        case resizeTapped(id: String, size: RemoteCustomizeModuleSize)
        case moveModules(fromOffsets: IndexSet, toOffset: Int)
        case moveByOne(id: String, forward: Bool)
        case moduleOperated(RemoteCustomizeOperation)
        case delegate(Delegate)

        enum Delegate: Equatable {
            case operate(RemoteCustomizeOperation)
        }
    }

    @Dependency(\.remotePersistence) var persistence
    enum CancelID: Hashable { case load, save }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                state.isActive = true
                return .none

            case let .selectedMacChanged(macID):
                guard macID != state.macID else { return .none }
                state.macID = macID
                state.loadGeneration &+= 1
                state.layout = nil
                state.storage = .notLoaded
                state.isEditing = false
                state.isGalleryPresented = false
                state.searchQuery = ""
                state.catalog = .empty
                state.saveFailed = false
                guard let macID else { return .cancel(id: CancelID.load) }
                return load(macID: macID, generation: state.loadGeneration)

            case let .layoutLoaded(generation, macID, result):
                guard generation == state.loadGeneration, macID == state.macID else { return .none }
                return applyLoad(result, macID: macID, state: &state)

            case let .saveFinished(succeeded):
                state.saveFailed = succeeded == false
                return .none

            case .editTapped:
                guard state.canEdit else { return .none }
                state.isEditing = true
                return .none

            case .doneTapped:
                state.isEditing = false
                state.isGalleryPresented = false
                state.searchQuery = ""
                return .none

            case .addButtonTapped:
                guard state.canEdit else { return .none }
                state.isEditing = true
                state.isGalleryPresented = true
                return .none

            case .galleryDismissed:
                state.isGalleryPresented = false
                state.searchQuery = ""
                return .none

            case let .searchQueryChanged(query):
                state.searchQuery = query
                return .none

            case let .addTapped(item):
                return mutate(&state) { $0.add(item.kind, title: item.title) }

            case let .removeTapped(id):
                return mutate(&state) { $0.remove(id: id) }

            case let .resizeTapped(id, size):
                return mutate(&state) { $0.resize(id: id, to: size) }

            case let .moveByOne(id, forward):
                return mutate(&state) { $0.moveByOne(id: id, forward: forward) }

            case let .moveModules(source, destination):
                guard state.canEdit, state.isEditing else { return .none }
                state.layout?.move(fromOffsets: source, toOffset: destination)
                return .none

            case .moveEnded:
                guard state.canEdit, let layout = state.layout else { return .none }
                return save(layout)

            case .resetTapped:
                // The only path that overwrites an unreadable stored layout.
                guard state.storage == .unreadable, let macID = state.macID else { return .none }
                let layout = MacCustomizeLayout(macID: macID)
                state.layout = layout
                state.storage = .loaded
                return save(layout)

            case let .moduleOperated(operation):
                // The edit chrome absorbs taps; this guards drags and accessibility paths too.
                guard state.isEditing == false else { return .none }
                return .send(.delegate(.operate(operation)))

            case .delegate:
                return .none
            }
        }
    }
}
```

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature+Persistence.swift`:

```swift
import ComposableArchitecture
import Foundation
import OSLog

private let logger = Logger(subsystem: "jacklandrin.OnlySwitchRemote", category: "Customize")

extension RemoteCustomizeFeature {
    func load(macID: UUID, generation: UInt64) -> Effect<Action> {
        .run { [persistence] send in
            let result: LoadResult
            do {
                if let layout = try await persistence.loadCustomizeLayout(macID) {
                    result = .loaded(layout)
                } else {
                    // Seeding is best effort: without the Controls data the page starts empty.
                    let dashboard = try? await persistence.loadLayout(macID)
                    let catalog = try? await persistence.loadCatalog(macID)
                    result = .missing(seed: .seeded(macID: macID, dashboard: dashboard, catalog: catalog))
                }
            } catch is CancellationError {
                return
            } catch {
                logger.error("Customize layout could not be loaded: \(error.localizedDescription)")
                result = .unreadable
            }
            await send(.layoutLoaded(generation, macID, result))
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    func applyLoad(_ result: LoadResult, macID: UUID, state: inout State) -> Effect<Action> {
        switch result {
        case let .loaded(layout) where layout.version <= MacCustomizeLayout.currentVersion:
            state.layout = layout
            state.storage = .loaded
            return .none
        case .loaded, .unreadable:
            // Unreadable or newer data: show an empty page and never write it back automatically.
            state.layout = MacCustomizeLayout(macID: macID)
            state.storage = .unreadable
            return .none
        case let .missing(seed):
            state.layout = seed
            state.storage = .loaded
            return save(seed)
        }
    }

    func mutate(_ state: inout State, _ change: (inout MacCustomizeLayout) -> Void) -> Effect<Action> {
        guard state.canEdit, var layout = state.layout else { return .none }
        change(&layout)
        guard layout != state.layout else { return .none }
        state.layout = layout
        return save(layout)
    }

    func save(_ layout: MacCustomizeLayout) -> Effect<Action> {
        .run { [persistence] send in
            do {
                try await persistence.saveCustomizeLayout(layout)
                await send(.saveFinished(true))
            } catch is CancellationError {
                return
            } catch {
                logger.error("Customize layout could not be saved: \(error.localizedDescription)")
                await send(.saveFinished(false))
            }
        }
        .cancellable(id: CancelID.save, cancelInFlight: true)
    }
}
```

Note: `mutate` takes an `(inout MacCustomizeLayout) -> Void` closure, so the reducer's `mutate(&state) { $0.add(…) }` calls edit the layout directly.

- [ ] **Step 4: Run the tests and verify they pass**

Run the Step 2 command. Expected: PASS. If `unreadableLayoutIsNeverOverwrittenUntilReset` fails on `.addButtonTapped` changing state, check that `canEdit` is false for `.unreadable`.

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeOperation.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature+Persistence.swift Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests.swift
git commit -m "OnlyRemote Customize: edit-mode reducer with safe persistence

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Subscribe to Customize controls in `DashboardFeature`

**Files:**
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Dashboard/DashboardFeature.swift` (State ~line 39, `subscriptionControlIDs` ~line 75, Action ~line 107, reducer switch)
- Test: `Modules/Tests/OnlyRemoteFeatureTests/DashboardFeatureTests.swift` (add one test; reuse its private `descriptor(id:title:behavior:)` and `DashboardSubscriptionRecorder`)

**Interfaces:**
- Produces: `DashboardFeature.State.extraSubscriptionControlIDs: Set<RemoteControlID>` (default `[]`) and `DashboardFeature.Action.extraSubscriptionsChanged(Set<RemoteControlID>)`. `subscriptionControlIDs` becomes the visible tiles plus the extra IDs that exist in `descriptors`.

- [ ] **Step 1: Write the failing test** (append inside `struct DashboardFeatureTests`)

```swift
    @Test func customizeControlsAreSubscribedAlongsideDashboardTiles() async {
        let subscriptions = DashboardSubscriptionRecorder()
        var state = DashboardFeature.State(
            pairedMacs: [mac],
            selectedMacID: mac.id,
            descriptors: [
                descriptor(id: .darkMode, title: "Dark Mode", behavior: .switch),
                descriptor(id: .mute, title: "Mute", behavior: .switch),
            ],
            orderedSelectedIDs: [.darkMode],
            connectionState: .authenticated
        )
        state.hasAcceptedLiveCatalog = true
        let store = TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
        }

        await store.send(.extraSubscriptionsChanged([.mute, .emptyTrash])) {
            $0.extraSubscriptionControlIDs = [.mute, .emptyTrash]
        }
        await store.receive(.subscriptionStarted([.darkMode, .mute]))
        await store.send(.extraSubscriptionsChanged([.mute, .emptyTrash]))   // unchanged: no resubscribe
        await store.finish()
        #expect(await subscriptions.values == [[.darkMode, .mute]])
    }
```

- [ ] **Step 2: Run the test and verify it fails**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/DashboardFeatureTests`
Expected: build FAILS with "type 'DashboardFeature.Action' has no member 'extraSubscriptionsChanged'".

- [ ] **Step 3: Implement** in `DashboardFeature.swift`:

1. In `State`, after `var liveStatusControlIDs: Set<RemoteControlID> = []`, add:

```swift
        /// Controls placed on the Customize page; their statuses are streamed even when not shown here.
        var extraSubscriptionControlIDs: Set<RemoteControlID> = []
```

2. Replace `subscriptionControlIDs` with:

```swift
        var subscriptionControlIDs: Set<RemoteControlID> {
            Set(visibleDescriptors.map(\.id))
                .union(extraSubscriptionControlIDs.filter { descriptors[id: $0] != nil })
        }
```

3. In `Action`, after `case layoutChanged(MacDashboardLayout)`, add `case extraSubscriptionsChanged(Set<RemoteControlID>)`.

4. In the reducer switch, after the `.layoutChanged` case, add:

```swift
            case let .extraSubscriptionsChanged(ids):
                guard ids != state.extraSubscriptionControlIDs else { return .none }
                state.extraSubscriptionControlIDs = ids
                return subscribe(state)
```

- [ ] **Step 4: Run the tests and verify they pass**

Run the Step 2 command. Expected: PASS (the whole `DashboardFeatureTests` suite).

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Dashboard/DashboardFeature.swift Modules/Tests/OnlyRemoteFeatureTests/DashboardFeatureTests.swift
git commit -m "OnlyRemote: subscribe to controls placed on Customize

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Customize views

These views have no unit tests: they are rendering only, and the logic they use is covered by Tasks 1–5. This task's gate is a clean build plus the manual QA in Task 11. Load `doc/skills/swiftui-pro/SKILL.md` before writing them.

**Files:**
- Modify: `Modules/Package.swift` (the `OnlyRemoteFeature` target's dependencies, line ~191)
- Create: everything under `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/` listed in the file structure
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStrings.swift`

**Interfaces:**
- Consumes:
  - `RemoteCustomizeFeature` (Task 5), `RemoteCustomizeSliderPresentation`, `RemoteCustomizeCatalogItem` and the sections (Task 4).
  - `DashboardFeature` (`descriptors`, `statuses`, `connectionState`, `requestsInFlight`, `actionFailures`, `canTrigger(_:)`, `alert`).
  - `ControlTilePresentation`, `ControlTileIconView`, `ControlTileStatusBadge`, `RemoteMixerSlider`, `RemotePlusBadge`, `RemotePageTabBar.contentBottomInset`.
  - `ReorderableForeach` and `reorderableForEachContainer` (module `Reorderable`).
- Produces:
  - `RemoteCustomizeView(store:dashboard:soundMixer:brightness:isEntitled:)`
  - `RemoteCustomizeGalleryView(store:isEntitled:)`
  - `RemoteCustomizeToolbarButtons(store:)`
  - `RemoteCustomizeStrings.keys: [String]`
  - The extensions `RemoteCustomizeModuleSize.title: LocalizedStringKey` and `RemoteCustomizeModuleCategory.title: LocalizedStringKey`

- [ ] **Step 1: Add the `Reorderable` dependency**

In `Modules/Package.swift`, change the `OnlyRemoteFeature` target's dependency list from `"RemoteCore", "RemoteTransport",` to `"RemoteCore", "RemoteTransport", "Reorderable",`.

- [ ] **Step 2: Titles and strings**

`Features/Customize/Views/RemoteCustomizeTitles.swift`:

```swift
import SwiftUI

extension RemoteCustomizeModuleSize {
    var title: LocalizedStringKey {
        switch self {
        case .small: "Small"
        case .wide: "Wide"
        case .banner: "Full Width"
        }
    }
}

extension RemoteCustomizeModuleCategory {
    var title: LocalizedStringKey {
        switch self {
        case .controls: "Controls"
        case .soundMixer: "Sound Mixer"
        case .brightness: "Brightness"
        }
    }
}
```

`Features/Customize/RemoteCustomizeStrings.swift`:

```swift
/// Every localized key the Customize page uses; `RemoteCustomizeLocalizationTests` checks each is translated.
enum RemoteCustomizeStrings {
    static let keys: [String] = [
        "Customize", "Edit", "Done", "Add Controls", "Add %@", "Remove", "Move Earlier", "Move Later",
        "Size", "Small", "Wide", "Full Width", "Reset Layout", "No Controls Yet",
        "Place switches, buttons and sliders from your other tabs here.",
        "Your saved layout can’t be read. Reset it to start over.",
        "Couldn’t save your layout.",
        "Not Running", "Disconnected", "Unavailable",
        "You can add these now. Using them requires OnlyRemote Plus.",
        "Controls", "Sound Mixer", "Brightness", "System Volume", "Mute", "Unmute", "Plus",
        "No Mac Selected", "Select a paired Mac from the navigation bar.",
    ]
}
```

- [ ] **Step 3: Surface, grid layout and grid**

`Features/Customize/Views/RemoteCustomizeModuleSurface.swift`:

```swift
import SwiftUI

/// Card background for a module: Liquid Glass on iOS 26, material before, opaque with Reduce Transparency.
struct RemoteCustomizeModuleSurface: ViewModifier {
    static let cornerRadius: CGFloat = 20
    var isHighlighted = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        content
            .background { background(shape) }
            .overlay {
                shape.strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.42 : 0.08),
                    lineWidth: contrast == .increased ? 2 : 1
                )
            }
            .contentShape(shape)
    }

    @ViewBuilder
    private func background(_ shape: RoundedRectangle) -> some View {
        if isHighlighted {
            shape.fill(Color.accentColor.opacity(reduceTransparency ? 1 : 0.85))
        } else if reduceTransparency {
            shape.fill(colorScheme == .dark ? Color(red: 0.12, green: 0.12, blue: 0.13) : .white)
        } else if #available(iOS 26, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.thinMaterial)
        }
    }
}
```

`Features/Customize/Views/RemoteCustomizeGridLayout.swift`:

```swift
import SwiftUI

/// Carries a module's span to `RemoteCustomizeGridLayout`.
struct RemoteCustomizeGridSpanKey: LayoutValueKey {
    static let defaultValue = RemoteCustomizeGridSpan(columns: 1, rows: 1)
}

/// Places each child where `RemoteCustomizeGridPacker` puts it; the column count follows the width.
struct RemoteCustomizeGridLayout: Layout {
    var minimumCellSide: CGFloat
    var spacing: CGFloat = RemoteCustomizeGridPacker.spacing

    private func metrics(width: CGFloat) -> (columns: Int, cell: CGFloat) {
        let columns = RemoteCustomizeGridPacker.columns(forWidth: width, minimumCellSide: minimumCellSide, spacing: spacing)
        let count = CGFloat(columns)
        return (columns, max((width - spacing * (count - 1)) / count, 1))
    }

    private func pack(_ subviews: Subviews, columns: Int) -> RemoteCustomizeGridPacker.Result {
        RemoteCustomizeGridPacker.pack(subviews.map { $0[RemoteCustomizeGridSpanKey.self] }, columns: columns)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let (columns, cell) = metrics(width: width)
        let rows = CGFloat(pack(subviews, columns: columns).rowCount)
        return CGSize(width: width, height: rows == 0 ? 0 : rows * cell + (rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (columns, cell) = metrics(width: bounds.width)
        for (subview, placement) in zip(subviews, pack(subviews, columns: columns).placements) {
            let spanColumns = CGFloat(placement.span.columns)
            let spanRows = CGFloat(placement.span.rows)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(placement.column) * (cell + spacing),
                    y: bounds.minY + CGFloat(placement.row) * (cell + spacing)
                ),
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: spanColumns * cell + (spanColumns - 1) * spacing,
                    height: spanRows * cell + (spanRows - 1) * spacing
                )
            )
        }
    }
}
```

`Features/Customize/Views/RemoteCustomizeModuleGrid.swift`:

```swift
import Reorderable
import SwiftUI

/// The module grid. Long-press drag reorders in edit mode; spans come from each module's size.
struct RemoteCustomizeModuleGrid<Content: View>: View {
    let modules: [RemoteCustomizeModule]
    let isEditing: Bool
    let minimumCellSide: CGFloat
    let send: (RemoteCustomizeFeature.Action) -> Void
    @ViewBuilder let content: (RemoteCustomizeModule) -> Content

    @State private var active: RemoteCustomizeModule?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RemoteCustomizeGridLayout(minimumCellSide: minimumCellSide) {
            if isEditing {
                ReorderableForeach(modules, active: $active) { module in
                    cell(module)
                } moveAction: { source, destination in
                    send(.moveModules(fromOffsets: source, toOffset: destination))
                } onEnded: {
                    send(.moveEnded)
                }
            } else {
                ForEach(modules) { cell($0) }
            }
        }
        .reorderableForEachContainer(active: $active) { send(.moveEnded) }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy, value: modules)
    }

    private func cell(_ module: RemoteCustomizeModule) -> some View {
        content(module)
            .modifier(RemoteCustomizeEditChrome(module: module, isEditing: isEditing, send: send))
            .layoutValue(key: RemoteCustomizeGridSpanKey.self, value: module.size.span)
    }
}
```

- [ ] **Step 4: Edit chrome**

`Features/Customize/Views/RemoteCustomizeEditChrome.swift`:

```swift
import SwiftUI

/// Edit-mode decoration for one module: remove badge, size menu, wiggle and accessibility actions.
struct RemoteCustomizeEditChrome: ViewModifier {
    let module: RemoteCustomizeModule
    let isEditing: Bool
    let send: (RemoteCustomizeFeature.Action) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wiggle = false

    func body(content: Content) -> some View {
        content
            .overlay {
                // Absorbs taps so switches and sliders do not fire while arranging; also the drag handle.
                if isEditing { Color.clear.contentShape(.rect) }
            }
            .rotationEffect(.degrees(isEditing && !reduceMotion ? (wiggle ? wiggleAngle : -wiggleAngle) : 0))
            .overlay(alignment: .topLeading) {
                if isEditing {
                    Button("Remove", systemImage: "minus.circle.fill") { send(.removeTapped(id: module.id)) }
                        .labelStyle(.iconOnly)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .gray)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                        .offset(x: -16, y: -16)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isEditing, module.kind.allowedSizes.count > 1 {
                    RemoteCustomizeSizeMenu(module: module, send: send)
                        .offset(x: 10, y: 10)
                }
            }
            .accessibilityActions {
                if isEditing {
                    Button("Remove") { send(.removeTapped(id: module.id)) }
                    Button("Move Earlier") { send(.moveByOne(id: module.id, forward: false)) }
                    Button("Move Later") { send(.moveByOne(id: module.id, forward: true)) }
                    ForEach(module.kind.allowedSizes, id: \.self) { size in
                        Button(size.title) { send(.resizeTapped(id: module.id, size: size)) }
                    }
                }
            }
            .onChange(of: isEditing) { _, editing in updateWiggle(editing) }
            // A module added mid-edit never sees `isEditing` change.
            .onAppear { if isEditing { updateWiggle(true) } }
    }

    /// Wider modules travel further at their corners, so they tilt less.
    private var wiggleAngle: Double {
        0.8 / Double(max(module.size.span.columns, module.size.span.rows))
    }

    private func updateWiggle(_ editing: Bool) {
        guard !reduceMotion, editing else {
            withAnimation(.easeOut(duration: 0.2)) { wiggle = false }
            return
        }
        let phase = Double(abs(module.id.hashValue) % 5) * 0.06
        withAnimation(.easeInOut(duration: 0.32).repeatForever(autoreverses: true).delay(phase)) {
            wiggle = true
        }
    }
}

/// Lists the sizes a module allows and marks the current one.
struct RemoteCustomizeSizeMenu: View {
    let module: RemoteCustomizeModule
    let send: (RemoteCustomizeFeature.Action) -> Void

    var body: some View {
        Menu {
            ForEach(module.kind.allowedSizes, id: \.self) { size in
                Button {
                    send(.resizeTapped(id: module.id, size: size))
                } label: {
                    if size == module.size {
                        Label(size.title, systemImage: "checkmark")
                    } else {
                        Text(size.title)
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.caption.bold())
                .frame(width: 28, height: 28)
                .background(.thinMaterial, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text("Size"))
    }
}
```

- [ ] **Step 5: Module views**

`Features/Customize/Views/RemoteCustomizeControlTile.swift`:

```swift
import RemoteCore
import SwiftUI

/// A placed switch, button or player. It only reports the tap; the Controls tab decides what happens.
struct RemoteCustomizeControlTile: View {
    let title: String
    let descriptor: RemoteControlDescriptor?
    let presentation: ControlTilePresentation?
    let size: RemoteCustomizeModuleSize
    let isEnabled: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Group {
                if size == .small { compact } else { wide }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(RemoteCustomizeModuleSurface(isHighlighted: isOn))
        }
        .buttonStyle(.plain)
        .disabled(isEnabled == false)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: presentation?.accessibilityValue ?? String(localized: "Unavailable")))
    }

    private var isOn: Bool { presentation?.visualState == .on }

    private var icon: some View {
        Group {
            if let descriptor {
                ControlTileIconView(icon: descriptor.icon, isShortcut: descriptor.id.kind == .shortcut, tint: isOn ? .white : .accentColor)
            } else {
                Image(systemName: "questionmark.square.dashed")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: 4) {
            icon
            Spacer(minLength: 0)
            Text(verbatim: title)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .foregroundStyle(isOn ? Color.white : Color.primary)
        }
    }

    private var wide: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                if let presentation {
                    ControlTileStatusBadge(presentation: presentation, reduceMotion: reduceMotion)
                } else {
                    Text("Unavailable").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
```

`Features/Customize/Views/RemoteCustomizeSliderModule.swift`:

```swift
import SwiftUI

/// A placed volume or brightness slider. Changes go to the owning tab, which gates them on Plus.
struct RemoteCustomizeSliderModule: View {
    let presentation: RemoteCustomizeSliderPresentation
    let showsPlusBadge: Bool
    let onChange: (Double) -> Void
    let onCommit: () -> Void
    var onToggleMute: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            if presentation.status == .ready || presentation.status == .loading {
                RemoteMixerSlider(
                    label: presentation.title,
                    value: presentation.value,
                    isEnabled: presentation.isEnabled,
                    onChange: onChange,
                    onEditingChanged: { if $0 == false { onCommit() } }
                )
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Label { Text(verbatim: presentation.title).lineLimit(1) } icon: { Image(systemName: presentation.symbol) }
                        .font(.subheadline)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let onToggleMute, let isMuted = presentation.isMuted {
                Button(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", action: onToggleMute)
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(presentation.isEnabled == false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(RemoteCustomizeModuleSurface())
        .overlay(alignment: .topTrailing) {
            if showsPlusBadge { RemotePlusBadge().offset(x: 4, y: -8) }
        }
        .accessibilityElement(children: .contain)
    }

    private var statusText: LocalizedStringKey {
        switch presentation.status {
        case .notRunning: "Not Running"
        case .disconnected: "Disconnected"
        case .ready, .loading, .unavailable: "Unavailable"
        }
    }
}
```

`Features/Customize/Views/RemoteCustomizeModuleView.swift`:

```swift
import ComposableArchitecture
import SwiftUI

/// Renders one module from the state of the tab that owns it.
struct RemoteCustomizeModuleView: View {
    let module: RemoteCustomizeModule
    let dashboard: StoreOf<DashboardFeature>
    let soundMixer: StoreOf<RemoteSoundMixerFeature>
    let brightness: StoreOf<RemoteBrightnessFeature>
    let isEntitled: Bool
    let operate: (RemoteCustomizeOperation) -> Void

    var body: some View {
        switch module.kind {
        case let .control(id):
            let descriptor = dashboard.descriptors[id: id]
            RemoteCustomizeControlTile(
                title: descriptor?.localizedTitle ?? module.title ?? String(localized: "Unavailable"),
                descriptor: descriptor,
                presentation: descriptor.map {
                    ControlTilePresentation(
                        descriptor: $0,
                        status: dashboard.statuses[id],
                        connectionState: dashboard.connectionState,
                        isRequestInFlight: dashboard.requestsInFlight.contains(id),
                        actionFailure: dashboard.actionFailures[id]
                    )
                },
                size: module.size,
                isEnabled: dashboard.state.canTrigger(id),
                action: { operate(.controlTapped(id)) }
            )
        case .systemVolume:
            volume(target: RemoteSoundMixerFeature.systemKey, mute: nil)
        case let .appVolume(appID):
            volume(target: appID, mute: { operate(.muteToggled(appID: appID)) })
        case let .brightness(displayID):
            RemoteCustomizeSliderModule(
                presentation: .brightness(displayID: displayID, fallbackTitle: module.title, state: brightness.state),
                showsPlusBadge: isEntitled == false,
                onChange: { operate(.brightnessChanged(displayID: displayID, level: $0 / 100)) },
                onCommit: { operate(.brightnessCommitted(displayID: displayID)) }
            )
        }
    }

    private func volume(target: String, mute: (() -> Void)?) -> some View {
        RemoteCustomizeSliderModule(
            presentation: .volume(target: target, fallbackTitle: module.title, state: soundMixer.state),
            showsPlusBadge: isEntitled == false,
            onChange: { operate(.volumeChanged(target: target, value: $0)) },
            onCommit: { operate(.volumeCommitted(target: target)) },
            onToggleMute: mute
        )
    }
}
```

- [ ] **Step 6: Gallery, toolbar buttons and page**

`Features/Customize/Views/RemoteCustomizeGalleryView.swift`:

```swift
import ComposableArchitecture
import SwiftUI

/// The "Add Controls" sheet: everything from the other tabs that is not placed yet.
struct RemoteCustomizeGalleryView: View {
    @Bindable var store: StoreOf<RemoteCustomizeFeature>
    let isEntitled: Bool

    var body: some View {
        List {
            ForEach(store.gallerySections) { section in
                Section {
                    ForEach(section.items) { item in
                        Button {
                            store.send(.addTapped(item), animation: .snappy)
                        } label: {
                            HStack(spacing: 12) {
                                ControlTileIconView(icon: item.icon, isShortcut: item.isShortcut, tint: .accentColor)
                                    .frame(width: 24, height: 24)
                                    .accessibilityHidden(true)
                                Text(verbatim: item.title)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel(Text("Add \(item.title)"))
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text(section.category.title)
                        if section.category.plusFeature != nil { RemotePlusBadge() }
                    }
                } footer: {
                    if section.category.plusFeature != nil, isEntitled == false {
                        Text("You can add these now. Using them requires OnlyRemote Plus.")
                    }
                }
            }
        }
        .overlay {
            if store.gallerySections.isEmpty { ContentUnavailableView.search }
        }
        .searchable(text: $store.searchQuery.sending(\.searchQueryChanged))
        .navigationTitle("Add Controls")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { store.send(.galleryDismissed) }
            }
        }
    }
}
```

`Features/Customize/Views/RemoteCustomizeToolbarButtons.swift`:

```swift
import ComposableArchitecture
import SwiftUI

/// Edit/Done and Add for the Customize page, placed in the root toolbar.
struct RemoteCustomizeToolbarButtons: View {
    let store: StoreOf<RemoteCustomizeFeature>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if store.isEditing {
            Button("Add Controls", systemImage: "plus") { store.send(.addButtonTapped) }
                .labelStyle(.iconOnly)
                .disabled(store.canEdit == false)
            Button("Done") { store.send(.doneTapped, animation: animation) }
                .fontWeight(.semibold)
        } else {
            Button("Edit") { store.send(.editTapped, animation: animation) }
                .disabled(store.canEdit == false)
        }
    }

    private var animation: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .snappy }
}
```

`Features/Customize/Views/RemoteCustomizeView.swift`:

```swift
import ComposableArchitecture
import SwiftUI

/// The Customize page. Edits go to `RemoteCustomizeFeature`; operations are forwarded by the root.
struct RemoteCustomizeView: View {
    let store: StoreOf<RemoteCustomizeFeature>
    @Bindable var dashboard: StoreOf<DashboardFeature>
    let soundMixer: StoreOf<RemoteSoundMixerFeature>
    let brightness: StoreOf<RemoteBrightnessFeature>
    let isEntitled: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content
            }
            .padding(16)
            .padding(.bottom, RemotePageTabBar.contentBottomInset)
        }
        .navigationTitle("Customize")
        .task { await store.send(.task).finish() }
        // Destructive controls ask for confirmation through the Controls tab's alert.
        .alert($dashboard.scope(state: \.alert, action: \.alert))
    }

    @ViewBuilder
    private var content: some View {
        if store.macID == nil {
            ContentUnavailableView(
                "No Mac Selected",
                systemImage: "desktopcomputer",
                description: Text("Select a paired Mac from the navigation bar.")
            )
            .frame(minHeight: 260)
        } else if store.storage == .notLoaded {
            ProgressView().frame(maxWidth: .infinity, minHeight: 260)
        } else {
            if store.storage == .unreadable { unreadableBanner }
            if store.saveFailed {
                Label("Couldn’t save your layout.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if store.modules.isEmpty, store.storage == .loaded {
                ContentUnavailableView {
                    Label("No Controls Yet", systemImage: "square.grid.2x2")
                } description: {
                    Text("Place switches, buttons and sliders from your other tabs here.")
                } actions: {
                    Button("Add Controls") { store.send(.addButtonTapped) }
                        .buttonStyle(.borderedProminent)
                }
                .frame(minHeight: 260)
            } else {
                RemoteCustomizeGlassContainer {
                    RemoteCustomizeModuleGrid(
                        modules: store.modules,
                        isEditing: store.isEditing,
                        minimumCellSide: dynamicTypeSize.isAccessibilitySize ? 150 : 76,
                        send: { store.send($0) }
                    ) { module in
                        RemoteCustomizeModuleView(
                            module: module,
                            dashboard: dashboard,
                            soundMixer: soundMixer,
                            brightness: brightness,
                            isEntitled: isEntitled,
                            operate: { store.send(.moduleOperated($0)) }
                        )
                    }
                }
            }
        }
    }

    private var unreadableBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Your saved layout can’t be read. Reset it to start over.")
                .font(.subheadline)
            Spacer(minLength: 8)
            Button("Reset Layout", role: .destructive) { store.send(.resetTapped) }
                .buttonStyle(.bordered)
        }
        .padding(14)
        .modifier(RemoteCustomizeModuleSurface())
    }
}

private struct RemoteCustomizeGlassContainer<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, *), reduceTransparency == false {
            GlassEffectContainer(spacing: RemoteCustomizeGridPacker.spacing) { content }
        } else {
            content
        }
    }
}
```

- [ ] **Step 7: Build**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' build`
Expected: BUILD SUCCEEDED. The views are not routed yet; Task 8 wires them up.
- If `ReorderableForeach` fails to infer `Preview`, use the `preview:`-less initializer shown above. It exists (`Reorderable.swift:40`).
- If `@ViewBuilder let content: (RemoteCustomizeModule) -> Content` is rejected as a stored property, drop `@ViewBuilder` and add an explicit `init(..., @ViewBuilder content: @escaping (RemoteCustomizeModule) -> Content)`.

- [ ] **Step 8: Commit**

```bash
git add Modules/Package.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/Views Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStrings.swift
git commit -m "OnlyRemote Customize: grid, edit chrome, modules and gallery views

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: Customize tab and root integration (streaming, subscriptions, paywall on operate)

**Files:**
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature.swift` (enum lines 4-14, State, init, Action, body wrapper lines 192-198, `core` Scopes, root switch)
- Create: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Sync.swift` (`soundMixerVisibility`, `brightnessVisibility`)
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Navigation.swift` (`reducePageSelected`)
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppView.swift` (toolbar and gallery sheet)
- Modify: `Modules/Sources/OnlyRemoteFeature/Models/RemoteTabConfiguration.swift`, `Models/RemoteAppPage+Presentation.swift`, `Dependencies/RemoteTabPreferencesClient.swift`, `Features/Navigation/RemotePageContent.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests.swift` (new)
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteTabConfigurationTests.swift` (update)

**Interfaces:**
- Consumes: Tasks 1–7.
- Produces:
  - `RemoteAppPage.customize` (first case), `RemoteTabConfiguration.showsCustomize`, key `tabs.showsCustomize`
  - `RemoteAppFeature.State.customize: RemoteCustomizeFeature.State`
  - `RemoteAppFeature.Action.customize(RemoteCustomizeFeature.Action)`
  - `RemoteCustomizeOperation.ownerAction: RemoteAppFeature.Action`
  - Root helpers `reduceCustomize`, `syncCustomizeDemand`, `syncCustomizeSelection` and `refreshCustomizeCatalog`

- [ ] **Step 1: Write the failing tests**

> The test files already written in phase 5 (`Modules/Tests/OnlyRemoteFeatureTests/`) are the source of truth for every task's tests; they extend the sketches in this plan with more edge cases. Make them pass as written.

Update `GlobalSettingsFeatureTests.swift`: in `tabTogglesAreIndependentAndSaveInOrder`, both `expected.visiblePages` lists gain `.customize` as the first element (default configurations now show Customize).

Update `RemoteTabConfigurationTests.swift`:
1. In both `defaultsShowEveryTabInOrder` and `screenshotsIsHideablePlusTabAfterBrightness`, change the expected list to `[.customize, .controls, .trackpad, .systemMonitor, .soundMixer, .brightness, .screenshots, .codexUsage, .claudeUsage, .aphrodite]`.
2. Add:

```swift
    @Test func customizeIsFirstFreeAndHideable() throws {
        #expect(RemoteAppPage.allCases.first == .customize)
        #expect(RemoteAppPage.customize.requiresPlus == false)
        #expect(RemoteAppPage.customize.isAlwaysVisible == false)
        #expect(RemoteAppPage.customize.tabSymbol == "square.grid.2x2")
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .customize)
        #expect(configuration.visiblePages.first == .controls)

        let suite = "RemoteTabConfigurationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults).showsCustomize)
        RemoteTabPreferencesClient.save(configuration, defaults: defaults)
        #expect(defaults.object(forKey: "tabs.showsCustomize") as? Bool == false)
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == configuration)
    }
```

Create `Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests.swift`:

```swift
import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteAppFeatureCustomizeTests {
    private let studio = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000501")!, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let laptop = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000502")!, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

    private func customizeState(_ entries: [MacCustomizeLayout.Entry]) -> RemoteAppFeature.State {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        state.connectedMacIDs = [studio.id]
        state.selectedPage = .customize
        state.customize.isActive = true
        state.customize.macID = studio.id
        state.customize.loadGeneration = 1
        state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: entries)
        state.customize.storage = .loaded
        return state
    }

    @Test func customizeIsTheLaunchPageUnlessHidden() {
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init()).selectedPage == .customize)
        var hidden = RemoteTabConfiguration()
        hidden.showsCustomize = false
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: hidden).selectedPage == .controls)
    }

    @Test func operationsMapToTheOwningTabsOwnActions() {
        #expect(RemoteCustomizeOperation.controlTapped(.darkMode).ownerAction == .dashboard(.tileTapped(.darkMode)))
        #expect(RemoteCustomizeOperation.volumeChanged(target: "a", value: 3).ownerAction == .soundMixer(.volumeChanged(target: "a", value: 3)))
        #expect(RemoteCustomizeOperation.volumeCommitted(target: "a").ownerAction == .soundMixer(.volumeCommitted(target: "a")))
        #expect(RemoteCustomizeOperation.muteToggled(appID: "a").ownerAction == .soundMixer(.muteToggled(appID: "a")))
        #expect(RemoteCustomizeOperation.brightnessChanged(displayID: 1, level: 0.5).ownerAction == .brightness(.levelChanged(displayID: 1, level: 0.5)))
        #expect(RemoteCustomizeOperation.brightnessCommitted(displayID: 1).ownerAction == .brightness(.levelCommitted(displayID: 1)))
    }

    @Test func showingCustomizeLoadsTheMacsLayoutStartsTheDashboardAndSubscribesPlacedControls() async {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        let stored = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "control.builtIn.2", size: .small)])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in stored }
            // `.dashboard(.task)` loads the Controls data; `@DependencyClient` endpoints report an issue
            // when called un-overridden even though they have a default value.
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadStatuses = { _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.customize(.task))
        await store.finish()
        #expect(store.state.customize.isActive)
        #expect(store.state.customize.macID == studio.id)
        #expect(store.state.customize.layout == stored)
        #expect(store.state.dashboard.isActive)
        #expect(store.state.dashboard.extraSubscriptionControlIDs == [.darkMode])
    }

    @Test func switchingMacsReloadsAnActiveCustomizePage() async {
        var state = customizeState([])
        state.pairedMacs = [studio, laptop]
        let loaded = LockIsolated<[UUID]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            // `select` persists the selection, reconnects and reloads per-Mac data.
            $0.remoteConnection.select = { _ in }
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadSystemMonitorLayout = { _ in nil }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
            $0.remotePersistence.loadCustomizeLayout = { id in loaded.withValue { $0.append(id) }; return nil }
            // A missing layout is seeded from the Controls data.
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.macSelected(laptop.id))
        await store.finish()
        #expect(store.state.customize.macID == laptop.id)
        #expect(loaded.value == [laptop.id])
    }

    @Test func placedSlidersStreamOnlyWhileCustomizeIsShown() async {
        var state = customizeState([])
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        state.brightness.selectedMacID = studio.id
        state.brightness.connectionState = .authenticated
        let mixer = LockIsolated<[Bool]>([])
        let brightness = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { enabled in mixer.withValue { $0.append(enabled) } }
            $0.remoteConnection.setBrightnessStreaming = { enabled in brightness.withValue { $0.append(enabled) } }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [
            .init(id: "mixer.system", size: .wide), .init(id: "brightness.1", size: .wide),
        ])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.finish()
        #expect(store.state.soundMixer.isVisible)
        #expect(store.state.brightness.isVisible)
        #expect(mixer.value == [true])
        #expect(brightness.value == [true])

        await store.send(.pageSelected(.controls))
        await store.finish()
        #expect(store.state.soundMixer.isVisible == false)
        #expect(store.state.brightness.isVisible == false)
        #expect(mixer.value == [true, false])
        #expect(brightness.value == [true, false])
    }

    @Test func nonSubscribersMovingAPlacedVolumeSliderGetTheSoundMixerPaywall() async {
        var state = customizeState([.init(id: "mixer.system", size: .wide)])
        state.soundMixer.isEntitled = false
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        state.soundMixer.isVisible = true
        state.soundMixer.isStreamRequested = true
        state.soundMixer.isStreaming = true
        state.soundMixer.snapshot = RemoteSoundMixerSnapshot(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [])
        let sent = LockIsolated<[RemoteSoundMixerCommand]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.sendSoundMixer = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.finish()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == .soundMixer)
        #expect(sent.value.isEmpty)
    }

    @Test func nonSubscribersCanPlaceBrightnessButOperatingItOpensTheBrightnessPaywall() async {
        let sent = LockIsolated<[RemoteBrightnessCommand]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.sendBrightness = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.editTapped))
        await store.send(.customize(.addTapped(.init(kind: .brightness(displayID: 1), title: "Built-in Retina Display", icon: .systemSymbol("laptopcomputer")))))
        await store.finish()
        #expect(store.state.paywall == nil)
        #expect(store.state.customize.modules.map(\.id) == ["brightness.1"])

        await store.send(.customize(.doneTapped))
        await store.send(.customize(.moduleOperated(.brightnessChanged(displayID: 1, level: 0.4))))
        await store.finish()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == .brightness)
        #expect(sent.value.isEmpty)
    }

    @Test func tappingAPlacedControlUsesTheControlsTabSendPath() async {
        let sessionID = UUID(uuidString: "00000000-0000-0000-0000-0000000005AA")!
        let shortcut = RemoteControlID(kind: .shortcut, value: "Focus")
        var state = customizeState([.init(id: "control.shortcut.Focus", size: .small)])
        state.activeSessionID = sessionID
        state.dashboard = DashboardFeature.State(
            pairedMacs: [studio],
            selectedMacID: studio.id,
            descriptors: [.init(id: shortcut, title: "Focus", behavior: .button, icon: .systemSymbol("command"), isAvailable: true,
                                unavailableReason: nil, isDestructive: false, supportsStatus: false, supportsSecondaryInformation: false)],
            connectionState: .authenticated,
            isActive: true
        )
        state.dashboard.activeSessionID = sessionID
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.send = { _ in try await Task.never() }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.controlTapped(shortcut))))
        await store.receive(\.dashboard.tileTapped)
        #expect(store.state.dashboard.requestsInFlight.contains(shortcut))
        await store.skipInFlightEffects()
    }

    @Test func leavingCustomizeEndsEditMode() async {
        var state = customizeState([])
        state.customize.isEditing = true
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off

        await store.send(.pageSelected(.controls))
        await store.finish()
        #expect(store.state.customize.isEditing == false)
    }

    @Test func openGalleryStreamsAndRefreshesFromLiveSnapshots() async {
        var state = customizeState([])
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.customize(.addButtonTapped))
        await store.finish()
        #expect(store.state.soundMixer.isVisible)
        #expect(store.state.customize.catalog.items.map(\.kind) == [.systemVolume])

        let snapshot = RemoteSoundMixerSnapshot(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [
            .init(id: "com.apple.Music", name: "Music", volume: 50, isMuted: false),
        ])
        await store.send(.connectionEvent(.soundMixer(studio.id, snapshot)))
        await store.finish()
        #expect(store.state.customize.catalog.items.map(\.kind).contains(.appVolume(appID: "com.apple.Music")))

        await store.send(.customize(.galleryDismissed))
        await store.finish()
        #expect(store.state.soundMixer.isVisible == false)
    }
}
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests -only-testing:OnlyRemoteFeatureTests/RemoteTabConfigurationTests`
Expected: build FAILS with "type 'RemoteAppPage' has no member 'customize'".

- [ ] **Step 3: Page, tab configuration and preferences**

`RemoteAppFeature.swift`, enum: insert `case customize` as the **first** case (before `case controls`).

`RemoteTabConfiguration.swift`:
1. Add `var showsCustomize = true` as the **first** stored property.
2. In `isVisible`, add `case .customize: showsCustomize`.
3. In `setVisibility`, add `case .customize: showsCustomize = isVisible`.

`RemoteTabPreferencesClient.swift`:
- In `preferenceSeed`, add the first argument `showsCustomize: defaults.object(forKey: "tabs.showsCustomize") as? Bool ?? true,`.
- In `save`, add `defaults.set(configuration.showsCustomize, forKey: "tabs.showsCustomize")`.

`RemoteAppPage+Presentation.swift`:
- `title`: add `case .customize: "Customize"`.
- `tabSymbol`: add `case .customize: "square.grid.2x2"`.
- `tabImageName`: add `.customize` to the `nil` list.
- `requiresPlus`: add `.customize` to the `false` list.

- [ ] **Step 4: Root state, action, scope, wrapper and default page**

In `RemoteAppFeature.swift`:
1. In `State`, after `var dashboard = DashboardFeature.State()`, add `var customize = RemoteCustomizeFeature.State()`.
2. In `State.init`, after `self.persistenceWriterID = persistenceWriterID`, add:

```swift
            selectedPage = tabConfiguration.visiblePages.first ?? .controls
```

3. In `Action`, after `case dashboard(DashboardFeature.Action)`, add `case customize(RemoteCustomizeFeature.Action)`.
4. In `core`, after the dashboard `Scope`, add `Scope(state: \.customize, action: \.customize) { RemoteCustomizeFeature() }`.
5. In the root switch, directly before `case .soundMixer(.delegate(.plusRequired)):`, add:

```swift
            case let .customize(action):
                return reduceCustomize(&state, action: action)
```

6. Replace the body wrapper with:

```swift
        Reduce { state, action in
            let before = ScreenshotsContext(state)
            let effect = core.reduce(into: &state, action: action)
            refreshCustomizeCatalog(&state)
            return .merge(
                effect,
                syncScreenshotsContext(from: before, after: action, state: state),
                syncCustomizeSelection(state)
            )
        }
```

Check the file stays under 500 lines (`wc -l`).

Create `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift`:

```swift
import ComposableArchitecture
import Foundation

extension RemoteAppFeature {
    func reduceCustomize(_ state: inout State, action: RemoteCustomizeFeature.Action) -> Effect<Action> {
        switch action {
        case .task:
            // Control tiles come from the Controls tab, so its catalog and statuses must load too.
            return .merge(.send(.dashboard(.task)), syncCustomizeDemand(state))
        case let .delegate(.operate(operation)):
            return .send(operation.ownerAction)
        default:
            return syncCustomizeDemand(state)
        }
    }

    /// Streams Sound Mixer and Brightness while Customize shows their sliders or the gallery offers them,
    /// and keeps the statuses of placed controls subscribed.
    func syncCustomizeDemand(_ state: State) -> Effect<Action> {
        var effects = [soundMixerVisibility(state: state), brightnessVisibility(state: state)]
        let controlIDs = state.customize.placedControlIDs
        if state.dashboard.extraSubscriptionControlIDs != controlIDs {
            effects.append(.send(.dashboard(.extraSubscriptionsChanged(controlIDs))))
        }
        return .merge(effects)
    }

    /// One rule for every selection path (launch, select, pair, forget): an active page follows the root.
    func syncCustomizeSelection(_ state: State) -> Effect<Action> {
        guard state.customize.isActive, state.customize.macID != state.selectedMacID else { return .none }
        return .send(.customize(.selectedMacChanged(state.selectedMacID)))
    }

    /// Keeps the open gallery in step with the live tabs.
    func refreshCustomizeCatalog(_ state: inout State) {
        guard state.customize.isGalleryPresented else { return }
        let catalog = RemoteCustomizeCatalog(
            descriptors: Array(state.dashboard.descriptors),
            soundMixer: state.soundMixer.snapshot,
            brightness: state.brightness.snapshot
        )
        if state.customize.catalog != catalog { state.customize.catalog = catalog }
    }
}

extension RemoteCustomizeOperation {
    /// The owning tab's own action, so its send path, confirmation and Plus gate apply unchanged.
    var ownerAction: RemoteAppFeature.Action {
        switch self {
        case let .controlTapped(id): .dashboard(.tileTapped(id))
        case let .volumeChanged(target, value): .soundMixer(.volumeChanged(target: target, value: value))
        case let .volumeCommitted(target): .soundMixer(.volumeCommitted(target: target))
        case let .muteToggled(appID): .soundMixer(.muteToggled(appID: appID))
        case let .brightnessChanged(displayID, level): .brightness(.levelChanged(displayID: displayID, level: level))
        case let .brightnessCommitted(displayID): .brightness(.levelCommitted(displayID: displayID))
        }
    }
}
```

- [ ] **Step 5: Visibility and leaving the page**

In `RemoteAppFeature+Sync.swift`, replace the first line of each visibility function:

```swift
    func soundMixerVisibility(state: State) -> Effect<Action> {
        let isShown = state.selectedPage == .soundMixer
            || (state.selectedPage == .customize && state.customize.demandsSoundMixer)
        let isVisible = state.isForegrounded && isShown
        guard state.soundMixer.isVisible != isVisible else { return .none }
        return .send(.soundMixer(.visibilityChanged(isVisible)))
    }
```

```swift
    func brightnessVisibility(state: State) -> Effect<Action> {
        let isShown = state.selectedPage == .brightness
            || (state.selectedPage == .customize && state.customize.demandsBrightness)
        let isVisible = state.isForegrounded && isShown
        guard state.brightness.isVisible != isVisible else { return .none }
        return .send(.brightness(.visibilityChanged(isVisible)))
    }
```

In `RemoteAppFeature+Navigation.swift`, `reducePageSelected`: add this as the first element of the `.merge(...)` list:

```swift
            state.customize.isEditing && page != .customize ? .send(.customize(.doneTapped)) : .none,
```

- [ ] **Step 6: Routing, toolbar and gallery sheet**

`RemotePageContent.swift`: add the first case:

```swift
        case .customize:
            RemoteCustomizeView(
                store: store.scope(state: \.customize, action: \.customize),
                dashboard: store.scope(state: \.dashboard, action: \.dashboard),
                soundMixer: store.scope(state: \.soundMixer, action: \.soundMixer),
                brightness: store.scope(state: \.brightness, action: \.brightness),
                isEntitled: store.plusAccess.canAccess
            )
            .ignoresSafeArea(edges: .bottom)
```

`RemoteAppView.swift`:
1. Inside `ToolbarItemGroup(placement: .topBarTrailing)`, after the `MacPickerView(...)`, add:

```swift
                                if store.selectedPage == .customize {
                                    RemoteCustomizeToolbarButtons(store: store.scope(state: \.customize, action: \.customize))
                                }
```

2. After the `.sheet(isPresented: trackpadSettingsPresented) { … }` modifier, add:

```swift
        .sheet(isPresented: customizeGalleryPresented) {
            NavigationStack {
                RemoteCustomizeGalleryView(
                    store: store.scope(state: \.customize, action: \.customize),
                    isEntitled: store.plusAccess.canAccess
                )
            }
            .modifier(ConfigurationSheetPresentation())
        }
```

3. Next to `trackpadSettingsPresented`, add:

```swift
    private var customizeGalleryPresented: Binding<Bool> {
        Binding(
            get: { store.customize.isGalleryPresented },
            set: { if !$0 { store.send(.customize(.galleryDismissed)) } }
        )
    }
```

- [ ] **Step 7: Run the new tests and verify they pass**

Run the Step 2 command. Expected: PASS.

- [ ] **Step 8: Run the whole remote suite and fix fallout from the new default page**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests`

Expected: PASS. Any failure caused **only** by the launch page now being `.customize` (for example a test that assumed `selectedPage == .controls` before sending `.pageSelected`) is fixed in that test's arrange step with `state.selectedPage = .controls`. Never weaken an assertion. Any other failure is a real regression and must be fixed in production code.

- [ ] **Step 9: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/App Modules/Sources/OnlyRemoteFeature/Models/RemoteTabConfiguration.swift Modules/Sources/OnlyRemoteFeature/Models/RemoteAppPage+Presentation.swift Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteTabPreferencesClient.swift Modules/Sources/OnlyRemoteFeature/Features/Navigation/RemotePageContent.swift Modules/Tests/OnlyRemoteFeatureTests
git commit -m "OnlyRemote: add the Customize tab with paywall-on-operate for Plus modules

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9: Localization

**Files:**
- Modify: `OnlySwitchRemote/Localizable.xcstrings`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests.swift`

**Interfaces:**
- Consumes: `RemoteCustomizeStrings.keys` (Task 7).

New keys and their sources:
- Copied from `Localization/Localizable.xcstrings` (macOS, already translated in all 20 languages): "Edit", "Remove", "Move Earlier", "Move Later", "Size", "Small", "Wide", "Full Width", "Reset Layout", "Not Running".
- Translated below: "Customize", "Add Controls", "Add %@", "No Controls Yet", "Place switches, buttons and sliders from your other tabs here.", "Your saved layout can’t be read. Reset it to start over.", "Couldn’t save your layout.", "Disconnected", "You can add these now. Using them requires OnlyRemote Plus.".
- Reused (already in the remote catalog): "Done", "Controls", "Sound Mixer", "Brightness", "System Volume", "Mute", "Unmute", "Unavailable", "Plus", "No Mac Selected", "Select a paired Mac from the navigation bar.".

- [ ] **Step 1: Write the failing test**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests.swift`:

```swift
import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeLocalizationTests {
    static let languages = ["cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl",
                            "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"]

    private func catalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // OnlyRemoteFeatureTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // Modules
            .deletingLastPathComponent()   // repo root
            .appendingPathComponent("OnlySwitchRemote/Localizable.xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(json?["strings"] as? [String: Any])
    }

    @Test func everyCustomizeKeyIsTranslatedInEveryLanguage() throws {
        let strings = try catalog()
        for key in RemoteCustomizeStrings.keys {
            let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")
            for language in Self.languages {
                let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
                #expect(unit?["state"] as? String == "translated", "\(key) [\(language)]")
                let value = unit?["value"] as? String ?? ""
                #expect(value.isEmpty == false, "\(key) [\(language)] empty")
                #expect(value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count,
                        "\(key) [\(language)] format specifiers")
            }
        }
    }
}
```

- [ ] **Step 2: Run the test and verify it fails**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests`
Expected: FAIL with "missing key Customize" (and the other new keys).

- [ ] **Step 3: Add the keys with a one-off script** (run from the repo root; do not commit the script)

```bash
python3 - <<'PY'
import json
REMOTE = "OnlySwitchRemote/Localizable.xcstrings"
MAC = "Localization/Localizable.xcstrings"
LANGS = ["cs","de","en","es","fil","fr","hr","it","ja","ko","nl","pl","pt-BR","ru","sk","so","tr","uk","zh-Hans","zh-Hant"]
remote = json.load(open(REMOTE))
mac = json.load(open(MAC))["strings"]
strings = remote["strings"]

def entry(values):
    assert set(values) == set(LANGS), sorted(set(LANGS) ^ set(values))
    return {"extractionState": "manual", "localizations": {
        l: {"stringUnit": {"state": "translated", "value": values[l]}} for l in LANGS}}

new = {}
for key in ["Edit","Remove","Move Earlier","Move Later","Size","Small","Wide","Full Width","Reset Layout","Not Running"]:
    locs = mac[key]["localizations"]
    new[key] = entry({l: locs[l]["stringUnit"]["value"] for l in LANGS})

T = {
 "Customize": dict(cs="Přizpůsobit", de="Anpassen", en="Customize", es="Personalizar", fil="I-customize", fr="Personnaliser", hr="Prilagodi", it="Personalizza", ja="カスタマイズ", ko="사용자화", nl="Aanpassen", pl="Dostosuj", **{"pt-BR":"Personalizar"}, ru="Персонализация", sk="Prispôsobiť", so="Habee", tr="Özelleştir", uk="Персоналізація", **{"zh-Hans":"自定义","zh-Hant":"自訂"}),
 "Add Controls": dict(cs="Přidat ovládání", de="Steuerungen hinzufügen", en="Add Controls", es="Añadir controles", fil="Magdagdag ng mga Control", fr="Ajouter des commandes", hr="Dodaj kontrole", it="Aggiungi controlli", ja="コントロールを追加", ko="제어 추가", nl="Regelaars toevoegen", pl="Dodaj elementy sterujące", **{"pt-BR":"Adicionar controles"}, ru="Добавить элементы управления", sk="Pridať ovládanie", so="Ku dar kontaroollo", tr="Denetim ekle", uk="Додати елементи керування", **{"zh-Hans":"添加控制","zh-Hant":"加入控制項"}),
 "Add %@": dict(cs="Přidat %@", de="%@ hinzufügen", en="Add %@", es="Añadir %@", fil="Idagdag ang %@", fr="Ajouter %@", hr="Dodaj %@", it="Aggiungi %@", ja="%@を追加", ko="%@ 추가", nl="%@ toevoegen", pl="Dodaj %@", **{"pt-BR":"Adicionar %@"}, ru="Добавить «%@»", sk="Pridať %@", so="Ku dar %@", tr="%@ ekle", uk="Додати «%@»", **{"zh-Hans":"添加“%@”","zh-Hant":"加入「%@」"}),
 "No Controls Yet": dict(cs="Zatím žádné ovládání", de="Noch keine Steuerungen", en="No Controls Yet", es="Aún no hay controles", fil="Wala pang mga Control", fr="Aucune commande pour l’instant", hr="Još nema kontrola", it="Ancora nessun controllo", ja="コントロールはまだありません", ko="아직 제어 항목이 없음", nl="Nog geen regelaars", pl="Brak elementów sterujących", **{"pt-BR":"Nenhum controle ainda"}, ru="Пока нет элементов управления", sk="Zatiaľ žiadne ovládanie", so="Weli kontarool ma jiro", tr="Henüz denetim yok", uk="Ще немає елементів керування", **{"zh-Hans":"尚无控制","zh-Hant":"尚無控制項"}),
 "Place switches, buttons and sliders from your other tabs here.": dict(cs="Umístěte sem přepínače, tlačítka a posuvníky z ostatních karet.", de="Platziere hier Schalter, Tasten und Regler aus deinen anderen Tabs.", en="Place switches, buttons and sliders from your other tabs here.", es="Coloca aquí interruptores, botones y controles deslizantes de tus otras pestañas.", fil="Ilagay dito ang mga switch, button at slider mula sa iba mong tab.", fr="Placez ici des interrupteurs, des boutons et des curseurs de vos autres onglets.", hr="Ovdje postavite prekidače, tipke i klizače s drugih kartica.", it="Posiziona qui interruttori, pulsanti e cursori dalle altre schede.", ja="ほかのタブのスイッチ、ボタン、スライダーをここに配置できます。", ko="다른 탭의 스위치, 버튼, 슬라이더를 여기에 배치하세요.", nl="Plaats hier schakelaars, knoppen en schuifregelaars uit je andere tabbladen.", pl="Umieść tutaj przełączniki, przyciski i suwaki z innych kart.", **{"pt-BR":"Coloque aqui interruptores, botões e controles deslizantes das suas outras abas."}, ru="Разместите здесь переключатели, кнопки и ползунки из других вкладок.", sk="Umiestnite sem prepínače, tlačidlá a posuvníky z ostatných kariet.", so="Halkan dhig furayaasha, badhamada iyo slider-yada tabaha kale.", tr="Diğer sekmelerinizdeki anahtarları, düğmeleri ve kaydırıcıları buraya yerleştirin.", uk="Розмістіть тут перемикачі, кнопки та повзунки з інших вкладок.", **{"zh-Hans":"在这里放置其他标签页中的开关、按钮和滑块。","zh-Hant":"在這裡放置其他分頁中的開關、按鈕和滑桿。"}),
 "Your saved layout can’t be read. Reset it to start over.": dict(cs="Uložené rozložení nelze načíst. Obnovte ho a začněte znovu.", de="Dein gespeichertes Layout kann nicht gelesen werden. Setze es zurück, um neu zu beginnen.", en="Your saved layout can’t be read. Reset it to start over.", es="No se puede leer la disposición guardada. Restablécela para empezar de nuevo.", fil="Hindi mabasa ang naka-save mong layout. I-reset ito para magsimulang muli.", fr="Impossible de lire votre disposition enregistrée. Réinitialisez-la pour recommencer.", hr="Spremljeni raspored nije moguće pročitati. Poništite ga da biste počeli ispočetka.", it="Impossibile leggere il layout salvato. Reimpostalo per ricominciare.", ja="保存されたレイアウトを読み込めません。リセットしてやり直してください。", ko="저장된 레이아웃을 읽을 수 없습니다. 재설정하여 다시 시작하세요.", nl="Je bewaarde indeling kan niet worden gelezen. Stel deze opnieuw in om opnieuw te beginnen.", pl="Nie można odczytać zapisanego układu. Zresetuj go, aby zacząć od nowa.", **{"pt-BR":"Não é possível ler o layout salvo. Redefina-o para começar de novo."}, ru="Не удаётся прочитать сохранённый макет. Сбросьте его, чтобы начать заново.", sk="Uložené rozloženie nie je možné načítať. Obnovte ho a začnite odznova.", so="Qaabka aad kaydisay lama akhrin karo. Dib u deji si aad mar kale u bilowdo.", tr="Kayıtlı düzeniniz okunamıyor. Baştan başlamak için sıfırlayın.", uk="Не вдається прочитати збережений макет. Скиньте його, щоб почати заново.", **{"zh-Hans":"无法读取已存储的布局。请重置以重新开始。","zh-Hant":"無法讀取已儲存的佈局。請重置以重新開始。"}),
 "Couldn’t save your layout.": dict(cs="Rozložení se nepodařilo uložit.", de="Dein Layout konnte nicht gesichert werden.", en="Couldn’t save your layout.", es="No se pudo guardar la disposición.", fil="Hindi ma-save ang layout mo.", fr="Impossible d’enregistrer votre disposition.", hr="Raspored nije moguće spremiti.", it="Impossibile salvare il layout.", ja="レイアウトを保存できませんでした。", ko="레이아웃을 저장하지 못했습니다.", nl="Je indeling kon niet worden bewaard.", pl="Nie udało się zapisać układu.", **{"pt-BR":"Não foi possível salvar o layout."}, ru="Не удалось сохранить макет.", sk="Rozloženie sa nepodarilo uložiť.", so="Qaabka lama kaydin karin.", tr="Düzeniniz kaydedilemedi.", uk="Не вдалося зберегти макет.", **{"zh-Hans":"无法存储布局。","zh-Hant":"無法儲存佈局。"}),
 "Disconnected": dict(cs="Odpojeno", de="Getrennt", en="Disconnected", es="Desconectado", fil="Hindi nakakonekta", fr="Déconnecté", hr="Odspojeno", it="Disconnesso", ja="未接続", ko="연결 해제됨", nl="Losgekoppeld", pl="Odłączono", **{"pt-BR":"Desconectado"}, ru="Отключено", sk="Odpojené", so="Waa la gooyay", tr="Bağlantı kesildi", uk="Від’єднано", **{"zh-Hans":"已断开连接","zh-Hant":"已中斷連線"}),
 "You can add these now. Using them requires OnlyRemote Plus.": dict(cs="Můžete je přidat hned. Jejich používání vyžaduje OnlyRemote Plus.", de="Du kannst sie jetzt hinzufügen. Zum Verwenden ist OnlyRemote Plus erforderlich.", en="You can add these now. Using them requires OnlyRemote Plus.", es="Puedes añadirlos ahora. Para usarlos se necesita OnlyRemote Plus.", fil="Maaari mo silang idagdag ngayon. Kailangan ang OnlyRemote Plus para magamit sila.", fr="Vous pouvez les ajouter maintenant. Leur utilisation nécessite OnlyRemote Plus.", hr="Možete ih dodati odmah. Za njihovo korištenje potreban je OnlyRemote Plus.", it="Puoi aggiungerli ora. Per usarli serve OnlyRemote Plus.", ja="今すぐ追加できます。使用するには OnlyRemote Plus が必要です。", ko="지금 추가할 수 있습니다. 사용하려면 OnlyRemote Plus가 필요합니다.", nl="Je kunt ze nu toevoegen. Voor gebruik is OnlyRemote Plus vereist.", pl="Możesz je dodać już teraz. Korzystanie z nich wymaga OnlyRemote Plus.", **{"pt-BR":"Você pode adicioná-los agora. Para usá-los, é necessário o OnlyRemote Plus."}, ru="Их можно добавить уже сейчас. Для использования нужна подписка OnlyRemote Plus.", sk="Môžete ich pridať hneď. Ich používanie vyžaduje OnlyRemote Plus.", so="Hadda waad ku dari kartaa. Isticmaalkoodu wuxuu u baahan yahay OnlyRemote Plus.", tr="Bunları şimdi ekleyebilirsiniz. Kullanmak için OnlyRemote Plus gerekir.", uk="Їх можна додати вже зараз. Для використання потрібна підписка OnlyRemote Plus.", **{"zh-Hans":"现在即可添加。使用它们需要 OnlyRemote Plus。","zh-Hant":"現在即可加入。使用它們需要 OnlyRemote Plus。"}),
}
for key, values in T.items():
    new[key] = entry(values)

# Insert each new key before the first existing key that sorts after it (case-insensitive) so the diff stays small.
items = list(strings.items())
for key, value in sorted(new.items(), key=lambda kv: kv[0].lower()):
    if key in strings:
        continue
    index = next((i for i, (k, _) in enumerate(items) if k.lower() > key.lower()), len(items))
    items.insert(index, (key, value))
remote["strings"] = dict(items)
with open(REMOTE, "w") as f:
    f.write(json.dumps(remote, indent=2, separators=(",", " : "), ensure_ascii=False))
print("added", [k for k in new if k not in strings])
PY
```

Expected output lists all 19 new keys. Then check that the file still parses and that the diff touches only additions: `git diff --stat OnlySwitchRemote/Localizable.xcstrings` shows insertions only (0 deletions).

- [ ] **Step 4: Run the test and verify it passes**

Run the Step 2 command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add OnlySwitchRemote/Localizable.xcstrings Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests.swift
git commit -m "OnlyRemote Customize: localize new strings in all 20 languages

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 10: Bump OnlyRemote to 1.10.0

**Files:**
- Modify: `OnlySwitch.xcodeproj/project.xcproj:461`

- [ ] **Step 1: Confirm the single occurrence**

Run: `grep -n '"MARKETING_VERSION": "1.9.0"' OnlySwitch.xcodeproj/project.xcproj`
Expected: exactly one line, `461:        "MARKETING_VERSION": "1.9.0",`, inside the block whose `PRODUCT_BUNDLE_IDENTIFIER` is `jacklandrin.OnlySwitchRemote`. Check with `sed -n 455,465p OnlySwitch.xcodeproj/project.xcproj`.

- [ ] **Step 2: Edit**

With the Edit tool, replace `        "MARKETING_VERSION": "1.9.0",` with `        "MARKETING_VERSION": "1.10.0",` in `OnlySwitch.xcodeproj/project.xcproj`.

- [ ] **Step 3: Verify**

Run: `git diff OnlySwitch.xcodeproj/project.xcproj`
Expected: exactly one changed line (`1.9.0` → `1.10.0`), with no `CURRENT_PROJECT_VERSION` change.
Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -showBuildSettings -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' | grep -E ' MARKETING_VERSION| CURRENT_PROJECT_VERSION'`
Expected: `MARKETING_VERSION = 1.10.0`, and `CURRENT_PROJECT_VERSION` unchanged from before the edit.

- [ ] **Step 4: Commit**

```bash
git add OnlySwitch.xcodeproj/project.xcproj
git commit -m "chore: bump OnlyRemote to 1.10.0

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 11: Documentation, structural checks, full verification and manual QA

**Files:**
- Modify: `ARCHITECTURE.md` (section "## OnlyRemote tabs", line ~172)

- [ ] **Step 1: Update ARCHITECTURE.md**

1. In the first paragraph of "## OnlyRemote tabs", replace `` `RemoteTabConfiguration` keeps Controls locked on; `` with:

```
`RemoteTabConfiguration` keeps Controls locked on; Customize (first tab, `tabs.showsCustomize`) is hideable and free;
```

2. Directly after that paragraph, add a new paragraph:

```markdown
The Customize tab (`Features/Customize`, `RemoteCustomizeFeature`) is the launch page when visible. It is a per-Mac grid of modules placed from other tabs: controls, system/app volume and display brightness. Module ids (`RemoteCustomizeModuleKind.persistentID`: `control.<kind>.<value>`, `mixer.system`, `mixer.app.<bundleID>`, `brightness.<displayID>`) and sizes (`small`, `wide`, `banner`) are persisted in `MacCustomizeLayout` (`customize-layout.json` in the Mac's folder) and must not change. A missing layout is seeded once from that Mac's Controls tiles. An unreadable or newer layout is never overwritten automatically; only "Reset Layout" writes it. Entries whose source is gone stay stored and render as placeholders. Customize owns only the arrangement: operating a module emits `.delegate(.operate)`, and the root sends the owning tab's own action (`RemoteCustomizeOperation.ownerAction`). Sends, destructive confirmation and the Plus gate therefore stay in `DashboardFeature`, `RemoteSoundMixerFeature` and `RemoteBrightnessFeature`. Non-members can add Plus modules, and operating one opens the paywall for that feature. Sound Mixer and Brightness stream while Customize is selected and holds their sliders (from stored entries) or the gallery is open. Placed control ids are unioned into the Controls subscription (`DashboardFeature.extraSubscriptionControlIDs`). The grid logic (`RemoteCustomizeGridPacker`, ported from `OnlyControlGridPacker`) is a deliberate remote-specific copy, because `OnlyControl` is macOS-only. Drag reordering reuses the shared `Reorderable` target.
```

- [ ] **Step 2: Structural checks**

Run: `Scripts/check-thin-targets.sh`
Expected: exit 0 with no violations.

Run: `find Modules/Sources -name '*.swift' -exec wc -l {} + | awk '$2 != "total" && $1 > 500'`
Expected: no output. If `RemoteAppFeature.swift` is over 500 lines, move code into `+Customize.swift`.

Run: `grep -rnE '\b(print|debugPrint|dump|NSLog)\(' Modules/Sources/OnlyRemoteFeature/Features/Customize Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift`
Expected: no output.

- [ ] **Step 3: Full test run**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test`
Expected: all tests pass. Report any failure that also fails on `main` before this work as pre-existing, separately.

Also confirm the macOS app still builds, since it shares the package:
`xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' build`
Expected: BUILD SUCCEEDED. Only the package manifest changed for the macOS side.

- [ ] **Step 4: Manual QA** (iPhone 17 Pro and iPad Pro 13-inch simulators, light and dark mode; use the review demo or a paired Mac)

1. Fresh launch lands on Customize, which shows the same controls as the Controls tab (seeded) in 4 columns on iPhone portrait and 8 on iPad.
2. Edit: the modules wiggle, a remove badge sits top-left, a size menu sits bottom-right, and long-press drag reorders. Leaving and returning keeps the order, and so does relaunching.
3. Add Controls (+): the sheet lists Controls, Sound Mixer (Plus) and Brightness (Plus). Running apps and displays appear within a few seconds, search filters, and adding keeps the sheet open.
4. Without a subscription (Settings → Debug paywall bypass off), dragging a placed volume or brightness slider opens the paywall titled Sound Mixer or Brightness. App mute opens the Sound Mixer paywall. Control tiles work without a subscription.
5. With a subscription, sliders change the Mac's volume and brightness, and the Sound Mixer and Brightness tabs show the same values.
6. A destructive control (for example Empty Trash) on Customize shows the confirmation alert.
7. Switching Macs in the picker reloads that Mac's layout.
8. Settings → Tabs: hiding Customize moves to Controls, and the tab disappears from the bar.
9. Accessibility: with VoiceOver, edit-mode actions (Remove, Move Earlier, Move Later, sizes) work and sliders are adjustable. Reduce Motion stops the wiggle. Reduce Transparency shows opaque cards. Accessibility text sizes give 2 columns on iPhone.
10. Corrupt the layout file (for example by editing `customize-layout.json` in the simulator's app container) → the banner offers Reset Layout, and the file is untouched until it is tapped.

- [ ] **Step 5: Commit**

```bash
git add ARCHITECTURE.md
git commit -m "docs: describe the OnlyRemote Customize tab

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

## Self-review notes

- **Spec coverage:**

  | Requirement | Task |
  | --- | --- |
  | New Customize tab, first in the bar, hideable, not Plus | Task 8 (Steps 3–6, tests) |
  | Freely place switches, buttons and sliders from other tabs | Tasks 1, 2, 4, 5, 7, 8 |
  | Similar to OnlyControl's grid: sizes, edit mode, gallery, reorder, Reduce Motion | Tasks 1, 7 |
  | Non-subscribers can place Plus modules | Task 5 `editingAddsPlusModulesWithoutAskingForASubscription`; Task 8 `nonSubscribersCanPlaceBrightness…` |
  | Operating a Plus module pops the paywall | Task 8 `nonSubscribersMovingAPlacedVolumeSlider…` and `…OperatingItOpensTheBrightnessPaywall` |
  | Version 1.10.0, marketing version only | Task 10 |
  | TDD (layout model, packer, reducer incl. paywall-on-operate) | Tasks 1, 2, 5, 8 |
  | Persistence per Mac, unreadable never overwritten, demo and in-memory stores | Tasks 3, 5 |
  | Streaming and subscription demand | Tasks 6, 8 |
  | Localization, 20 languages | Task 9 |
  | Thin targets, 500-line cap, logging, ARCHITECTURE.md | Task 11 |
- **Type consistency checked:**
  - `RemoteCustomizeOperation.ownerAction` (Task 8) matches the cases in Task 5.
  - `MacCustomizeLayout.Entry(id:size:title:)` is used the same way in all tests.
  - `RemoteCustomizeCatalogItem(kind:title:icon:)` matches between Tasks 4, 5 and 8.
  - `RemoteCustomizeFeature.LoadResult.missing(seed:)` matches between Task 5's implementation and its tests.
  - `syncCustomizeDemand`, `syncCustomizeSelection` and `refreshCustomizeCatalog` are defined in Task 8 and used only there.
- **Existing test churn is expected only from the new default page** (Task 8 Step 8). All new root effects are gated on `customize.isActive`, `isGalleryPresented` or `isEditing`, and all of these are false in existing tests.

## Open risks

- **`ReorderableForeach` on iPhone:** `onDrag` starts a drag after a long press. Inside a `ScrollView`, a fast vertical swipe still scrolls, which is the intended behavior. If drag feels unreliable on device, the accessibility "Move Earlier/Later" actions remain, and a follow-up can add a drag gesture tuned for iOS.
- **Display IDs (`CGDirectDisplayID`) can change** when external displays are reconnected. Such a module shows "Disconnected" with its saved title, and the user re-adds the display. This is the same trade-off OnlyControl avoided by using a single brightness module. Per-display modules were chosen here because OnlyRemote's Brightness tab is per display.
- **Square cells at 76 pt minimum** make `.wide` slider cards about 81 pt tall on iPhone. Very large non-accessibility Dynamic Type sizes (xxxLarge) may truncate slider labels, which `RemoteMixerSlider` limits to two lines. Accessibility sizes switch to 150 pt cells.
