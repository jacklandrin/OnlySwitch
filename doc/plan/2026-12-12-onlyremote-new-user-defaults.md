# OnlyRemote New User Defaults and Editing Hint Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A fresh Mac setup gets Dark Mode, Radio Player, Hide Desktop and Keep Awake in Controls, plus CPU and Memory on Customize; a one-time localized hint explains long press to edit and tapping blank space to finish.

**Architecture:** A shared remote-only defaults factory supplies stable control IDs to successful missing-layout reads in Dashboard, Settings and Customize. Existing saved layouts, including intentional empty selections, are authoritative. Root owns an installation-wide editing-hint acknowledgement using the existing `@Shared(.appStorage(...))` convention; views render the hint and send dismissal intent.

**Tech Stack:** Swift 6, TCA, Swift Testing, SwiftUI, existing remote persistence clients and String Catalog.

## Implementation progress (2026-12-12)

- [x] New defaults/loading/hint tests captured missing-API compile failures before implementation.
- [x] Shared `RemoteDefaultControls` factory uses the four verified production IDs and six Customize entries in the requested order; cached titles win and absent sources stay selected.
- [x] Dashboard/Settings normalize only successful missing reads without implicit writes. Saved empty/nonempty layouts remain authoritative; pending Settings saves win. Customize imports saved Controls unchanged or uses six defaults only when both layouts are missing. Dashboard read failure produces unreadable/no-save Customize state.
- [x] `displayDescriptor(for:)` and `displayDescriptors` use disabled placeholders for only the four known defaults; real descriptors win. Dashboard and Customize use the display helper while command authorization and subscriptions remain real-catalog-only.
- [x] Root owns installation-wide hint acknowledgement and eligibility; explicit Got It or successful Edit/long press consumes it. The inline accessible hint reuses existing Got It copy, has Dynamic Type/material/opaque support, and queues the page-tabs hint behind it and keeps that hint hidden while Customize is being edited.
- [x] Both new strings have translated manual entries in all 20 languages (catalog diff: 250 additions, no existing entries modified).
- [x] Normal six-default imports no longer wait for initial membership; only seeds above 12 retain the existing deferred entitlement decision. The oversized cold-launch regressions remain intact.
- [x] Focused verification: **160 tests in 10 suites passed**. Thin targets, source line limits and diff checks pass; root reducer remains 463 lines.
- [x] Final full OnlyRemoteFeatureTests verification: **868 tests in 60 suites passed**, xcodebuild exit 0 (`/tmp/onlyremote-new-defaults-full.log`). An earlier run exposed one old pairing expectation, updated to exact missing-layout defaults, and two unchanged Brightness test-clock timeouts; both Brightness tests passed the focused follow-up and final full run.
- [ ] Independent final review, runtime hint/default checks and device delivery (root owns evidence).
- [ ] Commits (implementation worker has not committed).

Existing test updates are exact behavior changes: missing Controls storage now compares the fixed six-entry seed; a Controls read error asserts unreadable state and no save instead of saving an empty layout; switching to a genuinely new Mac compares the six defaults and their four placed control IDs. No saved-empty assertion was relaxed. Cancellation is handled before failure/default responses in the touched load paths. Demo fixtures and their legacy ID 32 were not changed.

## Global constraints and decisions

- “New” defaults mean **missing per-Mac storage**, not a global setup flag. Pairing another Mac starts its own initial layout. Existing `layout.json` and `customize-layout.json`, including empty arrays, must never be repopulated or overwritten automatically.
- Production IDs verified from `SwitchType.legacyIdentifier`: Dark Mode `.builtIn("2")`; Radio Player `.builtIn("8192")`; Hide Desktop `.builtIn("1")`; Keep Awake `.builtIn("16")`. The demo fixture incorrectly calls `32` Hide Desktop; real `32` is Screen Saver. Do not copy that fixture ID or change the remote protocol.
- Requested order is Dark Mode, Radio Player, Hide Desktop, Keep Awake, then CPU and Memory on Customize. The status IDs are `status.cpu` and `status.memory`; use each kind’s existing default size.
- Keep defaults selected even if the cached catalog is empty or a source is absent/unavailable. Filtering against an early empty catalog would permanently lose defaults. Existing descriptor guards continue preventing unsupported operations; Customize can show safe placeholders.
- Existing Customize migration behavior remains: when Customize storage is missing but a saved Controls layout exists, import that user’s Controls order/selection unchanged, including an intentional empty layout. The fixed six defaults apply when both layouts are truly missing.
- Distinguish a successful missing file from read errors. Dashboard already reports load failure separately; Settings catches failures and sends nil values. Normalize genuine missing layouts inside successful load effects, not in generic nil-handling reducers that also receive failures.
- Do not save an implicit Controls default automatically: the existing settings save path persists explicit user changes, and this avoids parallel seed writes. Customize keeps its existing save-on-first-seed behavior and entitlement-resolution/free-12 cap; six new defaults fit within that cap.
- Hint acknowledgement is once per installation/device, shared across paired Macs. A new preference flag can also educate an existing installation once; it does not change that installation’s layouts. Do not add a per-Mac hint migration or alter permissions.
- All production code stays in `Modules/Sources/OnlyRemoteFeature`; preserve `Styled/`, deployment floors, layer fixes, accessibility actions and existing Plus operation gates. Swift source files stay below 500 lines.
- All new user-facing copy needs translated values in all 20 supported languages. Reuse existing control names, `Customize` and `Got It`.

