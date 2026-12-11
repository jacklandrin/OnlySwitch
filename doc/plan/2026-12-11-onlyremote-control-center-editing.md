# OnlyRemote Control Center Editing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give Customize Control Center style editing: a long press enters editing, a bottom Add Controls action adds modules, tapping unoccupied space ends editing, and independent glass delete badges remain above card surfaces.

**Additional user steering:** CPU and GPU must use distinct normal colors: keep CPU blue/accent and use purple for GPU. Keep numeric percentages, metric labels and the shared critical red override.

**Architecture:** Keep edit state and validation in `RemoteCustomizeFeature`, using explicit user-intent actions that share the existing guarded edit/end behavior. SwiftUI owns recognition and hit testing only. Isolate each module's card glass before applying edit overlays, so the grid no longer extracts all card glass above normal chrome.

**Tech Stack:** Swift 6, TCA, Swift Testing, SwiftUI (iOS 18+), iOS 26 Liquid Glass with material/opaque fallbacks.

## Implementation progress (2026-12-11)

- [x] TDD: four editing-intent regressions first failed on missing action symbols.
- [x] Shared guarded edit/end reducer transitions; existing internal Edit/Done actions retained.
- [x] Toolbar editing actions removed; half-second simultaneous long press enters editing and fixed bottom Add Controls appears while editing.
- [x] Full-height explicit blank background exits editing; module shields consume taps while arranging.
- [x] Local per-card glass boundary and independent glass remove badge with a 44pt hit area; existing size/move actions retained and transient active drag reset on exit.
- [x] Focusable control/status/usage and actual Slider nodes expose Edit; combined editing cells expose Done/remove/move/size and escape. Empty state has combined Edit/Done actions.
- [x] GPU uses normal purple, CPU keeps blue/accent, saturation still overrides both with red.
- [x] Narrow reducer suite passed: 31 tests. Full remote suite passed: **816 tests in 54 suites** (`/tmp/onlyremote-editing-full-tests.log`). Thin targets, source line limits and diff checks pass.
- [x] Final integration suite: **820 tests in 55 suites passed** (`/tmp/onlyremote-gallery-full-tests.log`). Simulator build/run and final iPhone Debug build succeeded. Independent code reviews completed; gesture-mask and selected Plus contrast findings resolved.
- [x] Simulator demo verified long press on blank space enters editing, removal stays in editing, module taps stay in editing, bottom Add Controls opens the gallery, switching categories and adding CPU/GPU work, and tapping below the grid exits. Light/dark screenshots show clear card and independent delete-badge glass; all seven source categories are visible in the medium sheet. Selected Sound Mixer Plus badge remains legible.
- [x] Installed and launched on Bo’s iPhone 16 Pro; final incremental device build includes the last badge contrast adjustment.
- [ ] Hands-on drag feel, slider gesture arbitration, VoiceOver, Reduce Transparency/Motion, large Dynamic Type, iPad and landscape QA remain. Demo CPU/GPU data stayed loading, so live ring colors were checked in source rather than verified visually.
- [x] Implementation committed as `581a47c` (editing, gallery categories, CPU/GPU colors, tests and architecture notes). Saved plan committed separately.

Review details: disabled long-press recognition uses GestureMask `.subviews`, preserving descendant scroll/slider/remove/resize/drag gestures; `.none` would suppress them. The mask correction is UI-only and root's/gallery's next build compiles the final source. `RemoteMixerSlider` has an optional `onEdit` callback attached to its actual accessibility Slider, defaulting to nil for the original Sound Mixer. No user-facing strings were added.

## Global Constraints

- All production code stays in `Modules/Sources/OnlyRemoteFeature`; no target or protocol changes and no new permissions.
- Preserve existing layout persistence IDs, free/Plus behavior, selected-Mac scoping and page/background lifecycles.
- Respect Reduce Motion, Reduce Transparency, light/dark mode, Dynamic Type and 44pt edit hit areas.
- No Swift source over 500 lines. Use focused view types. New strings must have all 20 supported translations; reuse `Edit`, `Done`, `Add Controls`, `Remove` and `Size` where possible.
- Keep `editTapped`/`doneTapped` available for existing tests and internal navigation; visible toolbar Edit/Done/Add actions disappear.
- Long press must never invoke a control after editing begins. Standard slider drags and scrolling outside editing remain operable.
- Background exit must not fire when removing, resizing, adding, dragging, scrolling, tapping a card, or interacting with the presented gallery.
- VoiceOver gets custom Edit/Done actions and an escape action, preserving module remove/move/size actions.
- Preserve unrelated StreamDeck manifest and `Styled/` changes. Stage task files explicitly. Existing approval of a saved plan and TDD carries forward.

