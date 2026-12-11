# OnlyRemote Customize: System Status and Agent Usage Modules Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On OnlyRemote's Customize tab, users can also place System Status modules (CPU, GPU, Memory, Disk, Network) and Agent Usage modules (Codex, Claude). This mirrors OnlyControl on macOS (`OnlyControlModuleKind.systemStatus` / `.agentUsage`).

**Architecture:**
- **Two new module kinds.** `RemoteCustomizeModuleKind` gains `.systemStatus(SystemMonitorMetric)` (id `status.<metric>`) and `.agentUsage(RemoteCustomizeAgent)` (id `usage.codex` / `usage.claude`). They live in two new free gallery categories, "System Status" and "Agent Usage". The gallery always offers all five metrics and both agents.
- **The source tabs keep the behavior and the data.**
  - A placed status module renders a pure `RemoteCustomizeStatusPresentation` built from `RemoteSystemMonitorFeature.State`.
  - A placed usage module renders a pure `RemoteCustomizeUsagePresentation` built from `RemoteCodexUsageFeature.State` or `RemoteClaudeUsageFeature.State`.
  - Tapping a usage module emits `.agentUsageRefreshTapped(agent)`. The root forwards that to the tab's own `.refreshTapped`.
- **Streaming and fetching follow demand.**
  - New root predicates (`systemMonitorShouldBeVisible`, `codexUsageShouldBeVisible`, `claudeUsageShouldBeVisible`) extend "the tab is selected" with "Customize is selected and holds such a module". Both also require the app to be in the foreground.
  - Page selection and scene-phase changes keep sending these tabs' `visibilityChanged` unconditionally, now with the new predicate. `syncCustomizeDemand` sends it only on change.

**Tech Stack:** Swift 6, SwiftUI (iOS 18+, iPhone and iPad), TCA with `TestStore`, Swift Testing, Liquid Glass behind `#available(iOS 26, *)`, String Catalog (`OnlySwitchRemote/Localizable.xcstrings`).

## Handoff implementation progress (2026-12-11)

- [x] Tasks 1–6 implementation: agent IDs, status/usage presentations, responsive module views, gallery, demand, source-tab operations, root visibility and all 20-language entries.
- [x] Focused regression tests extended without weakening existing assertions.
- [x] Architecture documentation updated; thin-target check, Swift source file limits and `git diff --check` pass.
- [x] Final full iOS regression run: **812 tests in 54 suites passed** on iPhone 17 Pro / iOS 26.5 (`OnlyRemoteFeatureTests`). The first full run had 810 tests and one localization metadata failure; corrected below.
- [x] macOS and iPhone Debug builds succeeded; installed on Bo’s iPhone 16 Pro. Launch was denied because the phone is locked; opening the app after unlocking remains manual.
- [ ] Full runtime/manual QA checklist below. Simulator demo screenshot confirmed clear control text with the glass fix in light mode. The demo banner covers the navigation toolbar, preventing reliable editing through coordinate-based UI automation; new module layout, dark mode and VoiceOver still need hands-on verification.
- [x] Independent review completed and findings resolved. Glass fix committed as `08364bee`; feature and regression tests committed as `f028bfb1`.

Implementation deviations and review fixes:

- The planned localization insertion script popped `pending[0]` on the right-hand side before evaluating the assignment target, causing an `IndexError`. Execution uses a temporary key before insertion. Existing translations are preserved.
- The newly written `@MainActor` integration-test suite's immutable Sendable snapshot fixtures are explicitly `nonisolated`, allowing async dependency closures to read them under Swift 6. Assertions are unchanged.
- Added a network-rate formatting regression and saturating conversion for finite values at/above `Int64.max`; malformed/extreme remote values cannot trap during presentation.
- Final review added `isRefreshing` from the source reducer, preserving existing readings while displaying a spinner. Refresh-failure warnings now appear in both small and wide cards independently of the optional header. VoiceOver announces loading/stale status using existing localized strings. Both agents have focused regression coverage.
- Compact System Status unavailable cards visibly show “Unavailable”; compact Agent Usage failures visibly show their source tab's error title.
- Existing `Mac Disconnected` English localization metadata was `new`; the expanded localization regression requires `translated`, so the unchanged English value is now marked translated.
- Post-merge review (`bc07b78a`): switching between Customize and a source tab whose data its modules already keep live no longer resends `visibilityChanged(true)`, so it neither re-requests System Monitor streaming nor re-fetches usage (supersedes the side effect noted in design decision 1). All other page and scene transitions still send unconditionally.
- The pre-existing glass fix in `RemoteCustomizeModuleSurface.swift`, Stream Deck manifest and `Styled/` were preserved; no commits made by the implementation worker.

## Global Constraints

- User request (translated): "On the OnlyRemote Customize tab, users should also be able to place System Status modules (like CPU) and Agent Usage modules (Codex / Claude usage), mirroring OnlyControl on macOS."
- The new modules are **free**: `plusFeature == nil`. They never show a Plus badge, never open the paywall, and never trigger `.plusAccess(.refresh)`.
- Persistence ids are a frozen contract and use the same format as OnlyControl on macOS:
  - `status.cpu`, `status.gpu`, `status.memory`, `status.disk`, `status.network` (the `SystemMonitorMetric` raw values).
  - `usage.codex`, `usage.claude`.
  - Older builds already keep unknown ids in `customize-layout.json` and do not render them. Do not change `MacCustomizeLayout.currentVersion`.
- Sizes. No new size is added, and the first entry of each list is the default:
  - System Status: `[.small, .wide]` (default small).
  - Agent Usage: `[.wide, .small]` (default wide).
- Gallery order is `RemoteCustomizeModuleCategory.allCases`: controls, soundMixer, brightness, systemStatus, agentUsage.
  - Metrics appear in `SystemMonitorMetric.allCases` order.
  - Agents appear as Codex, then Claude.
- Live data:
  - Status modules make System Monitor stream only while Customize is selected, holds at least one status module (from stored entries), and the app is in the foreground.
  - Usage modules make the matching agent fetch under the same conditions, per agent.
  - The open gallery creates no demand.
  - Leaving the page or going to the background stops streaming and cancels in-flight fetches.
  - The System Monitor, Codex Usage and Claude Usage tabs behave exactly as before.
- Operating:
  - Tapping an Agent Usage module refreshes that agent through its own tab's `.refreshTapped`. This is blocked in edit mode by the existing `moduleOperated` guard.
  - System Status modules are read-only: they are not buttons and do nothing on tap.
- Older Macs:
  - A status module shows the System Monitor's `availabilityMessage` (wide size) or "Unavailable" (small size).
  - A usage module shows its tab's error title, for example "Update OnlySwitch" when the Mac returns `upgradeRequired`.
- All code goes in `Modules/Sources/OnlyRemoteFeature`. Do not import `OnlyControl`, which is macOS-only. The ring is a remote copy of `OnlyControlUsageRing`.
- No Swift source file may exceed 500 lines (test files are exempt). `App/RemoteAppFeature.swift` (443 lines) is **not** modified.
- Business logic stays out of views. Status text, formatting, thresholds, loading/unavailable state and accessibility values come from the two pure presentation structs, and those structs are unit-tested.
- SwiftUI rules (doc/skills/swiftui-pro):
  - Use separate `View` structs, not computed `some View` properties, in the new files.
  - Use `foregroundStyle`, `Text(verbatim:)` for already-localized strings, and `.accessibilityHidden(true)` on decorative images.
  - No `GeometryReader`, no `AnyView`, no `UIScreen.main`.
  - Respect Reduce Motion: no ring animation. Respect Reduce Transparency through the existing `RemoteCustomizeModuleSurface`.
  - Support Dynamic Type: text styles and `@ScaledMetric`; accessibility sizes already switch to 150 pt cells.
  - Every new view file ends with a `#Preview`.
- Concurrency: the new types are value types marked `Sendable`. No new effects, `Task`, or `@unchecked Sendable`. The existing reducers own all async work.
- Logging: none is needed. No `print`, `debugPrint`, `dump` or `NSLog`.
- Testing (doc/skills/swift-testing-pro):
  - Swift Testing `struct` suites with `@Test`. No XCTest and no `test` prefix.
  - Write `#expect(x == false)`, not `#expect(!x)`. Use `try #require`.
  - Fixtures are private to each file.
  - Never weaken an existing assertion. Update it to the new, exact expectation.
- Localization: every new user-facing key goes into `OnlySwitchRemote/Localizable.xcstrings` by hand with `"extractionState" : "manual"` and a `translated` value in all 20 languages: cs, de, en, es, fil, fr, hr, it, ja, ko, nl, pl, pt-BR, ru, sk, so, tr, uk, zh-Hans, zh-Hant. Never remove stale strings.
- Do **not** touch or revert the uncommitted change in `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeModuleSurface.swift` (the glass fix). It will be committed separately. Never stage it, `StreamDeck/com.jacklandrin.onlyswitch.sdPlugin/manifest.json`, or `Styled/`.
- Git: commit directly on `main` and stage files explicitly by path. Every commit message ends with exactly:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
- Commands (run from the repo root `/Users/boliu/Developer/OnlySwitch`):
  - Suite: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/<Suite>`
  - Build: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' build`
  - If the destination is missing, run `xcrun simctl list devices available` and pick any iOS 26.x iPhone.
  - `swift test` in `Modules/` does not work (ARCHITECTURE.md).

---

## Background facts (verified in code)

`M/` = `Modules/Sources/OnlyRemoteFeature/`, `T/` = `Modules/Tests/OnlyRemoteFeatureTests/`.