## File map

- Create `Models/RemoteDefaultControls.swift`: shared ordered IDs, existing localized fallback titles, initial Dashboard/Customize factories, and `placeholder(for:)` presentation-only descriptors for these four known defaults.
- Modify `Features/Dashboard/DashboardFeature.swift`: successful `loadSelectedMac` nil-layout normalization before `.selectedDataLoaded`.
- Modify `Features/Dashboard/DashboardView.swift`: use new `displayDescriptors` for rendered cards and empty-state checks while retaining real `visibleDescriptors` for subscriptions and operation permission.
- Modify `Features/Settings/SettingsFeature.swift`: successful `loadSelectedMac` nil-layout normalization before `.selectedMacDataLoaded`, preserving failure and pending-save behavior.
- Modify `Features/Customize/MacCustomizeLayout+Editing.swift`: nil-dashboard seeding uses the fixed six defaults; saved Dashboard import remains unchanged.
- Modify `Features/Customize/RemoteCustomizeFeature+Persistence.swift`: distinguish missing Dashboard storage from read failure before choosing the new-user default path.
- Modify `App/RemoteAppFeature.swift` and `App/RemoteAppFeature+Customize.swift`: persisted hint acknowledgement, computed visibility and dismissal/learned-entry handling.
- Modify `Features/Navigation/RemotePageContent.swift` and `Features/Customize/Views/RemoteCustomizeView.swift`: pass hint visibility/dismiss callback and show an inline hint.
- Create `Features/Customize/Views/RemoteCustomizeEditingHint.swift`: focused accessible hint card with material/opaque fallback and no gesture-blocking full-page overlay.
- Modify `OnlySwitchRemote/Localizable.xcstrings`, localization regression key list and `ARCHITECTURE.md`; add focused defaults, persistence/reducer and hint tests in `Modules/Tests/OnlyRemoteFeatureTests`.

### Task 1: Shared defaults and safe first-load behavior, tests first

**Interfaces:** `RemoteDefaultControls.orderedIDs: [RemoteControlID]`; `dashboard(macID: UUID) -> MacDashboardLayout`; `customize(macID: UUID, catalog: RemoteCatalogCache?) -> MacCustomizeLayout`.

- [ ] Write failing tests pinning the four exact IDs/order and the six Customize persistent IDs/order. Cover nil/empty catalog, unavailable descriptors, localized existing fallback titles and no replacement of existing saved empty/nonempty layouts. Verify four disabled fallback cards render without a catalog, are never subscribed/invoked even while authenticated, late real catalog replaces them in place, and unknown nondefault selected IDs remain hidden as before.
- [ ] Drive Dashboard and Settings load effects with dependencies returning a true missing layout; expect the four defaults. Drive read failures and expect their existing failure behavior, not defaults. Keep pending Settings saves authoritative.
- [ ] Add Customize persistence tests for both files missing → fixed six; saved Controls custom order → legacy import; saved Controls empty → empty Customize seed; saved Customize empty → stays empty; stale selected-Mac/generation response ignored; first seed remains within the free quota.
- [ ] Run focused tests and observe failures. Implement a shared defaults factory using production IDs:

```swift
static let orderedIDs: [RemoteControlID] = [
    .init(kind: .builtIn, value: "2"),
    .init(kind: .builtIn, value: "8192"),
    .init(kind: .builtIn, value: "1"),
    .init(kind: .builtIn, value: "16"),
]
```