## Files and responsibilities

- `Features/Customize/RemoteCustomizeFeature.swift`: `longPressRecognized` and `backgroundTapped` actions, guarded edit state transitions.
- `Features/Customize/Views/RemoteCustomizeView.swift`: long-press entry on content and empty space, background-only exit, bottom safe-area Add Controls action, accessible edit/exit actions.
- `Features/Customize/Views/RemoteCustomizeModuleGrid.swift`: card-glass boundary inside each cell before edit chrome, stable drag behavior and active-drag cleanup.
- `Features/Customize/Views/RemoteCustomizeEditChrome.swift`: independent circular glass delete button above card content; preserve size menu and accessibility actions.
- `Features/Customize/Views/RemoteCustomizeStatusModule.swift`: separate normal GPU purple from CPU blue/accent, preserving critical red.
- `Features/Customize/Views/RemoteCustomizeToolbarButtons.swift`: delete unused toolbar view, or repurpose and rename it as a focused bottom Add Controls view.
- `App/RemoteAppView.swift`: remove Customize toolbar buttons while retaining Settings and Mac picker.
- `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests.swift`: exact edit-intent regression tests.
- `ARCHITECTURE.md`: update Customize editing description.

### Task 1: Editing state transitions, tests first

**Interfaces:** Add `RemoteCustomizeFeature.Action.longPressRecognized` and `.backgroundTapped`. The former consumes `canEdit`; the latter reuses end-edit cleanup. No additional persistent state.

- [ ] Add Swift Testing `TestStore` tests for long press with a loaded layout, long press with missing/unreadable layout, and background exit while editing. For the loaded case, reuse a local fixture as in existing tests:

```swift
await store.send(.longPressRecognized) { $0.isEditing = true }
await store.send(.moduleOperated(.controlTapped(.darkMode)))
await store.send(.backgroundTapped) { $0.isEditing = false }
```

The middle send must emit no operation delegate.

- [ ] Add a test with nonempty `searchQuery` and `isGalleryPresented` to verify end-edit cleanup matches existing `.doneTapped`; verify repeated entry and exit are idempotent and do not save.
- [ ] Run the suite and confirm the new symbols fail to compile before production changes:

```sh
rtk proxy xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests
```

- [ ] Implement the shared reducer cases:

```swift
case .editTapped, .longPressRecognized:
    guard state.canEdit else { return .none }
    state.isEditing = true
    return .none
case .doneTapped, .backgroundTapped:
    state.isEditing = false
    state.isGalleryPresented = false
    state.searchQuery = ""
    return .none
```

- [ ] Rerun the suite; retain all existing operation/persistence assertions.

### Task 2: Gesture, bottom action and independent glass chrome

**Interfaces:** Views send only `.longPressRecognized`, `.backgroundTapped`, `.addButtonTapped` and existing module actions. `RemoteCustomizeEditChrome` retains the module, edit-state and send closure inputs.

- [ ] Remove `RemoteCustomizeToolbarButtons` from `RemoteAppView` and remove its now-unused source if not reused for the bottom action.
- [ ] Move the existing Add Controls action into a bottom `.safeAreaInset(edge: .bottom)` while editing, using a labeled plus button with `.glass` on iOS 26 and `.bordered` material/opaque fallback. Keep the action clear of the home indicator and the page-tab edge affordance. Do not retain a centered duplicate Add action in empty-state UI.
- [ ] Recognize a roughly 0.5-second long press on the Customize surface, including unoccupied space, while `canEdit` and not already editing. Use composition that preserves the ScrollView and slider gestures; prefer simultaneous long-press recognition with the reducer operation guard rather than an ancestor high-priority gesture that steals slider drags.
- [ ] Put tap recognition on explicit unoccupied background surfaces, covering grid gaps and the viewport below a short grid. Do not use an ancestor simultaneous tap that also exits after child button taps. Keep the edit-mode clear interaction shield over module content and give it a tap consumer if required for background separation.
- [ ] Add accessible Edit/Done actions to the page and appropriate modules, with `.accessibilityAction(.escape)` ending editing. Long press is not the only assistive-technology path.
- [ ] Move `GlassEffectContainer` from the whole grid to the per-cell card-content boundary, before `RemoteCustomizeEditChrome` is applied. Use an outer card/chrome stack and a separate local glass boundary for overlay controls, so card glass cannot extract above the delete badge. A plain `zIndex` in the old shared container is insufficient evidence of a fix.
- [ ] Replace the opaque `minus.circle.fill` symbol treatment with a plain minus centered in a circular interactive glass button. Keep a 44pt hit frame with a roughly 22–26pt visual circle, local opaque Reduce Transparency fallback, material fallback before iOS 26, and the existing remove accessibility action. Offset the badge above the corner and preserve room at grid edges.
- [ ] Split the current combined `.cpu, .gpu` tint branch: CPU retains existing blue/accent, GPU uses purple. Verify visually in light/dark mode and retain the existing critical red branch; do not write a unit test that merely repeats SwiftUI color constants.
- [ ] Ensure card and badge treatment does not clip the resize handle or merge adjacent glass shapes, and reset transient drag state when leaving editing so a later entry starts cleanly.