| Topic | Fact | Location |
| --- | --- | --- |
| Module kinds | `RemoteCustomizeModuleKind` has the cases `control`, `systemVolume`, `appVolume`, `brightness`, with `persistentID`, `category`, `plusFeature`, `allowedSizes` (first = default) and `clampedSize`. `RemoteCustomizeModuleCategory` has `controls`, `soundMixer`, `brightness` and is `CaseIterable`. | `M/Features/Customize/RemoteCustomizeModuleKind.swift` |
| Exhaustive switches over kind/category | `RemoteCustomizeModuleView.body` (kind), `RemoteCustomizeModuleCategory.title` (category). | `M/Features/Customize/Views/RemoteCustomizeModuleView.swift`, `.../Views/RemoteCustomizeTitles.swift` |
| Catalog | `RemoteCustomizeCatalog.init(descriptors:soundMixer:brightness:)` builds items. `sections(excluding:query:)` groups them by `allCases`. `RemoteCustomizeCatalogItem(kind:title:icon:)` takes `icon: RemoteControlDescriptor.Icon` (`.systemSymbol` / `.png`). | `M/Features/Customize/RemoteCustomizeCatalog.swift` |
| Gallery row icon | `ControlTileIconView(icon:isShortcut:tint:)` inside `RemoteCustomizeGalleryView`. | `M/Features/Customize/Views/RemoteCustomizeGalleryView.swift` |
| Demand | `RemoteCustomizeFeature.State.demandsSoundMixer/demandsBrightness` (stored modules or open gallery). `syncCustomizeDemand` merges `soundMixerVisibility` and `brightnessVisibility` (guarded) and the extra control subscriptions. It runs for every Customize action except `.task` (merged there) and `.delegate`. | `M/Features/Customize/RemoteCustomizeFeature.swift`, `M/App/RemoteAppFeature+Customize.swift` |
| Operations | `RemoteCustomizeOperation` → `ownerAction` → owning tab action. `moduleOperated` is ignored while `isEditing`. | `M/Features/Customize/RemoteCustomizeOperation.swift`, `M/App/RemoteAppFeature+Customize.swift` |
| System Monitor | `RemoteSystemMonitorFeature.State`: `selectedMacID`, `connectionState`, `isVisible`, `isStreaming`, `snapshot: SystemMonitorSnapshot?`, `availabilityMessage: String?`. `visibilityChanged(true)` starts `setSystemMonitorStreaming(true)` if authenticated. `(false)` stops it. Snapshots are accepted only while visible. Older Macs get `availabilityMessage = "This Mac needs a newer OnlySwitch version to share System Monitor."`. | `M/Features/SystemMonitor/RemoteSystemMonitorFeature.swift` |
| Monitor visibility today | Sent **unconditionally** in `reducePageSelected` (`page == .systemMonitor && isForegrounded`). In `reduceScenePhaseChanged`: `false` if backgrounded and visible, `true` if foregrounded on `.systemMonitor`. Events are forwarded only while `systemMonitor.isVisible`. | `M/App/RemoteAppFeature+Navigation.swift:66-69,96`, `M/App/RemoteAppFeature+Sync.swift:113` |
| Codex/Claude | `visibilityChanged(true)` loads (needs `selectedMacID` and `authenticatedSessionID`; with a Mac but no session it sets `error = .disconnected`). `(false)` cancels. `refreshTapped` loads (only while visible). `contextChanged` is sent by the root on every page. State: `snapshot`, `isLoading`, `error` (`RemoteCodexUsageErrorPresentation` / `RemoteClaudeUsageErrorPresentation`, each with `title`). Claude also has `isStale`. | `M/Features/CodexUsage/RemoteCodexUsageFeature.swift`, `M/Features/ClaudeUsage/RemoteClaudeUsageFeature.swift` |
| Usage visibility today | Sent **unconditionally** in `reducePageSelected` and `reduceScenePhaseChanged` (`foregrounded && selectedPage == .codexUsage/.claudeUsage`). Many exhaustive tests receive these exact actions in this order (systemMonitor, then the visibility helpers, then codex, then claude), for example `T/RemoteAppFeatureTests.swift:124-174,662-731`, `T/RemoteCodexUsageFeatureTests.swift:205-209`, `T/RemoteClaudeUsageFeatureTests.swift:166-168`. | `M/App/RemoteAppFeature+Navigation.swift:75-76,101` |
| DTOs | `SystemMonitorSnapshot`: `cpuUsage`, `cpuTemperatureCelsius`, `gpuUsage`, `gpuTemperatureCelsius` (`MetricAvailability<Double>`), `memory: MetricAvailability<SystemMonitorMemory>` (`usage`, `usedBytes`, `totalBytes`), `disks: [SystemMonitorDisk]` (`usage`, `usedBytes`, `totalBytes`), `network: MetricAvailability<SystemMonitorNetwork>` (`downloadBytesPerSecond`, `uploadBytesPerSecond`). Codex/Claude snapshots: `session`/`weekly` with `remainingPercent` (clamped 0…100) and `resetAt`. | `Modules/Sources/RemoteCore/SystemMonitorModels.swift`, `CodexUsageModels.swift`, `ClaudeUsageModels.swift` |
| Metric symbols | cpu `cpu`, gpu `rectangle.3.group`, memory `memorychip`, disk `internaldrive`, network `network` (private in the System Monitor view). | `M/Features/SystemMonitor/RemoteSystemMonitorView.swift:316-324` |
| Logos | `RemoteCodexUsagePresentation.tabImageName` = `"openai_logo"`, `RemoteClaudeUsagePresentation.tabImageName` = `"claude_logo"`. These are template images in `OnlySwitchRemote/Assets.xcassets`, loaded with `Image(name)`. | `M/Features/*Usage/*Presentation.swift`, `M/Features/Navigation/RemoteAppPageIcon.swift` |
| macOS reference | `SystemStatusModuleView`: ring + title when small, network shows ↓/↑ rates, red at ≥ 90%, per-metric tints (cpu/gpu accent, memory mint, disk orange, network blue). `AgentUsageModuleView`: small is a ring of the session's remaining %; wide shows two compact bars ("Session (5-hour)", "Weekly"); red under 20%; key `"%@ %@%% left"`. | `Modules/Sources/AppFeature/Features/OnlyControl/Modules/*.swift`, `Modules/Sources/OnlyControl/Views/OnlyControlUsageRing.swift` |
| Localization | Already in the remote catalog: "CPU", "GPU", "Memory", "Disk", "Network", "Download", "Upload", "Session (5-hour)", "Weekly", "Codex", "Claude", "Unavailable", "Refresh", "Mac Disconnected". Missing: "System Status", "Agent Usage" and "%@ %@%% left" (all three are translated in all 20 languages in the macOS catalog `Localization/Localizable.xcstrings`), and "Loading" (in neither catalog). `RemoteCustomizeStrings.keys` and `RemoteCustomizeLocalizationTests.newKeys` enforce translations. | `OnlySwitchRemote/Localizable.xcstrings`, `M/Features/Customize/RemoteCustomizeStrings.swift`, `T/RemoteCustomizeLocalizationTests.swift` |

## Design decisions

1. **Visibility: predicates plus two send styles.** Existing exhaustive tests pin the unconditional `systemMonitor`/`codexUsage`/`claudeUsage` `visibilityChanged` sends on page selection and scene-phase changes. Those tests must keep passing unchanged.
   - Those two paths keep the unconditional send. Only the Bool changes to the new predicate, which is identical for every page except `.customize`.
   - `syncCustomizeDemand`, which runs when the placed modules change without a page change, uses new guarded helpers that send only on change, like `soundMixerVisibility`.
   - As a side effect, showing a tab that is already visible re-sends `true`. That re-fetches usage or re-requests streaming, which is the tabs' existing behavior on page selection.
2. **No gallery demand for the new kinds.** The gallery offers them without any live data, so opening it must not start streaming or fetching.
3. **Status modules are not buttons.** OnlyControl's "Show Details" opens a macOS popover. OnlyRemote has no equivalent, and navigating to another tab from a module is out of scope. The module is one accessibility element (label = metric name, value = reading).
4. **Usage modules are buttons that refresh.** They forward `.refreshTapped` to the owning tab. `refreshTapped` loads only while the tab state is visible, and placed modules make it visible.
5. **Status thresholds and tints come from macOS.** Red at ≥ 90 % usage. Usage windows turn red below 20 % left. The percentage text is always shown, so color is never the only signal.
6. **"Loading" is the only brand-new key.** It is the accessibility value while data is pending. The other three new keys are copied from the macOS catalog together with their existing translations.
7. **Usage window text uses interpolation.** `String(localized: "\(title) \(percent)% left")`, where both arguments are `String`, resolves to the catalog key `"%@ %@%% left"`. Do not use `String(format:)` or an `Int` argument, because an `Int` would produce the key `%lld`.

## File structure

Create:
- `M/Features/Customize/RemoteCustomizeAgent.swift`: `RemoteCustomizeAgent` (codex, claude), with `title` and `imageName`.
- `M/Features/Customize/RemoteCustomizeStatusPresentation.swift`: pure status presentation, metric titles and symbols, and formatters.
- `M/Features/Customize/RemoteCustomizeUsagePresentation.swift`: pure usage presentation.
- `M/Features/Customize/Views/RemoteCustomizeUsageRing.swift`: remote copy of `OnlyControlUsageRing`.
- `M/Features/Customize/Views/RemoteCustomizeStatusModule.swift`: status module view (small/wide).
- `M/Features/Customize/Views/RemoteCustomizeUsageModule.swift`: usage module view (small/wide) and agent logo.
- `T/RemoteCustomizeStatusPresentationTests.swift`
- `T/RemoteCustomizeUsagePresentationTests.swift`
- `T/RemoteAppFeatureCustomizeStatusUsageTests.swift`

Modify:
- `M/Features/Customize/RemoteCustomizeModuleKind.swift`: new category cases and kinds; ids, sizes, `brandImageName`.
- `M/Features/Customize/Views/RemoteCustomizeTitles.swift`: category titles.
- `M/Features/Customize/RemoteCustomizeCatalog.swift`: always-offered status and usage items.
- `M/Features/Customize/Views/RemoteCustomizeGalleryView.swift`: brand logo for agent rows.
- `M/Features/Customize/RemoteCustomizeFeature.swift`: `demandsSystemMonitor/CodexUsage/ClaudeUsage`.
- `M/Features/Customize/RemoteCustomizeOperation.swift`: `.agentUsageRefreshTapped`.
- `M/Features/Customize/Views/RemoteCustomizeModuleView.swift`, `.../Views/RemoteCustomizeView.swift`, `M/Features/Navigation/RemotePageContent.swift`: pass the three extra stores and render the new kinds.
- `M/App/RemoteAppFeature+Customize.swift`: `ownerAction` and `syncCustomizeDemand`.
- `M/App/RemoteAppFeature+Sync.swift`: predicates and guarded helpers.
- `M/App/RemoteAppFeature+Navigation.swift`: use the predicates.
- `M/Features/Customize/RemoteCustomizeStrings.swift`, `OnlySwitchRemote/Localizable.xcstrings`, `T/RemoteCustomizeLocalizationTests.swift`.
- `T/RemoteCustomizeModuleKindTests.swift`, `T/RemoteCustomizeCatalogTests.swift`, `T/RemoteCustomizeFeatureTests.swift`, `T/RemoteAppFeatureCustomizeTests.swift`.
- `ARCHITECTURE.md` (Customize paragraph).

Not modified: `RemoteCustomizeModuleSurface.swift` (pending uncommitted fix), `App/RemoteAppFeature.swift`, the System Monitor / Codex / Claude reducers.

---

### Task 1: Agent enum and status presentation (pure)

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeAgent.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStatusPresentation.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeStatusPresentationTests.swift`

**Interfaces:**
- Consumes: `RemoteSystemMonitorFeature.State`, `SystemMonitorMetric`, `SystemMonitorSnapshot` (RemoteCore), `RemoteCodexUsagePresentation.tabImageName`, `RemoteClaudeUsagePresentation.tabImageName`.
- Produces:
  - `enum RemoteCustomizeAgent: String, CaseIterable, Hashable, Sendable { case codex, claude }` with `var title: String` and `var imageName: String`.
  - `struct RemoteCustomizeStatusPresentation: Equatable, Sendable` with `metric`, `content: Content`, `init(metric:content:)`, `init(metric:state:)`, and computed `title`, `symbol`, `isCritical`, `percentText: String?`, `ringText: String?`, `accessibilityValue: String`.
  - `enum Content { case loading; case unavailable(message: String?); case usage(fraction: Double, detail: String?); case network(download: String, upload: String) }`.
  - Static helpers `title(for:)`, `symbol(for:)`, `temperature(_:)`, `bytes(_:style:)`, `rate(_:)`.

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeStatusPresentationTests.swift`:

```swift
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeStatusPresentationTests {
    private func monitor(
        _ snapshot: SystemMonitorSnapshot?,
        connection: DashboardFeature.ConnectionState = .authenticated,
        message: String? = nil
    ) -> RemoteSystemMonitorFeature.State {
        var state = RemoteSystemMonitorFeature.State()
        state.connectionState = connection
        state.snapshot = snapshot
        state.availabilityMessage = message
        return state
    }

    private static let percent = FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0))

    @Test(arguments: SystemMonitorMetric.allCases)
    func loadsUntilTheFirstSnapshotWhileConnecting(metric: SystemMonitorMetric) {
        #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil)).content == .loading)
        #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil, connection: .connecting)).content == .loading)
        for connection in [DashboardFeature.ConnectionState.idle, .offline(nil), .revoked] {
            let offline = RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil, connection: connection))
            #expect(offline.content == .unavailable(message: nil))
            #expect(offline.accessibilityValue == String(localized: "Unavailable"))
        }
        #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil)).accessibilityValue == String(localized: "Loading"))
    }

    @Test func anOlderMacShowsTheMonitorsAvailabilityMessageEvenWithAStaleSnapshot() {
        let message = "This Mac needs a newer OnlySwitch version to share System Monitor."
        let snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.5))
        let presentation = RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(snapshot, message: message))
        #expect(presentation.content == .unavailable(message: message))
        #expect(presentation.accessibilityValue == message)
    }

    @Test func cpuShowsUsageAndTemperature() {
        let snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.42), cpuTemperatureCelsius: .available(54.4))
        let presentation = RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(snapshot))
        let temperature = RemoteCustomizeStatusPresentation.temperature(54.4)
        #expect(presentation.content == .usage(fraction: 0.42, detail: temperature))
        #expect(presentation.ringText == 42.formatted())
        #expect(presentation.percentText == 0.42.formatted(Self.percent))
        #expect(presentation.accessibilityValue == "\(0.42.formatted(Self.percent)), \(temperature)")
        #expect(presentation.isCritical == false)
        #expect(presentation.title == "CPU")
        #expect(presentation.symbol == "cpu")
    }

    @Test func gpuWithoutATemperatureHasNoDetail() {
        let snapshot = SystemMonitorSnapshot(timestamp: .now, gpuUsage: .available(0.9))
        let presentation = RemoteCustomizeStatusPresentation(metric: .gpu, state: monitor(snapshot))
        #expect(presentation.content == .usage(fraction: 0.9, detail: nil))
        #expect(presentation.isCritical)
        #expect(presentation.accessibilityValue == 0.9.formatted(Self.percent))
    }

    @Test func usageIsClampedAndNonFiniteOrMissingValuesAreUnavailable() {
        let high = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(1.3))
        #expect(RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(high)).content == .usage(fraction: 1, detail: nil))
        let nan = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(.nan))
        #expect(RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(nan)).content == .unavailable(message: nil))
        let empty = SystemMonitorSnapshot(timestamp: .now)
        for metric in SystemMonitorMetric.allCases {
            #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(empty)).content == .unavailable(message: nil))
        }
    }

    @Test func memoryAndDiskShowUsedOverTotal() {
        let memory = SystemMonitorMemory(totalBytes: 16_000_000_000, usedBytes: 4_000_000_000)
        let disk = SystemMonitorDisk(id: "disk1", name: "Macintosh HD", totalBytes: 1_000_000_000_000, usedBytes: 250_000_000_000)
        let snapshot = SystemMonitorSnapshot(timestamp: .now, memory: .available(memory), disks: [disk])
        let memoryDetail = "\(RemoteCustomizeStatusPresentation.bytes(4_000_000_000, style: .memory)) / \(RemoteCustomizeStatusPresentation.bytes(16_000_000_000, style: .memory))"
        let diskDetail = "\(RemoteCustomizeStatusPresentation.bytes(250_000_000_000, style: .file)) / \(RemoteCustomizeStatusPresentation.bytes(1_000_000_000_000, style: .file))"
        #expect(RemoteCustomizeStatusPresentation(metric: .memory, state: monitor(snapshot)).content == .usage(fraction: 0.25, detail: memoryDetail))
        #expect(RemoteCustomizeStatusPresentation(metric: .disk, state: monitor(snapshot)).content == .usage(fraction: 0.25, detail: diskDetail))
    }

    @Test func networkShowsDownloadAndUploadRates() {
        let network = SystemMonitorNetwork(totalDownloadedBytes: 0, totalUploadedBytes: 0, downloadBytesPerSecond: 1_500_000, uploadBytesPerSecond: 20_000)
        let snapshot = SystemMonitorSnapshot(timestamp: .now, network: .available(network))
        let presentation = RemoteCustomizeStatusPresentation(metric: .network, state: monitor(snapshot))
        let down = RemoteCustomizeStatusPresentation.rate(1_500_000)
        let up = RemoteCustomizeStatusPresentation.rate(20_000)
        #expect(presentation.content == .network(download: down, upload: up))
        #expect(presentation.ringText == nil)
        #expect(presentation.isCritical == false)
        #expect(presentation.accessibilityValue == "\(String(localized: "Download")) \(down), \(String(localized: "Upload")) \(up)")
    }

    @Test func titlesAndSymbolsMatchTheSystemMonitorTab() {
        #expect(SystemMonitorMetric.allCases.map(RemoteCustomizeStatusPresentation.title(for:)) == ["CPU", "GPU", "Memory", "Disk", "Network"])
        #expect(SystemMonitorMetric.allCases.map(RemoteCustomizeStatusPresentation.symbol(for:)) == [
            "cpu", "rectangle.3.group", "memorychip", "internaldrive", "network",
        ])
    }

    @Test func agentsKeepTheirPersistedRawValuesAndLogos() {
        // Persistence contract (`usage.<rawValue>`); never rename.
        #expect(RemoteCustomizeAgent.allCases.map(\.rawValue) == ["codex", "claude"])
        #expect(RemoteCustomizeAgent.allCases.map(\.title) == ["Codex", "Claude"])
        #expect(RemoteCustomizeAgent.allCases.map(\.imageName) == ["openai_logo", "claude_logo"])
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeStatusPresentationTests`
Expected: build failure, "cannot find 'RemoteCustomizeStatusPresentation' in scope".

- [ ] **Step 3: Implement `RemoteCustomizeAgent`**

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeAgent.swift`:

```swift
import Foundation

/// The coding agent an Agent Usage module reports on.
/// Raw values are part of the persisted `usage.<rawValue>` ids (same as OnlyControl on macOS); never rename.
enum RemoteCustomizeAgent: String, CaseIterable, Hashable, Sendable {
    case codex, claude

    var title: String {
        switch self {
        case .codex: String(localized: "Codex")
        case .claude: String(localized: "Claude")
        }
    }

    /// Template brand logo shared with the Codex and Claude Usage tabs.
    var imageName: String {
        switch self {
        case .codex: RemoteCodexUsagePresentation.tabImageName
        case .claude: RemoteClaudeUsagePresentation.tabImageName
        }
    }
}
```

- [ ] **Step 4: Implement `RemoteCustomizeStatusPresentation`**

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStatusPresentation.swift`:

```swift
import Foundation
import RemoteCore

/// What a placed System Status module shows, derived from the System Monitor tab's state.
struct RemoteCustomizeStatusPresentation: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case loading
        /// `message` explains why when the Mac says so (for example an older OnlySwitch).
        case unavailable(message: String?)
        /// `fraction` is 0...1. `detail` is a secondary reading: temperature or "used / total".
        case usage(fraction: Double, detail: String?)
        case network(download: String, upload: String)
    }

    var metric: SystemMonitorMetric
    var content: Content

    init(metric: SystemMonitorMetric, content: Content) {
        self.metric = metric
        self.content = content
    }

    init(metric: SystemMonitorMetric, state: RemoteSystemMonitorFeature.State) {
        self.metric = metric
        if let message = state.availabilityMessage {
            content = .unavailable(message: message)
        } else if let snapshot = state.snapshot {
            content = Self.content(for: metric, snapshot: snapshot)
        } else {
            switch state.connectionState {
            case .authenticated, .connecting: content = .loading
            case .idle, .offline, .revoked: content = .unavailable(message: nil)
            }
        }
    }

    var title: String { Self.title(for: metric) }
    var symbol: String { Self.symbol(for: metric) }

    /// Nearly saturated; the module turns red, as in OnlyControl.
    var isCritical: Bool {
        if case let .usage(fraction, _) = content { return fraction >= 0.9 }
        return false
    }

    var percentText: String? {
        guard case let .usage(fraction, _) = content else { return nil }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// The number inside the ring; the ring itself conveys "percent".
    var ringText: String? {
        guard case let .usage(fraction, _) = content else { return nil }
        return Int((fraction * 100).rounded()).formatted()
    }

    var accessibilityValue: String {
        switch content {
        case .loading:
            String(localized: "Loading")
        case let .unavailable(message):
            message ?? String(localized: "Unavailable")
        case let .usage(_, detail):
            [percentText, detail].compactMap { $0 }.joined(separator: ", ")
        case let .network(download, upload):
            "\(String(localized: "Download")) \(download), \(String(localized: "Upload")) \(upload)"
        }
    }

    static func title(for metric: SystemMonitorMetric) -> String {
        switch metric {
        case .cpu: String(localized: "CPU")
        case .gpu: String(localized: "GPU")
        case .memory: String(localized: "Memory")
        case .disk: String(localized: "Disk")
        case .network: String(localized: "Network")
        }
    }

    /// Same symbols as the System Monitor tab.
    static func symbol(for metric: SystemMonitorMetric) -> String {
        switch metric {
        case .cpu: "cpu"
        case .gpu: "rectangle.3.group"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        }
    }

    static func temperature(_ celsius: Double) -> String {
        "\(celsius.formatted(.number.precision(.fractionLength(0)))) °C"
    }

    static func bytes(_ value: UInt64, style: ByteCountFormatter.CountStyle) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: style)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let value = bytesPerSecond.isFinite ? max(bytesPerSecond, 0) : 0
        return "\(ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file))/s"
    }

    private static func content(for metric: SystemMonitorMetric, snapshot: SystemMonitorSnapshot) -> Content {
        switch metric {
        case .cpu:
            usage(snapshot.cpuUsage.value, detail: snapshot.cpuTemperatureCelsius.value.map(temperature))
        case .gpu:
            usage(snapshot.gpuUsage.value, detail: snapshot.gpuTemperatureCelsius.value.map(temperature))
        case .memory:
            snapshot.memory.value.map {
                usage($0.usage, detail: "\(bytes($0.usedBytes, style: .memory)) / \(bytes($0.totalBytes, style: .memory))")
            } ?? .unavailable(message: nil)
        case .disk:
            snapshot.disks.first.map {
                usage($0.usage, detail: "\(bytes($0.usedBytes, style: .file)) / \(bytes($0.totalBytes, style: .file))")
            } ?? .unavailable(message: nil)
        case .network:
            snapshot.network.value.map {
                .network(download: rate($0.downloadBytesPerSecond), upload: rate($0.uploadBytesPerSecond))
            } ?? .unavailable(message: nil)
        }
    }

    private static func usage(_ value: Double?, detail: String?) -> Content {
        guard let value, value.isFinite else { return .unavailable(message: nil) }
        return .usage(fraction: min(max(value, 0), 1), detail: detail)
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeStatusPresentationTests`
Expected: all tests pass. "Loading" is not in the catalog until Task 6. `String(localized:)` falls back to the key, so the equality still holds.

- [ ] **Step 6: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeAgent.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStatusPresentation.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeStatusPresentationTests.swift
git commit -m "OnlyRemote Customize: add System Status presentation and agent model

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Usage presentation (pure)

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeUsagePresentation.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeUsagePresentationTests.swift`

**Interfaces:**
- Consumes: `RemoteCustomizeAgent` (Task 1), `RemoteCodexUsageFeature.State`, `RemoteClaudeUsageFeature.State`.
- Produces:
  - `struct RemoteCustomizeUsagePresentation: Equatable, Sendable` with the fields `agent`, `session: Window?`, `weekly: Window?`, `status: Status` and `isStale: Bool`; the computed `title` and `accessibilityValue`; and the static `codex(_:)`, `claude(_:)` and `windowText(_:_:)`.
  - `struct Window: Equatable, Sendable { var remainingPercent: Int; var resetAt: Date?; var fraction: Double; var isLow: Bool }`.
  - `enum Status: Equatable, Sendable { case ready, loading, failed(title: String) }`.

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeUsagePresentationTests.swift`:

```swift
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeUsagePresentationTests {
    private static let reset = Date(timeIntervalSince1970: 1_800_000_000)

    private static func codexSnapshot(session: Int?, weekly: Int?) -> RemoteCodexUsageSnapshot {
        .init(account: .init(email: nil, plan: nil),
              session: session.map { .init(remainingPercent: $0, resetAt: reset) },
              weekly: weekly.map { .init(remainingPercent: $0, resetAt: nil) },
              resetCredits: .unavailable, creditBalance: .unavailable, source: .oauth,
              fetchedAt: Date(timeIntervalSince1970: 0), activity: nil)
    }

    private static func claudeSnapshot(session: Int?, weekly: Int?) -> RemoteClaudeUsageSnapshot {
        .init(account: .init(email: nil, plan: nil),
              session: session.map { .init(remainingPercent: $0, resetAt: reset) },
              weekly: weekly.map { .init(remainingPercent: $0, resetAt: nil) },
              models: [], extraUsage: nil, fetchedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func loadsBeforeTheFirstResponse() {
        #expect(RemoteCustomizeUsagePresentation.codex(.init()).status == .loading)
        var loading = RemoteCodexUsageFeature.State()
        loading.isLoading = true
        let presentation = RemoteCustomizeUsagePresentation.codex(loading)
        #expect(presentation.status == .loading)
        #expect(presentation.accessibilityValue == String(localized: "Loading"))
        #expect(RemoteCustomizeUsagePresentation.claude(.init()).status == .loading)
    }

    @Test func aSnapshotShowsBothWindows() {
        var state = RemoteCodexUsageFeature.State()
        state.snapshot = Self.codexSnapshot(session: 73, weekly: 40)
        let presentation = RemoteCustomizeUsagePresentation.codex(state)
        #expect(presentation.status == .ready)
        #expect(presentation.agent == .codex)
        #expect(presentation.title == "Codex")
        #expect(presentation.session == .init(remainingPercent: 73, resetAt: Self.reset))
        #expect(presentation.weekly == .init(remainingPercent: 40, resetAt: nil))
        #expect(presentation.isStale == false)
        let session = RemoteCustomizeUsagePresentation.windowText(String(localized: "Session (5-hour)"), .init(remainingPercent: 73, resetAt: nil))
        let weekly = RemoteCustomizeUsagePresentation.windowText(String(localized: "Weekly"), .init(remainingPercent: 40, resetAt: nil))
        #expect(session == "Session (5-hour) 73% left")
        #expect(presentation.accessibilityValue == "\(session), \(weekly)")
    }

    @Test func aMissingWindowIsLeftOutAndNoWindowsReadsUnavailable() {
        var state = RemoteClaudeUsageFeature.State()
        state.snapshot = Self.claudeSnapshot(session: nil, weekly: 5)
        let weeklyOnly = RemoteCustomizeUsagePresentation.claude(state)
        #expect(weeklyOnly.session == nil)
        #expect(weeklyOnly.accessibilityValue == RemoteCustomizeUsagePresentation.windowText(String(localized: "Weekly"), .init(remainingPercent: 5, resetAt: nil)))
        state.snapshot = Self.claudeSnapshot(session: nil, weekly: nil)
        #expect(RemoteCustomizeUsagePresentation.claude(state).accessibilityValue == String(localized: "Unavailable"))
    }

    @Test func anErrorWithoutDataShowsTheTabsErrorTitle() {
        var codex = RemoteCodexUsageFeature.State()
        codex.error = .upgradeRequired
        #expect(RemoteCustomizeUsagePresentation.codex(codex).status == .failed(title: RemoteCodexUsageErrorPresentation.upgradeRequired.title))
        #expect(RemoteCustomizeUsagePresentation.codex(codex).accessibilityValue == RemoteCodexUsageErrorPresentation.upgradeRequired.title)
        var claude = RemoteClaudeUsageFeature.State()
        claude.error = .disconnected
        #expect(RemoteCustomizeUsagePresentation.claude(claude).status == .failed(title: RemoteClaudeUsageErrorPresentation.disconnected.title))
    }

    @Test func anErrorAfterDataKeepsTheDataAndMarksItStale() {
        var state = RemoteClaudeUsageFeature.State()
        state.snapshot = Self.claudeSnapshot(session: 60, weekly: 80)
        state.error = .unavailable
        let presentation = RemoteCustomizeUsagePresentation.claude(state)
        #expect(presentation.status == .ready)
        #expect(presentation.isStale)
        #expect(presentation.session?.remainingPercent == 60)
    }

    @Test(arguments: [(19, true), (20, false), (0, true), (100, false)])
    func aWindowIsLowBelowTwentyPercent(percent: Int, isLow: Bool) {
        let window = RemoteCustomizeUsagePresentation.Window(remainingPercent: percent, resetAt: nil)
        #expect(window.isLow == isLow)
        #expect(window.fraction == Double(percent) / 100)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeUsagePresentationTests`