- [ ] Build Dashboard defaults as `.init(macID: macID, selectedControlIDs: Set(orderedIDs), order: orderedIDs)`. Build Customize entries from these four kinds plus `.systemStatus(.cpu)` and `.systemStatus(.memory)`, taking catalog titles when present and existing localized names otherwise.
- [ ] Add Dashboard `displayDescriptors` that maps selected IDs to actual catalog descriptors or `RemoteDefaultControls.placeholder(for:)` for the four known defaults. Placeholders have `isAvailable == false`, existing localized unavailable messaging and appropriate icons. Use them only for rendering: `visibleDescriptors`, `subscriptionControlIDs` and `canTrigger` must continue consulting real catalog data.
- [ ] In successful Dashboard/Settings load effects substitute `loadedLayout ?? RemoteDefaultControls.dashboard(macID: id)` before sending the success action. Do not substitute inside catch paths or auto-save the default.
- [ ] Update `MacCustomizeLayout.seeded` only for `dashboard == nil`; keep the saved-layout branch exact. In Customize’s load effect, call that nil branch only after a successful nil Dashboard read. A Dashboard read error returns `.unreadable` without saving a Customize layout; never persist an empty seed or pretend the existing file was missing.
- [ ] Rerun focused tests. Update existing seed assertions to exact new values only where their fixture actually represents missing storage.

### Task 2: One-time editing education

**Interfaces:** Root `@Shared(.appStorage("onlyremoteDidDismissCustomizeEditingHint")) var didDismissCustomizeEditingHint = false`, computed `showsCustomizeEditingHint`, and action `.customizeEditingHintDismissed`. The new hint view takes only `onDismiss: () -> Void`.

- [ ] Add isolated `defaultAppStorage` tests for initial visibility, no-Mac/loading/unreadable states hidden, selected other page hidden, edit mode hidden, acknowledgement persisted across new state and different Macs, and successful long-press entry consuming the hint. Invalid edit attempts must not consume it.
- [ ] Implement visibility as selected Customize + valid loaded/editable state + not editing + undismissed. Explicit dismissal sets the shared flag; successful `.customize(.longPressRecognized)`/`.editTapped` handling may also set it after the child has entered edit mode.
- [ ] Add the inline hint above Customize content, using a clear heading, body and 44pt `Got It` button. Suggested new keys:

| Surface | English source |
| --- | --- |
| Heading | Customize Your Controls |
| Body | Touch and hold the screen to edit your controls. Tap an empty area to finish editing. |

- [ ] Keep VoiceOver traversal label/body/acknowledgement accessible, respect Dynamic Type and Reduce Transparency, and do not attach dismissal taps to the full page. Retain the page’s existing accessible Edit/Done/escape actions.
- [ ] Queue the existing right-edge tabs hint behind this new hint when both are eligible on Customize, so onboarding cards do not compete. Other pages retain their existing tabs hint behavior.
- [ ] Add all new keys in cs, de, en, es, fil, fr, hr, it, ja, ko, nl, pl, pt-BR, ru, sk, so, tr, uk, zh-Hans and zh-Hant; extend localization coverage and rerun focused hint/localization tests.

### Task 3: Verification and review

- [ ] Update architecture documentation with missing-per-Mac defaults, existing/empty layout preservation and installation-wide hint acknowledgement.
- [ ] Run full remote tests and structural checks:

```sh
rtk proxy xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests
rtk proxy Scripts/check-thin-targets.sh
rtk git diff --check
```

- [ ] In a controlled fresh fixture verify the requested six Customize cards and four Controls tiles, correct Radio and Hide Desktop behavior, one-time hint acknowledgement, and long-press/blank-tap editing. Verify an existing intentional empty layout remains empty. Check absent radio/catalog and older System Monitor support degrade safely.
- [ ] Independently review ID correctness, first-load versus read-failure paths, saved-empty preservation, per-Mac defaults, global hint scoping and free-quota interaction. Commit exact task files and report verified checks separately from unavailable runtime validation.

## Self-review

The requested six/four defaults are covered with a shared domain factory, while existing user choices stay authoritative. The hint follows the existing shared-preference pattern without making onboarding state a layout migration. Primary regression risks—wrong demo IDs, catalog-arrival races, read errors mistaken for absence, and intentional empty layouts being refilled—have explicit test cases above.

## Completion evidence (2026-12-12)

- TDD red build confirmed missing APIs before implementation; final full remote run passed 868 tests across 60 suites.
- Independent review found no issues. Thin-target, source-length and diff checks passed.
- Simulator build/run passed. Visually inspected the new hint; long press dismissed it and entered editing, blank tap exited, and relaunch preserved acknowledgement. Editing did not reveal the tabs hint. Demo retained its existing five-item layout as intended.
- Six/four fresh defaults, correct production IDs, absent catalog, intentional empty layouts and read failures were verified through domain/reducer integration tests; no real user layout was reset for UI checks.
- Debug iPhone build passed; device installation result recorded below.
- Installed successfully on Bo’s iPhone 16 Pro. Initial automatic launch failed with CoreDevice remoteService connection unavailable; retry result will be reported in chat.