### Task 3: Verification, review and delivery

- [ ] Run the focused reducer suite, then full `OnlyRemoteFeatureTests` through the same Xcode scheme. Run `rtk proxy Scripts/check-thin-targets.sh` after source-file removal/addition and `rtk git diff --check`.
- [ ] In Simulator demo or a controlled paired fixture, long press a nonselected control, slider label and blank area. Verify entry, absence of remote action, preserved normal slider dragging, and drag reordering after entry.
- [ ] Check that remove badges remain crisp above selected/unselected card glass, slider glass and status-ring glass in light and dark mode. Tap every delete/size/add control and verify editing stays active; tap a grid gap and below the last row and verify exit.
- [ ] Check empty layout, long scrolling layout, iPad/landscape, Dynamic Type, Reduce Motion/Transparency and VoiceOver enter/edit/escape actions. If the demo banner blocks the toolbar, the removed Edit toolbar dependency should no longer block entering edit.
- [ ] Update the Customize architecture paragraph, review the final diff independently, commit only task files, build/install on Bo’s iPhone 16 Pro if available, and state actual runtime evidence separately from unverified checks.

### Task 4: Discoverable gallery source tabs (additional user steering)

**Goal:** Keep Built-ins, Evolutions, Shortcuts, Sound Mixer, Brightness, System Status and Agent Usage visible above scrolling results, so other control types are discoverable without scrolling through the built-in catalog.

**Files:** `RemoteCustomizeGalleryCategory.swift`, `RemoteCustomizeCatalog+Gallery.swift`, `Views/RemoteCustomizeGalleryCategoryPicker.swift`, `Views/RemoteCustomizeGalleryCategoryGrid.swift`, `Views/RemoteCustomizeGalleryView.swift`; tests in `RemoteCustomizeGalleryCategoryTests.swift` and the localization registry/regression.

**Interfaces:** View-local `@State` selects a presentation-only `RemoteCustomizeGalleryCategory`. `RemoteCustomizeCatalog.items(in:excluding:query:)` returns unplaced items matching a trimmed case-insensitive query within that source. Persisted module category cases and IDs stay unchanged.

- [x] Write four focused tests for all seven sources, source-scoped search, placed-item exclusion and Plus requirements. Confirm TDD red: narrow xcodebuild exited 65 with missing `RemoteCustomizeGalleryCategory` / filter symbols (`/tmp/onlyremote-gallery-tdd.log`).
- [x] Add an adaptive fixed category grid above the results list. All seven sources are visible at default iPhone sizes; accessibility-size text gets a bounded scrolling header. Selected buttons expose the selected accessibility trait and scroll into view when the header needs scrolling.
- [x] Keep search and Plus footer behavior for the selected source, including empty results. Reset only result scroll position when switching sources.
- [x] Reuse `Built-ins`, `Evolutions`, `Shortcuts` translations in all existing 19 non-English locales; mark these reused entries manual and add explicit translated English. Include the labels in the Customize localization regression registry.
- [x] Final full iOS regression passed: **820 tests in 55 suites** (`/tmp/onlyremote-gallery-full-tests.log`). Thin targets and `git diff --check` pass. Review then corrected selected Plus badge contrast (visual-only; the next runtime build checks that change).
- [ ] Runtime-check the fixed header, source switching, search and empty/Plus categories.
- [ ] Complete independent review and record runtime evidence before committing.

## Self-review

The three requested visible changes are covered by Task 2; Task 1 protects edit-state and operation gating. No persistence or subscription behavior changes. The main risks are gesture arbitration, hit testing of grid gaps and full-height empty space, and Liquid Glass compositing; these require runtime checks beyond reducer tests.