Expected: build failure, "cannot find 'RemoteCustomizeUsagePresentation' in scope".

- [ ] **Step 3: Implement**

`Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeUsagePresentation.swift`:

```swift
import Foundation
import RemoteCore

/// What a placed Agent Usage module shows, derived from the Codex or Claude Usage tab's state.
struct RemoteCustomizeUsagePresentation: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        /// 0...100, already clamped by the DTO.
        var remainingPercent: Int
        var resetAt: Date?

        var fraction: Double { Double(remainingPercent) / 100 }
        /// Below 20% left the module turns red, as in OnlyControl.
        var isLow: Bool { remainingPercent < 20 }
    }

    enum Status: Equatable, Sendable {
        case ready
        case loading
        /// `title` is the owning tab's error title, for example "Update OnlySwitch" on an older Mac.
        case failed(title: String)
    }

    var agent: RemoteCustomizeAgent
    var session: Window?
    var weekly: Window?
    var status: Status
    /// The last data is shown, but the latest refresh failed.
    var isStale: Bool

    var title: String { agent.title }

    static func codex(_ state: RemoteCodexUsageFeature.State) -> Self {
        make(.codex,
             session: state.snapshot?.session.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             weekly: state.snapshot?.weekly.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             hasSnapshot: state.snapshot != nil,
             errorTitle: state.error?.title)
    }

    static func claude(_ state: RemoteClaudeUsageFeature.State) -> Self {
        make(.claude,
             session: state.snapshot?.session.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             weekly: state.snapshot?.weekly.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             hasSnapshot: state.snapshot != nil,
             errorTitle: state.error?.title)
    }

    /// "Session (5-hour) 73% left". Both arguments are `String`, so the key is "%@ %@%% left".
    static func windowText(_ title: String, _ window: Window) -> String {
        let percent = window.remainingPercent.formatted()
        return String(localized: "\(title) \(percent)% left")
    }

    var accessibilityValue: String {
        switch status {
        case .loading:
            return String(localized: "Loading")
        case let .failed(title):
            return title
        case .ready:
            let parts = [
                session.map { Self.windowText(String(localized: "Session (5-hour)"), $0) },
                weekly.map { Self.windowText(String(localized: "Weekly"), $0) },
            ].compactMap { $0 }
            return parts.isEmpty ? String(localized: "Unavailable") : parts.joined(separator: ", ")
        }
    }

    private static func make(
        _ agent: RemoteCustomizeAgent,
        session: Window?,
        weekly: Window?,
        hasSnapshot: Bool,
        errorTitle: String?
    ) -> Self {
        let status: Status
        if hasSnapshot {
            status = .ready
        } else if let errorTitle {
            status = .failed(title: errorTitle)
        } else {
            // Not requested yet or in flight; the root makes the tab visible while the module is placed.
            status = .loading
        }
        return .init(agent: agent, session: session, weekly: weekly, status: status,
                     isStale: hasSnapshot && errorTitle != nil)
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeUsagePresentationTests`
Expected: all tests pass. The assertion `session == "Session (5-hour) 73% left"` also proves that `%%` becomes a single `%`.

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeUsagePresentation.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeUsagePresentationTests.swift
git commit -m "OnlyRemote Customize: add Agent Usage presentation

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Ring, status and usage module views

Views only. Nothing calls them until Task 4, so this task is verified by a build and by previews, not by tests.

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeUsageRing.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeStatusModule.swift`
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeUsageModule.swift`

**Interfaces:**
- Consumes: `RemoteCustomizeStatusPresentation` (Task 1), `RemoteCustomizeUsagePresentation` and `RemoteCustomizeAgent` (Tasks 1–2), `RemoteCustomizeModuleSize`, and `RemoteCustomizeModuleSurface` (existing, **do not edit**).
- Produces:
  - `RemoteCustomizeUsageRing(fraction: Double?, valueText: String, tint: Color)`.
  - `RemoteCustomizeStatusModule(presentation:size:)`.
  - `RemoteCustomizeUsageModule(presentation:size:onRefresh:)`.
  - `RemoteCustomizeAgentLogo(agent:side:)`, which the gallery also uses (Task 4).

- [ ] **Step 1: Ring**

`.../Views/RemoteCustomizeUsageRing.swift`:

```swift
import SwiftUI

/// Capacity ring that shrinks to its cell, with the value in the middle. A remote copy of
/// `OnlyControlUsageRing` (`OnlyControl` is macOS-only); `Gauge` has a fixed minimum size.
struct RemoteCustomizeUsageRing: View {
    let fraction: Double?
    let valueText: String
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var lineWidth = 5.0

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(verbatim: valueText)
                .font(.system(.title2, design: .rounded).bold().monospacedDigit())
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .padding(lineWidth + 3)
        }
        .padding(lineWidth / 2)
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .smooth, value: fraction)
        // The module reads the value as a whole.
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack {
        RemoteCustomizeUsageRing(fraction: 0.42, valueText: "42", tint: .accentColor)
        RemoteCustomizeUsageRing(fraction: 0.95, valueText: "95", tint: .red)
    }
    .frame(width: 180, height: 80)
    .padding()
}
```

- [ ] **Step 2: Status module**

`.../Views/RemoteCustomizeStatusModule.swift`:

```swift
import RemoteCore
import SwiftUI

/// A placed System Status metric. Read-only: the root streams System Monitor while it is placed.
struct RemoteCustomizeStatusModule: View {
    let presentation: RemoteCustomizeStatusPresentation
    let size: RemoteCustomizeModuleSize

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if size == .small {
                StatusCompactContent(presentation: presentation, tint: tint)
            } else {
                StatusWideContent(presentation: presentation, tint: tint)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(RemoteCustomizeModuleSurface())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
    }

    /// Same per-metric colors as OnlyControl; red when nearly saturated.
    private var tint: Color {
        if presentation.isCritical { return .red }
        switch presentation.metric {
        case .cpu, .gpu: return colorScheme == .dark ? Color(red: 0.20, green: 0.68, blue: 1) : .accentColor
        case .memory: return .mint
        case .disk: return .orange
        case .network: return .blue
        }
    }
}

private struct StatusCompactContent: View {
    let presentation: RemoteCustomizeStatusPresentation
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            switch presentation.content {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable:
                Image(systemName: presentation.symbol)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .usage(fraction, _):
                RemoteCustomizeUsageRing(fraction: fraction, valueText: presentation.ringText ?? "", tint: tint)
            case let .network(download, upload):
                StatusNetworkRates(download: download, upload: upload, font: .caption2.monospacedDigit())
                    .frame(maxHeight: .infinity)
            }
            Text(verbatim: presentation.title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

private struct StatusWideContent: View {
    let presentation: RemoteCustomizeStatusPresentation
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            if case let .usage(fraction, _) = presentation.content {
                RemoteCustomizeUsageRing(fraction: fraction, valueText: presentation.ringText ?? "", tint: tint)
                    .frame(maxWidth: 64)
            }
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(verbatim: presentation.title).lineLimit(1)
                } icon: {
                    Image(systemName: presentation.symbol).accessibilityHidden(true)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                switch presentation.content {
                case .loading:
                    ProgressView().controlSize(.small)
                case let .unavailable(message):
                    Text(verbatim: message ?? String(localized: "Unavailable"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                case let .usage(_, detail):
                    Text(verbatim: presentation.percentText ?? "")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(presentation.isCritical ? Color.red : Color.primary)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                case let .network(download, upload):
                    StatusNetworkRates(download: download, upload: upload, font: .caption.monospacedDigit())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct StatusNetworkRates: View {
    let download: String
    let upload: String
    let font: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label { Text(verbatim: download) } icon: { Image(systemName: "arrow.down").accessibilityHidden(true) }
            Label { Text(verbatim: upload) } icon: { Image(systemName: "arrow.up").accessibilityHidden(true) }
        }
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

#Preview {
    VStack(spacing: 12) {
        HStack(spacing: 12) {
            RemoteCustomizeStatusModule(presentation: .init(metric: .cpu, content: .usage(fraction: 0.42, detail: "54 °C")), size: .small)
            RemoteCustomizeStatusModule(presentation: .init(metric: .network, content: .network(download: "1.5 MB/s", upload: "20 KB/s")), size: .small)
        }
        .frame(height: 84)
        RemoteCustomizeStatusModule(presentation: .init(metric: .memory, content: .usage(fraction: 0.93, detail: "15 GB / 16 GB")), size: .wide)
            .frame(height: 84)
        RemoteCustomizeStatusModule(presentation: .init(metric: .gpu, content: .unavailable(message: "This Mac needs a newer OnlySwitch version to share System Monitor.")), size: .wide)
            .frame(height: 84)
    }
    .padding()
}
```

- [ ] **Step 3: Usage module**

`.../Views/RemoteCustomizeUsageModule.swift`:

```swift
import SwiftUI

/// A placed Codex or Claude Usage module. Tapping it refreshes that agent through its own tab.
struct RemoteCustomizeUsageModule: View {
    let presentation: RemoteCustomizeUsagePresentation
    let size: RemoteCustomizeModuleSize
    let onRefresh: () -> Void

    var body: some View {
        Button(action: onRefresh) {
            Group {
                if size == .small {
                    UsageCompactContent(presentation: presentation)
                } else {
                    // A wide cell is one row tall; drop the header when the text is too large to fit.
                    ViewThatFits(in: .vertical) {
                        UsageWideContent(presentation: presentation, showsHeader: true)
                        UsageWideContent(presentation: presentation, showsHeader: false)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(RemoteCustomizeModuleSurface())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
        .accessibilityHint(Text("Refresh"))
    }
}

/// The agent's template logo, as on its tab.
struct RemoteCustomizeAgentLogo: View {
    let agent: RemoteCustomizeAgent
    let side: CGFloat

    var body: some View {
        Image(agent.imageName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

private struct UsageCompactContent: View {
    let presentation: RemoteCustomizeUsagePresentation
    @ScaledMetric(relativeTo: .caption2) private var logoSide = 12.0

    var body: some View {
        VStack(spacing: 2) {
            switch presentation.status {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                Image(systemName: "exclamationmark.triangle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                RemoteCustomizeUsageRing(
                    fraction: presentation.session?.fraction,
                    valueText: presentation.session.map { $0.remainingPercent.formatted() } ?? "–",
                    tint: presentation.session?.isLow == true ? .red : .accentColor
                )
            }
            HStack(spacing: 4) {
                RemoteCustomizeAgentLogo(agent: presentation.agent, side: logoSide)
                Text(verbatim: presentation.title).font(.caption2).lineLimit(1)
            }
        }
    }
}

private struct UsageWideContent: View {
    let presentation: RemoteCustomizeUsagePresentation
    let showsHeader: Bool
    @ScaledMetric(relativeTo: .caption) private var logoSide = 16.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsHeader {
                HStack(spacing: 6) {
                    RemoteCustomizeAgentLogo(agent: presentation.agent, side: logoSide)
                    Text(verbatim: presentation.title).font(.caption.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if presentation.isStale {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                    }
                }
            }
            switch presentation.status {
            case .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
            case let .failed(title):
                Text(verbatim: title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            case .ready:
                HStack(alignment: .top, spacing: 12) {
                    UsageWindowBar(title: String(localized: "Session (5-hour)"), window: presentation.session)
                    UsageWindowBar(title: String(localized: "Weekly"), window: presentation.weekly)
                }
            }
        }
    }
}

/// Percentage, a thin bar, then the window name (OnlyControl's compact bar, without GeometryReader).
private struct UsageWindowBar: View {
    let title: String
    let window: RemoteCustomizeUsagePresentation.Window?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: window.map { $0.fraction.formatted(.percent.precision(.fractionLength(0))) } ?? "–")
                .font(.callout.bold().monospacedDigit())
                .foregroundStyle(window?.isLow == true ? Color.red : Color.primary)
                .lineLimit(1)
            ProgressView(value: window?.fraction ?? 0)
                .progressViewStyle(.linear)
                .tint(window?.isLow == true ? .red : .accentColor)
            Text(verbatim: title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    VStack(spacing: 12) {
        HStack(spacing: 12) {
            RemoteCustomizeUsageModule(presentation: .init(agent: .codex, session: .init(remainingPercent: 73, resetAt: nil), weekly: .init(remainingPercent: 40, resetAt: nil), status: .ready, isStale: false), size: .small, onRefresh: {})
            RemoteCustomizeUsageModule(presentation: .init(agent: .claude, session: nil, weekly: nil, status: .loading, isStale: false), size: .small, onRefresh: {})
        }
        .frame(height: 84)
        RemoteCustomizeUsageModule(presentation: .init(agent: .claude, session: .init(remainingPercent: 12, resetAt: nil), weekly: .init(remainingPercent: 64, resetAt: nil), status: .ready, isStale: true), size: .wide, onRefresh: {})
            .frame(height: 84)
        RemoteCustomizeUsageModule(presentation: .init(agent: .codex, session: nil, weekly: nil, status: .failed(title: "Update OnlySwitch"), isStale: false), size: .wide, onRefresh: {})
            .frame(height: 84)
    }
    .padding()
}
```

- [ ] **Step 4: Build**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' build`
Expected: BUILD SUCCEEDED. Open the three previews in Xcode in light and dark mode, and at a large Dynamic Type size. Check that nothing is clipped at a cell height of 84 pt.

- [ ] **Step 5: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeUsageRing.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeStatusModule.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeUsageModule.swift
git commit -m "OnlyRemote Customize: add System Status and Agent Usage module views

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Module kinds, catalog, demand, operation and rendering

This one task changes the kind enum and every exhaustive switch over it, so it compiles as a unit.

**Files:**
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleKind.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeTitles.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeCatalog.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeGalleryView.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature.swift` (State, after `demandsBrightness`)
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeOperation.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift` (`ownerAction` only)
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeModuleView.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeView.swift`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Navigation/RemotePageContent.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests.swift`, `RemoteCustomizeCatalogTests.swift`, `RemoteCustomizeFeatureTests.swift`, `RemoteAppFeatureCustomizeTests.swift`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces:
  - `RemoteCustomizeModuleKind.systemStatus(SystemMonitorMetric)` and `.agentUsage(RemoteCustomizeAgent)`, plus `var brandImageName: String?`.
  - `RemoteCustomizeModuleCategory.systemStatus` and `.agentUsage`.
  - `RemoteCustomizeFeature.State.demandsSystemMonitor`, `.demandsCodexUsage` and `.demandsClaudeUsage` (`Bool`).
  - `RemoteCustomizeOperation.agentUsageRefreshTapped(RemoteCustomizeAgent)`.
  - `RemoteCustomizeView` and `RemoteCustomizeModuleView` take the extra stores `systemMonitor: StoreOf<RemoteSystemMonitorFeature>`, `codexUsage: StoreOf<RemoteCodexUsageFeature>` and `claudeUsage: StoreOf<RemoteClaudeUsageFeature>`.

- [ ] **Step 1: Write the failing tests**

In `RemoteCustomizeModuleKindTests.swift`:

1. Extend `persistentIDRoundTrips`'s arguments with:

```swift
        (.systemStatus(.cpu), "status.cpu"),
        (.systemStatus(.gpu), "status.gpu"),
        (.systemStatus(.memory), "status.memory"),
        (.systemStatus(.disk), "status.disk"),
        (.systemStatus(.network), "status.network"),
        (.agentUsage(.codex), "usage.codex"),
        (.agentUsage(.claude), "usage.claude"),
```

2. Extend `malformedIDsAreRejected`'s arguments with:

```swift
        "status.", "status", "status.CPU", "status.cpuu", "status.battery", "usage.", "usage", "usage.Codex", "usage.gemini",
```

3. In `controlsAreFreeAndSlidersNeedTheirPlusFeature`, replace the two `allCases` lines (exact new values):

```swift
        #expect(RemoteCustomizeModuleCategory.allCases == [.controls, .soundMixer, .brightness, .systemStatus, .agentUsage])
        #expect(RemoteCustomizeModuleCategory.allCases.map(\.plusFeature) == [nil, .soundMixer, .brightness, nil, nil])
```

4. Add:

```swift
    @Test func statusAndUsageModulesAreFreeAndHaveTheirOwnCategories() {
        for metric in SystemMonitorMetric.allCases {
            #expect(RemoteCustomizeModuleKind.systemStatus(metric).category == .systemStatus)
            #expect(RemoteCustomizeModuleKind.systemStatus(metric).plusFeature == nil)
            #expect(RemoteCustomizeModuleKind.systemStatus(metric).brandImageName == nil)
        }
        for agent in RemoteCustomizeAgent.allCases {
            #expect(RemoteCustomizeModuleKind.agentUsage(agent).category == .agentUsage)
            #expect(RemoteCustomizeModuleKind.agentUsage(agent).plusFeature == nil)
            #expect(RemoteCustomizeModuleKind.agentUsage(agent).brandImageName == agent.imageName)
        }
        #expect(RemoteCustomizeModuleKind.control(.darkMode).brandImageName == nil)
    }

    @Test func statusDefaultsSmallAndUsageDefaultsWide() {
        let status = RemoteCustomizeModuleKind.systemStatus(.cpu)
        #expect(status.allowedSizes == [.small, .wide])
        #expect(status.defaultSize == .small)
        #expect(status.clampedSize(.banner) == .small)
        #expect(status.clampedSize(.wide) == .wide)
        let usage = RemoteCustomizeModuleKind.agentUsage(.claude)
        #expect(usage.allowedSizes == [.wide, .small])
        #expect(usage.defaultSize == .wide)
        #expect(usage.clampedSize(.banner) == .wide)
        #expect(usage.clampedSize(.small) == .small)
    }
```

In `RemoteCustomizeCatalogTests.swift`:

1. Add at the top of the struct:

```swift
    /// Always offered, after the live items, in this order.
    private static let statusAndUsageIDs = [
        "status.cpu", "status.gpu", "status.memory", "status.disk", "status.network", "usage.codex", "usage.claude",
    ]
```

2. In `offersControlsSystemVolumeRunningAppsAndControllableDisplays`, change the two list expectations to:

```swift
        #expect(catalog.items.map(\.id) == [
            "control.builtIn.2", "control.shortcut.Focus", "mixer.system", "mixer.app.com.apple.Music",
            "brightness.1", "brightness.5",
        ] + Self.statusAndUsageIDs)
        #expect(catalog.items.map(\.title) == [
            "Dark Mode", "Focus", "System Volume", "Music", "Built-in Retina Display", "Studio Display",
            "CPU", "GPU", "Memory", "Disk", "Network", "Codex", "Claude",
        ])
```

3. In `iconsFollowTheSourceTab`, append these to the expected list:

```swift
            .systemSymbol("cpu"),
            .systemSymbol("rectangle.3.group"),
            .systemSymbol("memorychip"),
            .systemSymbol("internaldrive"),
            .systemSymbol("network"),
            .systemSymbol("gauge.with.needle"),
            .systemSymbol("gauge.with.needle"),
```

4. In `withoutSnapshotsOnlySystemVolumeIsOfferedForSliders`, replace the two `items.map(\.kind)` expectations with:

```swift
        let statusAndUsage = SystemMonitorMetric.allCases.map(RemoteCustomizeModuleKind.systemStatus)
            + RemoteCustomizeAgent.allCases.map(RemoteCustomizeModuleKind.agentUsage)
        #expect(RemoteCustomizeCatalog(descriptors: [], soundMixer: off, brightness: nil).items.map(\.kind) == [.systemVolume] + statusAndUsage)
        #expect(RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil).items.map(\.kind) == [.systemVolume] + statusAndUsage)
```

5. In `sectionsHidePlacedItemsFilterBySearchAndKeepCategoryOrder`, change the two `all` expectations to:

```swift
        #expect(all.map(\.category) == [.controls, .soundMixer, .brightness, .systemStatus, .agentUsage])
        #expect(all.map(\.id) == [.controls, .soundMixer, .brightness, .systemStatus, .agentUsage])
        #expect(all[3].items.map(\.id) == Array(Self.statusAndUsageIDs.prefix(5)))
        #expect(all[4].items.map(\.id) == ["usage.codex", "usage.claude"])
```

6. In `aCategoryDisappearsOnceEverythingInItIsPlaced`, change the expectation and add the status case:

```swift
        #expect(sections.map(\.category) == [.soundMixer, .systemStatus, .agentUsage])
        let allStatusPlaced = catalog.sections(excluding: Set(Self.statusAndUsageIDs.prefix(5)), query: "")
        #expect(allStatusPlaced.map(\.category) == [.controls, .soundMixer, .agentUsage])
```

7. Add:

```swift
    @Test func searchFindsStatusAndUsageItems() {
        let catalog = RemoteCustomizeCatalog(descriptors: [], soundMixer: nil, brightness: nil)
        #expect(catalog.sections(excluding: [], query: "cpu").map(\.category) == [.systemStatus])
        #expect(catalog.sections(excluding: [], query: "claude").first?.items.map(\.id) == ["usage.claude"])
    }
```

In `RemoteCustomizeFeatureTests.swift`, add this after `demandFollowsStoredModulesAndTheOpenGallery`:

```swift
    @Test func statusAndUsageDemandFollowsPlacedModulesOnly() {
        var state = loadedState([.init(id: "status.cpu", size: .small)])
        #expect(state.demandsSystemMonitor)
        #expect(state.demandsCodexUsage == false)
        #expect(state.demandsClaudeUsage == false)
        state.layout?.entries = [.init(id: "usage.codex", size: .wide), .init(id: "status.network", size: .wide)]
        #expect(state.demandsSystemMonitor)
        #expect(state.demandsCodexUsage)
        #expect(state.demandsClaudeUsage == false)
        state.layout?.entries = [.init(id: "usage.claude", size: .small)]
        #expect(state.demandsSystemMonitor == false)
        #expect(state.demandsClaudeUsage)
        // The gallery offers every metric and agent without live data.
        state.layout?.entries = []
        state.isGalleryPresented = true
        #expect(state.demandsSystemMonitor == false)
        #expect(state.demandsCodexUsage == false)
        #expect(state.demandsClaudeUsage == false)
    }

    @Test func refreshingUsageIsForwardedOnlyOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([.init(id: "usage.codex", size: .wide)])) { RemoteCustomizeFeature() }
        await store.send(.moduleOperated(.agentUsageRefreshTapped(.codex)))
        await store.receive(.delegate(.operate(.agentUsageRefreshTapped(.codex))))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.send(.moduleOperated(.agentUsageRefreshTapped(.codex)))   // absorbed while arranging
    }
```

In `RemoteAppFeatureCustomizeTests.swift`, append to `operationsMapToTheOwningTabsOwnActions`:

```swift
        #expect(RemoteCustomizeOperation.agentUsageRefreshTapped(.codex).ownerAction == .codexUsage(.refreshTapped))
        #expect(RemoteCustomizeOperation.agentUsageRefreshTapped(.claude).ownerAction == .claudeUsage(.refreshTapped))
```

Also in `RemoteAppFeatureCustomizeTests.swift`, `openGalleryStreamsAndRefreshesFromLiveSnapshots` enumerates the whole catalog, so its two `catalog.items.map(\.kind)` expectations gain the always-offered kinds (exact new values):

```swift
        // System Status and Agent Usage are always offered, after the live items.
        let statusAndUsage = SystemMonitorMetric.allCases.map(RemoteCustomizeModuleKind.systemStatus)
            + RemoteCustomizeAgent.allCases.map(RemoteCustomizeModuleKind.agentUsage)
        #expect(store.state.customize.catalog.items.map(\.kind) == [.control(.darkMode), .systemVolume] + statusAndUsage)
        ...
        #expect(store.state.customize.catalog.items.map(\.kind) == [
            .control(.darkMode), .systemVolume, .appVolume(appID: "com.apple.Music"), .brightness(displayID: 1),
        ] + statusAndUsage)
```

- [ ] **Step 2: Run the tests to verify they fail**

Run each suite: `RemoteCustomizeModuleKindTests`, `RemoteCustomizeCatalogTests`, `RemoteCustomizeFeatureTests`, `RemoteAppFeatureCustomizeTests`, for example
`xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests`
Expected: build failure ("type 'RemoteCustomizeModuleKind' has no member 'systemStatus'", and so on).

- [ ] **Step 3: Kinds and categories**

In `RemoteCustomizeModuleKind.swift`:

```swift
/// The tab a Customize module comes from; it owns the module's live state and behavior.
enum RemoteCustomizeModuleCategory: CaseIterable, Hashable, Sendable {
    case controls, soundMixer, brightness, systemStatus, agentUsage

    /// The Plus feature needed to operate modules of this category; `nil` for free modules.
    var plusFeature: RemotePlusFeature? {
        switch self {
        case .controls, .systemStatus, .agentUsage: nil
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        }
    }
}
```

Add the cases to `RemoteCustomizeModuleKind`:

```swift
    /// `status.<SystemMonitorMetric.rawValue>`, the same id format as OnlyControl on macOS.
    case systemStatus(SystemMonitorMetric)
    /// `usage.<RemoteCustomizeAgent.rawValue>`.
    case agentUsage(RemoteCustomizeAgent)
```

In `init?(persistentID:)`, insert before the final `else { return nil }`:

```swift
        } else if let raw = persistentID.droppingPrefix("status."), let metric = SystemMonitorMetric(rawValue: raw) {
            self = .systemStatus(metric)
        } else if let raw = persistentID.droppingPrefix("usage."), let agent = RemoteCustomizeAgent(rawValue: raw) {
            self = .agentUsage(agent)
```

Add the cases to `persistentID`:

```swift
        case let .systemStatus(metric): "status.\(metric.rawValue)"
        case let .agentUsage(agent): "usage.\(agent.rawValue)"
```

Add the cases to `category`:

```swift
        case .systemStatus: .systemStatus
        case .agentUsage: .agentUsage
```

Replace `allowedSizes`:

```swift
    var allowedSizes: [RemoteCustomizeModuleSize] {
        switch self {
        case .control, .systemStatus: [.small, .wide]
        case .agentUsage: [.wide, .small]
        case .systemVolume, .appVolume, .brightness: [.wide, .banner]
        }
    }
```

Add:

```swift
    /// A brand logo from the asset catalog, for modules whose source tab uses one instead of an SF Symbol.
    var brandImageName: String? {
        if case let .agentUsage(agent) = self { return agent.imageName }
        return nil
    }
```

In `RemoteCustomizeTitles.swift`, add these to `RemoteCustomizeModuleCategory.title`:

```swift
        case .systemStatus: "System Status"
        case .agentUsage: "Agent Usage"
```

- [ ] **Step 4: Catalog and gallery icon**

In `RemoteCustomizeCatalog.swift`, change the doc comment of `RemoteCustomizeCatalog` to `/// Everything the gallery can offer: live items from the Controls, Sound Mixer and Brightness tabs, then every System Status metric and both agents.`. Then add the following before `self.items = items` in `init(descriptors:soundMixer:brightness:)`:

```swift
        // Offered without live data: placing one starts System Monitor streaming or a usage fetch.
        items += SystemMonitorMetric.allCases.map {
            RemoteCustomizeCatalogItem(
                kind: .systemStatus($0),
                title: RemoteCustomizeStatusPresentation.title(for: $0),
                icon: .systemSymbol(RemoteCustomizeStatusPresentation.symbol(for: $0))
            )
        }
        items += RemoteCustomizeAgent.allCases.map {
            // The gallery shows the brand logo (`kind.brandImageName`); the symbol is the fallback.
            RemoteCustomizeCatalogItem(kind: .agentUsage($0), title: $0.title, icon: .systemSymbol("gauge.with.needle"))
        }
```

In `RemoteCustomizeGalleryView.swift`, replace

```swift
                                ControlTileIconView(icon: item.icon, isShortcut: item.isShortcut, tint: .accentColor)
                                    .frame(width: 24, height: 24)
                                    .accessibilityHidden(true)
```

with

```swift
                                RemoteCustomizeGalleryItemIcon(item: item)
```

Then add this at the end of the file:

```swift
private struct RemoteCustomizeGalleryItemIcon: View {
    let item: RemoteCustomizeCatalogItem

    var body: some View {
        Group {
            if case let .agentUsage(agent) = item.kind {
                RemoteCustomizeAgentLogo(agent: agent, side: 24)
                    .foregroundStyle(.tint)
            } else {
                ControlTileIconView(icon: item.icon, isShortcut: item.isShortcut, tint: .accentColor)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
```

`brandImageName` stays the general, tested hook, and the gallery uses the agent directly for its logo.

- [ ] **Step 5: Demand and operation**

In `RemoteCustomizeFeature.swift`, add after `demandsBrightness`:

```swift
        /// Status and usage modules need live data only once placed; the gallery offers them without it.
        var demandsSystemMonitor: Bool {
            modules.contains { $0.kind.category == .systemStatus }
        }

        var demandsCodexUsage: Bool {
            modules.contains { $0.kind == .agentUsage(.codex) }
        }

        var demandsClaudeUsage: Bool {
            modules.contains { $0.kind == .agentUsage(.claude) }
        }
```

In `RemoteCustomizeOperation.swift`, add the case:

```swift
    /// Re-fetches that agent's usage through its tab.
    case agentUsageRefreshTapped(RemoteCustomizeAgent)
```

In `RemoteAppFeature+Customize.swift`, add to `ownerAction`:

```swift
        case .agentUsageRefreshTapped(.codex): .codexUsage(.refreshTapped)
        case .agentUsageRefreshTapped(.claude): .claudeUsage(.refreshTapped)
```

- [ ] **Step 6: Render the new kinds and pass the stores**

In `RemoteCustomizeModuleView.swift`, add the properties after `brightness`:

```swift
    let systemMonitor: StoreOf<RemoteSystemMonitorFeature>
    let codexUsage: StoreOf<RemoteCodexUsageFeature>
    let claudeUsage: StoreOf<RemoteClaudeUsageFeature>
```

Add these cases to the `switch module.kind` in `body`:

```swift
        case let .systemStatus(metric):
            RemoteCustomizeStatusModule(
                presentation: RemoteCustomizeStatusPresentation(metric: metric, state: systemMonitor.state),
                size: module.size
            )
        case let .agentUsage(agent):
            RemoteCustomizeUsageModule(
                presentation: agent == .codex ? .codex(codexUsage.state) : .claude(claudeUsage.state),
                size: module.size,
                onRefresh: { operate(.agentUsageRefreshTapped(agent)) }
            )
```

In `RemoteCustomizeView.swift`, add the stored properties after `brightness`:

```swift
    let systemMonitor: StoreOf<RemoteSystemMonitorFeature>
    let codexUsage: StoreOf<RemoteCodexUsageFeature>
    let claudeUsage: StoreOf<RemoteClaudeUsageFeature>
```

Pass them to `RemoteCustomizeModuleView(...)` after `brightness: brightness,`:

```swift
                            systemMonitor: systemMonitor,
                            codexUsage: codexUsage,
                            claudeUsage: claudeUsage,
```

In `RemotePageContent.swift`, add these to the `RemoteCustomizeView(...)` call after `brightness:`:

```swift
                systemMonitor: store.scope(state: \.systemMonitor, action: \.systemMonitor),
                codexUsage: store.scope(state: \.codexUsage, action: \.codexUsage),
                claudeUsage: store.scope(state: \.claudeUsage, action: \.claudeUsage),
```

- [ ] **Step 7: Run the tests to verify they pass**

Run `RemoteCustomizeModuleKindTests`, `RemoteCustomizeCatalogTests`, `RemoteCustomizeFeatureTests`, `RemoteAppFeatureCustomizeTests`, `RemoteCustomizeLayoutPersistenceTests` and `MacCustomizeLayoutTests` (same command template, one `-only-testing:` per suite; several flags may be combined in one invocation).
Expected: all pass. Placed status and usage modules already render, but they show "Loading" until Task 5 wires the visibility.

- [ ] **Step 8: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeModuleKind.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeTitles.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeCatalog.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeGalleryView.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeFeature.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeOperation.swift \
  Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeModuleView.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeView.swift \
  Modules/Sources/OnlyRemoteFeature/Features/Navigation/RemotePageContent.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeCatalogTests.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests.swift
git commit -m "OnlyRemote Customize: place System Status and Agent Usage modules

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Run `git status` first and confirm that `RemoteCustomizeModuleSurface.swift` is **not** staged.

---

### Task 5: Root visibility: stream and fetch while placed modules are shown

**Files:**
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Sync.swift` (add the helpers after `brightnessVisibility`)
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Navigation.swift:66-76` (scene phase) and `:96,101` (page selection)
- Modify: `Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift` (`syncCustomizeDemand`)
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeStatusUsageTests.swift`

**Interfaces:**
- Consumes: `demandsSystemMonitor`, `demandsCodexUsage`, `demandsClaudeUsage` and `.agentUsageRefreshTapped` (Task 4).
- Produces (all on `RemoteAppFeature`):
  - `systemMonitorShouldBeVisible(_:)`, `codexUsageShouldBeVisible(_:)`, `claudeUsageShouldBeVisible(_:)` (`State -> Bool`).
  - `systemMonitorVisibility(state:)`, `codexUsageVisibility(state:)`, `claudeUsageVisibility(state:)` (`-> Effect<Action>`, sending only on change).

- [ ] **Step 1: Write the failing tests**

`Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeStatusUsageTests.swift`:

```swift
import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteAppFeatureCustomizeStatusUsageTests {
    private let studio = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000701")!, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let sessionID = UUID(uuidString: "00000000-0000-0000-0000-0000000007AA")!

    private static let codexSnapshot = RemoteCodexUsageSnapshot(
        account: .init(email: nil, plan: nil), session: .init(remainingPercent: 73, resetAt: nil),
        weekly: .init(remainingPercent: 40, resetAt: nil), resetCredits: .unavailable, creditBalance: .unavailable,
        source: .oauth, fetchedAt: Date(timeIntervalSince1970: 0), activity: nil
    )
    private static let claudeSnapshot = RemoteClaudeUsageSnapshot(
        account: .init(email: nil, plan: nil), session: .init(remainingPercent: 12, resetAt: nil),
        weekly: .init(remainingPercent: 64, resetAt: nil), models: [], extraUsage: nil, fetchedAt: Date(timeIntervalSince1970: 0)
    )

    /// Customize is shown for a connected `studio`, and the three source tabs know its session.
    private func customizeState(_ entries: [MacCustomizeLayout.Entry]) -> RemoteAppFeature.State {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        state.connectedMacIDs = [studio.id]
        state.activeSessionID = sessionID
        state.selectedPage = .customize
        state.customize.isActive = true
        state.customize.macID = studio.id
        state.customize.loadGeneration = 1
        state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: entries)
        state.customize.storage = .loaded
        state.systemMonitor.selectedMacID = studio.id
        state.systemMonitor.connectionState = .authenticated
        state.codexUsage.selectedMacID = studio.id
        state.codexUsage.authenticatedSessionID = sessionID
        state.claudeUsage.selectedMacID = studio.id
        state.claudeUsage.authenticatedSessionID = sessionID
        return state
    }

    @Test func placingAStatusModuleStreamsSystemMonitorUntilCustomizeIsLeft() async {
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "status.cpu", size: .small)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(store.state.systemMonitor.isStreaming)
        #expect(streaming.value == [true])

        await store.send(.pageSelected(.controls))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        #expect(streaming.value == [true, false])
    }

    @Test func removingTheLastStatusModuleStopsStreaming() async {
        var state = customizeState([.init(id: "status.cpu", size: .small)])
        state.customize.isEditing = true
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.customize(.removeTapped(id: "status.cpu")))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        #expect(streaming.value == [false])
    }

    @Test func statusStreamingStopsInTheBackgroundAndResumesInTheForeground() async {
        var state = customizeState([.init(id: "status.memory", size: .wide)])
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteConnection.setForegrounded = { _ in }
            $0.remoteIdleTimer.setIdleTimerDisabled = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.scenePhaseChanged(false))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        await store.send(.scenePhaseChanged(true))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(streaming.value == [false, true])
    }

    @Test func leavingCustomizeForTheSystemMonitorTabKeepsStreaming() async {
        var state = customizeState([.init(id: "status.cpu", size: .small)])
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.systemMonitor))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(streaming.value.contains(false) == false)
    }

    @Test func placingAUsageModuleFetchesOnlyThatAgent() async {
        let codexRequests = LockIsolated<[RemoteCodexUsageInvocation]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.fetchCodexUsage = { invocation in
                codexRequests.withValue { $0.append(invocation) }
                return .init(requestID: invocation.request.requestID, result: .success(Self.codexSnapshot))
            }
            $0.remoteConnection.fetchClaudeUsage = { _ in
                Issue.record("Claude usage must not be fetched without a Claude module")
                throw CancellationError()
            }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "usage.codex", size: .wide)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.codexUsage.isVisible)
        #expect(store.state.codexUsage.snapshot == Self.codexSnapshot)
        #expect(store.state.claudeUsage.isVisible == false)
        #expect(codexRequests.value.map(\.macID) == [studio.id])
        #expect(codexRequests.value.map(\.sessionID) == [sessionID])
    }

    @Test func tappingAPlacedUsageModuleRefreshesItThroughItsTabButNotWhileEditing() async {
        var state = customizeState([.init(id: "usage.claude", size: .small)])
        state.claudeUsage.isVisible = true
        let fetches = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.fetchClaudeUsage = { invocation in
                fetches.withValue { $0 += 1 }
                return .init(requestID: invocation.request.requestID, result: .success(Self.claudeSnapshot))
            }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.agentUsageRefreshTapped(.claude))))
        await store.settle()
        #expect(fetches.value == 1)
        #expect(store.state.claudeUsage.snapshot == Self.claudeSnapshot)
        #expect(store.state.paywall == nil)

        await store.send(.customize(.editTapped))
        await store.send(.customize(.moduleOperated(.agentUsageRefreshTapped(.claude))))
        await store.settle()
        #expect(fetches.value == 1)
    }

    @Test func customizeWithoutStatusOrUsageModulesStartsNothing() async {
        var state = customizeState([.init(id: "control.builtIn.2", size: .small)])
        state.selectedPage = .controls
        let streaming = LockIsolated<[Bool]>([])
        let fetches = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteConnection.fetchCodexUsage = { _ in fetches.withValue { $0 += 1 }; throw CancellationError() }
            $0.remoteConnection.fetchClaudeUsage = { _ in fetches.withValue { $0 += 1 }; throw CancellationError() }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.customize))
        await store.send(.customize(.addButtonTapped))   // the open gallery creates no demand for these
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        #expect(store.state.codexUsage.isVisible == false)
        #expect(store.state.claudeUsage.isVisible == false)
        #expect(streaming.value.contains(true) == false)
        #expect(fetches.value == 0)
    }

    @Test func statusAndUsageModulesNeverAskForPlus() async {
        let state = customizeState([.init(id: "status.cpu", size: .small), .init(id: "usage.codex", size: .wide)])
        #expect(state.customize.containsPlusModules == false)
    }
}
```

Notes on the committed test file (it differs from the listing above in these points; the file is the source of truth):
- `customizeWithoutStatusOrUsageModulesStartsNothing` also overrides `setSoundMixerStreaming` and `setBrightnessStreaming`, because `.addButtonTapped` opens the gallery and the gallery streams Sound Mixer and Brightness (existing behavior).
- `statusAndUsageModulesNeverAskForPlus` is synchronous (it awaits nothing).
- Two more tests: `selectingCustomizeWithStatusAndUsageModulesStartsTheirDataWithoutAskingForPlus` (selecting Customize with status + both usage modules streams and fetches, and never sends `.plusAccess(.refresh)` or reads the entitlement) and `leavingCustomizeCancelsAnInFlightUsageFetch` (a never-answering fetch is cancelled when Controls is selected; `isLoading` and `isVisible` drop to `false`).
- The file ends with its own `private extension TestStore { func settle() }`, a copy of the helper in `RemoteAppFeatureCustomizeTests.swift` (that one is file-private).

- [ ] **Step 2: Run the tests to verify they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeStatusUsageTests`
Expected: FAIL for:
- `placingAStatusModuleStreamsSystemMonitorUntilCustomizeIsLeft` (System Monitor is never made visible).
- `removingTheLastStatusModuleStopsStreaming` (nothing sends `false`).
- `statusStreamingStopsInTheBackgroundAndResumesInTheForeground` (no `true` on foreground).
- `placingAUsageModuleFetchesOnlyThatAgent` (Codex is never made visible).

Already passing, kept as regression guards:
- `leavingCustomizeForTheSystemMonitorTabKeepsStreaming`.
- `tappingAPlacedUsageModuleRefreshesItThroughItsTabButNotWhileEditing` (the tab is pre-set visible, and the forwarding exists since Task 4).
- `customizeWithoutStatusOrUsageModulesStartsNothing`.
- `statusAndUsageModulesNeverAskForPlus`.

Also failing until Step 4/5: `selectingCustomizeWithStatusAndUsageModulesStartsTheirDataWithoutAskingForPlus` and `leavingCustomizeCancelsAnInFlightUsageFetch` (the usage tab is never made visible).

- [ ] **Step 3: Predicates and guarded helpers**

In `RemoteAppFeature+Sync.swift`, insert directly after `brightnessVisibility(state:)`:

```swift
    /// The System Monitor tab, or Customize holding System Status modules, while the app is in front.
    func systemMonitorShouldBeVisible(_ state: State) -> Bool {
        state.isForegrounded && (state.selectedPage == .systemMonitor
            || (state.selectedPage == .customize && state.customize.demandsSystemMonitor))
    }

    func codexUsageShouldBeVisible(_ state: State) -> Bool {
        state.isForegrounded && (state.selectedPage == .codexUsage
            || (state.selectedPage == .customize && state.customize.demandsCodexUsage))
    }

    func claudeUsageShouldBeVisible(_ state: State) -> Bool {
        state.isForegrounded && (state.selectedPage == .claudeUsage
            || (state.selectedPage == .customize && state.customize.demandsClaudeUsage))
    }

    /// For changes in Customize's placed modules. Page and scene changes send unconditionally instead
    /// (`reducePageSelected`, `reduceScenePhaseChanged`), which re-fetches or re-streams on every show.
    func systemMonitorVisibility(state: State) -> Effect<Action> {
        let isVisible = systemMonitorShouldBeVisible(state)
        guard state.systemMonitor.isVisible != isVisible else { return .none }
        return .send(.systemMonitor(.visibilityChanged(isVisible)))
    }

    func codexUsageVisibility(state: State) -> Effect<Action> {
        let isVisible = codexUsageShouldBeVisible(state)
        guard state.codexUsage.isVisible != isVisible else { return .none }
        return .send(.codexUsage(.visibilityChanged(isVisible)))
    }

    func claudeUsageVisibility(state: State) -> Effect<Action> {
        let isVisible = claudeUsageShouldBeVisible(state)
        guard state.claudeUsage.isVisible != isVisible else { return .none }
        return .send(.claudeUsage(.visibilityChanged(isVisible)))
    }
```

- [ ] **Step 4: Use the predicates in navigation (same messages, same order)**

In `RemoteAppFeature+Navigation.swift`, `reduceScenePhaseChanged`, replace

```swift
        if foregrounded == false, state.systemMonitor.isVisible {
            effects.append(.send(.systemMonitor(.visibilityChanged(false))))
        } else if foregrounded, state.selectedPage == .systemMonitor {
            effects.append(.send(.systemMonitor(.visibilityChanged(true))))
        }
```

with

```swift
        if foregrounded == false, state.systemMonitor.isVisible {
            effects.append(.send(.systemMonitor(.visibilityChanged(false))))
        } else if systemMonitorShouldBeVisible(state) {
            effects.append(.send(.systemMonitor(.visibilityChanged(true))))
        }
```

and replace

```swift
        effects.append(.send(.codexUsage(.visibilityChanged(foregrounded && state.selectedPage == .codexUsage))))
        effects.append(.send(.claudeUsage(.visibilityChanged(foregrounded && state.selectedPage == .claudeUsage))))
```

with

```swift
        effects.append(.send(.codexUsage(.visibilityChanged(codexUsageShouldBeVisible(state)))))
        effects.append(.send(.claudeUsage(.visibilityChanged(claudeUsageShouldBeVisible(state)))))
```

In `reducePageSelected`, replace

```swift
            .send(.systemMonitor(.visibilityChanged(page == .systemMonitor && state.isForegrounded))),
```

with

```swift
            .send(.systemMonitor(.visibilityChanged(systemMonitorShouldBeVisible(state)))),
```

and replace

```swift
            .send(.codexUsage(.visibilityChanged(page == .codexUsage && state.isForegrounded))), .send(.claudeUsage(.visibilityChanged(page == .claudeUsage && state.isForegrounded))),
```

with

```swift
            .send(.codexUsage(.visibilityChanged(codexUsageShouldBeVisible(state)))),
            .send(.claudeUsage(.visibilityChanged(claudeUsageShouldBeVisible(state)))),
```

`state.isForegrounded` is assigned at the top of `reduceScenePhaseChanged`, and `state.selectedPage = page` comes before the merge in `reducePageSelected`. The predicates therefore equal the old expressions for every page except `.customize`.

- [ ] **Step 5: Customize demand**

In `RemoteAppFeature+Customize.swift`, replace the doc comment and the first line of `syncCustomizeDemand`:

```swift
    /// Streams Sound Mixer and Brightness while Customize shows their sliders or the gallery offers them,
    /// streams System Monitor and fetches Codex/Claude usage while Customize shows their modules,
    /// and keeps the statuses of placed controls subscribed.
    func syncCustomizeDemand(_ state: State) -> Effect<Action> {
        var effects = [
            soundMixerVisibility(state: state),
            brightnessVisibility(state: state),
            systemMonitorVisibility(state: state),
            codexUsageVisibility(state: state),
            claudeUsageVisibility(state: state),
        ]
```

(The rest of the function is unchanged.)

- [ ] **Step 6: Run the new and the guarding suites**

Run, in one invocation:
`xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeStatusUsageTests -only-testing:OnlyRemoteFeatureTests/RemoteAppFeatureTests -only-testing:OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests -only-testing:OnlyRemoteFeatureTests/RemoteCodexUsageRootIntegrationTests -only-testing:OnlyRemoteFeatureTests/RemoteClaudeUsageRootIntegrationTests -only-testing:OnlyRemoteFeatureTests/RemoteSystemMonitorFeatureTests -only-testing:OnlyRemoteFeatureTests/RemoteAppFeaturePageTabBarTests`
Expected: all pass, and the existing exhaustive tests pass **without edits**. If an existing exhaustive test now receives an unexpected `.systemMonitor`, `.codexUsage` or `.claudeUsage` `visibilityChanged` from `syncCustomizeDemand`, that test triggers a Customize action while its tab's `isVisible` differs from the predicate. Fix the test by setting that `isVisible` explicitly in its initial state. Do not change the helper, and never delete an assertion.

- [ ] **Step 7: Commit**

```bash
git add Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Sync.swift \
  Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Navigation.swift \
  Modules/Sources/OnlyRemoteFeature/App/RemoteAppFeature+Customize.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeStatusUsageTests.swift
git commit -m "OnlyRemote Customize: stream System Monitor and fetch agent usage for placed modules

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Localization

**Files:**
- Modify: `OnlySwitchRemote/Localizable.xcstrings`
- Modify: `Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStrings.swift`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests.swift`

**Interfaces:**
- Consumes: the keys used in Tasks 1–4.
- Produces: catalog entries for "System Status", "Agent Usage", "%@ %@%% left" and "Loading".

- [ ] **Step 1: Write the failing test change**

In `RemoteCustomizeLocalizationTests.swift`, append these to `newKeys`:

```swift
        "System Status", "Agent Usage", "%@ %@%% left", "Loading",
```

In `RemoteCustomizeStrings.swift`, append these to `keys` (the existing keys stay as they are):

```swift
        "System Status", "Agent Usage", "CPU", "GPU", "Memory", "Disk", "Network", "Download", "Upload",
        "Codex", "Claude", "Session (5-hour)", "Weekly", "%@ %@%% left", "Loading", "Refresh", "Mac Disconnected",
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests`
Expected: FAIL with "missing key System Status", "missing key Agent Usage", "missing key %@ %@%% left" and "missing key Loading".

- [ ] **Step 3: Add the keys**

Save this script to the session scratchpad (not the repo) and run it from the repo root with `python3 -I <script>`. It copies the three macOS keys with their existing translations, adds "Loading", and keeps the file's formatting (2-space indent, `" : "` separators, no trailing newline, verified to round-trip byte-for-byte).

```python
import json

REMOTE = "OnlySwitchRemote/Localizable.xcstrings"
MAC = "Localization/Localizable.xcstrings"

def entry(values):
    return {
        "extractionState": "manual",
        "localizations": {
            lang: {"stringUnit": {"state": "translated", "value": value}}
            for lang, value in sorted(values.items())
        },
    }

remote = json.load(open(REMOTE, encoding="utf-8"))
mac = json.load(open(MAC, encoding="utf-8"))["strings"]

new = {}
for key in ["System Status", "Agent Usage", "%@ %@%% left"]:
    new[key] = entry({lang: unit["stringUnit"]["value"] for lang, unit in mac[key]["localizations"].items()})

new["Loading"] = entry({
    "cs": "Načítání", "de": "Wird geladen", "en": "Loading", "es": "Cargando", "fil": "Naglo-load",
    "fr": "Chargement", "hr": "Učitavanje", "it": "Caricamento", "ja": "読み込み中", "ko": "로드 중",
    "nl": "Laden", "pl": "Ładowanie", "pt-BR": "Carregando", "ru": "Загрузка", "sk": "Načítava sa",
    "so": "Waa la soo rarayaa", "tr": "Yükleniyor", "uk": "Завантаження", "zh-Hans": "正在载入", "zh-Hant": "正在載入",
})

strings = remote["strings"]
assert not (set(new) & set(strings)), "a key already exists; do not overwrite it"
merged = {}
pending = sorted(new, key=str.lower)
for key, value in strings.items():
    while pending and pending[0].lower() < key.lower():
        merged[pending[0]] = new[pending.pop(0)]
    merged[key] = value
for key in pending:
    merged[key] = new[key]
remote["strings"] = merged

with open(REMOTE, "w", encoding="utf-8") as f:
    f.write(json.dumps(remote, indent=2, separators=(",", " : "), ensure_ascii=False))
```

Translations copied from the macOS catalog (for review):

| Key | cs | de | en | es | fil | fr | hr | it | ja | ko |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| System Status | Stav systému | Systemstatus | System Status | Estado del sistema | Katayuan ng System | État du système | Status sustava | Stato del sistema | システムの状態 | 시스템 상태 |
| Agent Usage | Využití agentů | Agent-Nutzung | Agent Usage | Uso de agentes | Paggamit ng Agent | Utilisation des agents | Korištenje agenata | Utilizzo agenti | エージェントの使用量 | 에이전트 사용량 |
| %@ %@%% left | %@ Zbývá %@%% | %@ %@%% übrig | %@ %@%% left | %@ Queda el %@%% | %@ %@%% ang natitira | %@ %@%% restant | %@ Preostalo %@%% | %@ %@%% rimanente | %@ 残り%@%% | %@ %@%% 남음 |

| Key | nl | pl | pt-BR | ru | sk | so | tr | uk | zh-Hans | zh-Hant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| System Status | Systeemstatus | Stan systemu | Status do sistema | Состояние системы | Stav systému | Xaaladda nidaamka | Sistem Durumu | Стан системи | 系统状态 | 系統狀態 |
| Agent Usage | Agentgebruik | Użycie agentów | Uso de agentes | Использование агентов | Využitie agentov | Isticmaalka wakiilada | Ajan Kullanımı | Використання агентів | 智能体用量 | 代理程式用量 |
| %@ %@%% left | %@ %@%% resterend | %@ Pozostało %@%% | %@ %@%% restantes | %@ Осталось %@%% | %@ Zostáva %@%% | %@ %@%% ayaa hadhay | %@ %@%% kaldı | %@ Залишилося %@%% | %@ 剩余 %@%% | %@ 剩餘 %@%% |

- [ ] **Step 4: Run the test to verify it passes**

Run the same command as in Step 2.
Expected: PASS. Then run `git diff --stat OnlySwitchRemote/Localizable.xcstrings` and confirm that only additions appear (about 4 × 125 lines) and no existing entry changed.

- [ ] **Step 5: Commit**

```bash
git add OnlySwitchRemote/Localizable.xcstrings \
  Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeStrings.swift \
  Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests.swift
git commit -m "OnlyRemote Customize: localize System Status and Agent Usage modules

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Documentation, structural checks, full verification and manual QA

**Files:**
- Modify: `ARCHITECTURE.md` (the Customize paragraph in "OnlyRemote tabs", line ~176)

- [ ] **Step 1: Update ARCHITECTURE.md**

In the paragraph that starts "The Customize tab (`Features/Customize`, `RemoteCustomizeFeature`)":

1. Replace `controls, system/app volume and display brightness.` with `controls, system/app volume, display brightness, System Status metrics and Codex/Claude Agent Usage.`
2. Replace ``(`RemoteCustomizeModuleKind.persistentID`: `control.<kind>.<value>`, `mixer.system`, `mixer.app.<bundleID>`, `brightness.<displayID>`)`` with ``(`RemoteCustomizeModuleKind.persistentID`: `control.<kind>.<value>`, `mixer.system`, `mixer.app.<bundleID>`, `brightness.<displayID>`, `status.<metric>`, `usage.<codex|claude>`, the last two in OnlyControl's format)``.
3. After the sentence ending `…or the gallery is open.`, insert: `System Monitor streams, and Codex/Claude usage is fetched, while Customize is selected and holds a matching module (never for the open gallery). The root's `systemMonitorShouldBeVisible`/`codexUsageShouldBeVisible`/`claudeUsageShouldBeVisible` extend those tabs' visibility, so they stop on leaving the page or backgrounding. Status modules are read-only; tapping a usage module sends that tab's `refreshTapped`. Both kinds are free.`

- [ ] **Step 2: Structural checks**

Run: `Scripts/check-thin-targets.sh`
Expected: exit 0.

Run: `find Modules/Sources -name '*.swift' -exec wc -l {} + | awk '$2 != "total" && $1 > 500'`
Expected: no output. `RemoteAppFeature+Sync.swift` should be about 350 lines.

Run: `grep -rnE '\b(print|debugPrint|dump|NSLog)\(' Modules/Sources/OnlyRemoteFeature/Features/Customize Modules/Sources/OnlyRemoteFeature/App`
Expected: no output.

Run: `git diff --quiet -- Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeModuleSurface.swift; echo $?`
Expected: `1`. The pre-existing uncommitted glass fix is still present and unstaged, because no task touched it.

- [ ] **Step 3: Full test run**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test`
Expected: all tests pass. Report separately, as pre-existing, any failure that also fails on `main` before this work.

Also build macOS, since the package is shared:
`xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' build`
Expected: BUILD SUCCEEDED.

- [ ] **Step 4: Manual QA** (iPhone 17 Pro and iPad Pro 13-inch simulators, light and dark mode, paired Mac or review demo)

1. Customize → + → the sheet lists "System Status" (CPU, GPU, Memory, Disk, Network) and "Agent Usage" (Codex and Claude, with their logos) after the existing sections. Neither section has a Plus badge or footer. Search "cpu" filters correctly.
2. Add CPU: it appears small, and within about 1 s it shows a ring with the current percentage that updates live. Resize it to Wide: the ring, "CPU", the percentage and the temperature (if the Mac reports one) appear. Add Network: ↓/↑ rates.
3. Add Codex: it appears wide, showing "Session (5-hour)" and "Weekly" bars. Tapping it refreshes (spinner, then data). Resize it to Small: a ring with the session % and the logo. Windows under 20 % are red.
4. Without OnlyRemote Plus, none of these open the paywall.
5. Switch to Controls and back. Background and foreground the app. Streaming resumes, and the System Monitor / Codex / Claude tabs still work as before.
6. Edit mode: the modules wiggle, tapping a usage module does nothing, and VoiceOver offers Remove / Move / sizes.
7. VoiceOver outside edit mode: a status module reads "CPU, 42%, 54 °C". A usage module reads "Codex, Session (5-hour) 73% left, Weekly 40% left", with the hint "Refresh".
8. Reduce Motion: no ring animation. Reduce Transparency: opaque cards. Accessibility text size: 150 pt cells, nothing clipped.
9. Set the simulator to German: the gallery headers read "Systemstatus" / "Agent-Nutzung", and VoiceOver reads "Sitzung (5 Stunden) 73 % übrig". This verifies the `"%@ %@%% left"` lookup.
10. With an older Mac (or by forcing `upgradeRequired` in the review demo): status modules show "Unavailable" (small) or the update message (wide), and usage modules show "Update OnlySwitch".

- [ ] **Step 5: Commit**

```bash
git add ARCHITECTURE.md
git commit -m "docs: describe System Status and Agent Usage modules on OnlyRemote Customize

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

## Self-review notes

- **Spec coverage:**

  | Requirement | Task |
  | --- | --- |
  | Place System Status modules (CPU, GPU, Memory, Disk, Network) | 1, 3, 4 |
  | Place Agent Usage modules (Codex, Claude) | 1, 2, 3, 4 |
  | Mirror OnlyControl: ids, ring, red thresholds, compact bars | 1–4 (ids `status.*`/`usage.*`, ring copy, ≥ 90 % / < 20 %) |
  | Free, never paywalled | 4 (`plusFeature == nil` tests), 5 (`statusAndUsageModulesNeverAskForPlus`, `paywall == nil`) |
  | Gallery always offers all metrics and agents | 4 (catalog tests) |
  | Live data only while shown, stop on leave/background, existing tabs unchanged | 5 (new tests and the unchanged exhaustive suites) |
  | Tap usage module refreshes; blocked in edit mode; status not operable | 3, 4, 5 |
  | Loading / unavailable / upgrade-required states | 1, 2 (presentation tests), 3 |
  | iPhone/iPad, Dynamic Type, Reduce Motion/Transparency, VoiceOver | 3, 7 (QA) |
  | Localization in 20 languages | 6 |
  | File-size limit, thin targets, logging, docs | 7 |
- **Type consistency checked:** `RemoteCustomizeAgent` (`codex`/`claude`, `title`, `imageName`), `RemoteCustomizeStatusPresentation(metric:state:)` / `(metric:content:)`, `RemoteCustomizeUsagePresentation.codex/.claude/.windowText`, `RemoteCustomizeModuleKind.systemStatus/.agentUsage/.brandImageName`, `demandsSystemMonitor/demandsCodexUsage/demandsClaudeUsage`, `RemoteCustomizeOperation.agentUsageRefreshTapped`, and `systemMonitorShouldBeVisible`/`systemMonitorVisibility(state:)` (and the codex/claude equivalents). Each is used with the same name and signature in every task.
- **Existing test churn** is limited to category and catalog expectations that enumerate all cases (Task 4), including `RemoteAppFeatureCustomizeTests.openGalleryStreamsAndRefreshesFromLiveSnapshots`. These are updated to exact new values, not weakened.

## Open risks

- **Double `visibilityChanged(false)` when leaving Customize in edit mode.** `reducePageSelected` sends `.customize(.doneTapped)` and the unconditional `false`, and the done action's `syncCustomizeDemand` may also send `false`. This is idempotent: it is one extra `setSystemMonitorStreaming(false)` or a no-op cancel. Sound Mixer and Brightness already behave the same way.
- **Re-fetch on every Customize show.** Selecting Customize with a usage module sends `visibilityChanged(true)`, which fetches. This matches the Codex/Claude tabs, but repeated page switching re-queries the Mac. If that turns out to be too chatty, a follow-up can skip the load when a recent snapshot exists. That would change the tabs too, so it is out of scope here.
- **Disk shows the first disk only.** This is the same as OnlyControl. A Mac with several volumes reports `disks.first`.
- **Tight wide usage cells.** At about 84 pt cell height, the header and two bars fit at default text sizes. `ViewThatFits` drops the header at larger sizes, and accessibility sizes use 150 pt cells.
