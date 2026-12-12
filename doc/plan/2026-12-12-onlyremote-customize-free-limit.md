# OnlyRemote Customize Free Control Limit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Free users can add up to 12 controls to each Mac’s Customize page; a new addition beyond that opens an explanatory OnlyRemote Plus paywall, while Plus users can add without this limit.

**Architecture:** Customize owns the atomic add guard and new-seed cap. Root synchronizes `customize.isEntitled` from authoritative `plusAccess.canAccess` before and after `core.reduce`, avoiding authorization races and preserving Debug bypass. A child `plusRequired(macID:)` delegate requests a paywall; gallery handoff waits for actual dismissal, retaining source Mac ID and revalidating page, Mac and entitlement before presentation.

**Tech Stack:** Swift 6, TCA, Swift Testing, existing SwiftUI paywall, manually maintained String Catalog translations.

## Implementation progress (2026-12-12)

- [x] Child quota and malformed/oversized/new-seed regressions captured expected missing-API failures before implementation.
- [x] Atomic 12-module guard after invalid/duplicate checks; Plus uncapped; only new free seeds are capped; existing saved layouts preserved.
- [x] Root copies authoritative access before and after core reduction. Source-Mac delegates, pending-dismissal repeat guard and actual sheet onDismiss revalidation prevent stale or overlapping paywalls.
- [x] Dedicated Customize paywall and general Plus marketing copy translated in all 20 languages (catalog diff is 500 additions; existing entries preserved).
- [x] Review found and fixed a cold-launch race: first-time seeds now wait in root state until an accepted initial entitlement result distinguishes unknown from free; known active access and Debug bypass proceed immediately. Existing saved layouts never wait. Pending seeds are dropped when their load context changes.
- [x] Deterministic cold-launch regressions captured missing resolution/pending-state APIs before that fix; focused verification passes **139 tests in 6 suites**.
- [x] Thin targets, source file limits and diff checks pass (root reducer remains 455 lines). Independent review reports no remaining findings.
- [x] Final full OnlyRemoteFeatureTests run: **844 tests in 57 suites passed**, xcodebuild exit 0 (`/tmp/onlyremote-free-limit-full.log`).
- [x] Simulator build/run and iPhone Debug build succeeded. Demo runtime verified the 12th addition remains in the gallery, the 13th addition dismisses the gallery and opens the dedicated quota paywall, closing the paywall preserves exactly 12 modules, and removing one then adding System Volume succeeds without a paywall. The paywall visibly explains 12 free controls and unlimited Plus placement; no purchase was performed.
- [x] Installed on Bo’s iPhone 16 Pro after retrying an interrupted device connection. Auto-launch was denied because the device is locked; opening after unlocking remains manual.
- [ ] Actual StoreKit purchase/restore and Plus-device runtime scenarios remain manual; dependency-backed regression tests cover their state transitions and uncapped placement.
- [x] Implementation, tests, localization and architecture notes committed as `82b4811`; this saved plan records the final evidence separately.

Implementation details: the root-only `CustomizeSeed` record and interception/replay live in `RemoteAppFeature+CustomizeSeed.swift`. `RemotePlusAccessFeature.State.hasResolvedEntitlement` is set only by accepted snapshots, updates, successful purchase/restore results or matching expiration. A stale response cannot release a seed. Existing exhaustive tests retain their assertions and add exact expected entitlement/resolution bits; the existing loaded-Customize fixture explicitly represents an already resolved free entitlement. No denied addition is queued after purchase.

## Global Constraints

- The limit is **12 rendered, unique modules per Mac**, covering switches, buttons, sliders, System Status and Agent Usage. Missing-source placeholders still count. Unknown IDs and duplicate stored entries do not consume invisible slots.
- Keep one constant, `RemoteCustomizeFeature.freeControlLimit = 12`, as the quota source.
- Existing saved layouts above 12 remain untouched on loading, downgrade and expiration. They remain operable under existing per-control subscription gates; only a new addition is blocked until fewer than 12 remain or Plus is active.
- First-time `.missing(seed:)` import is capped to the first 12 rendered unique modules for free users and remains uncapped for Plus. Existing `.loaded` layouts are never trimmed. No layout version or persistence ID changes.
- A duplicate addition is a no-op, even at quota: no paywall and no save. Invalid/unreadable layout additions remain no-ops.
- No cap on gallery browsing, removal, reorder, resize or entering editing. Nonmembers can still place Plus sliders within the quota; operating them retains existing Sound Mixer/Brightness paywalls.
- Current verified `RemotePlusAccessFeature.State.canAccess` is authoritative, including Debug bypass. Do not query StoreKit asynchronously per tap or introduce authorize-later actions that can race with rapid taps.
- All production code stays in `Modules/Sources/OnlyRemoteFeature`; no Mac host, widget, protocol, permission or target changes.
- Swift source files stay below 500 lines. Stage exact task files; preserve unrelated `Styled/`.
- Add every new paywall copy key in all 20 supported languages. Update `.all` marketing copy to mention unlimited Customize controls. No App Store readiness review is requested.

## File map

- `Features/Customize/RemoteCustomizeFeature.swift`: quota constant, ephemeral `State.isEntitled`, atomic add guard and `Delegate.plusRequired(macID: UUID)`.
- `Features/Customize/RemoteCustomizeFeature+Persistence.swift`: cap only new seeds before assignment and saving.
- `App/RemoteAppFeature.swift`: synchronize Customize entitlement before/after `core.reduce`; add pending source-Mac state and actual gallery-dismissal action.
- `App/RemoteAppFeature+Customize.swift`: handle child paywall delegation and guarded post-gallery-dismissal paywall opening through existing `presentPaywall`.
- `App/RemoteAppView.swift`: `.sheet(isPresented:onDismiss:)` callback for Customize gallery; avoid two sibling sheets active together.
- `Features/Subscription/RemotePlusFeature.swift`: new `.customizeControls` copy and exhaustive switches; update `.all` description.
- `OnlySwitchRemote/Localizable.xcstrings`: new and changed paywall copy in all languages.
- `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests.swift`: child quota and seed regression coverage.
- `Modules/Tests/OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests.swift`: root authoritative-access synchronization and sheet handoff coverage; use a separate focused test file if preferable.
- `Modules/Tests/OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests.swift`: verify new copy keys and all 20 translations using existing catalog test pattern.
- `ARCHITECTURE.md`: describe the free quota, existing-layout preservation and unlimited Plus placement.

### Task 1: Atomic quota and first-time seed behavior, tests first

**Interfaces:** `State.isEntitled: Bool = false`, `RemoteCustomizeFeature.freeControlLimit = 12`, and `Delegate.plusRequired(macID: UUID)`. Root is the runtime access authority; standalone child tests set the ephemeral bool directly.

- [ ] Add failing Swift Testing cases for: free 11→12 succeeds and saves once; free 12→13 emits `.delegate(.plusRequired(macID: layout.macID))` without layout/save changes; Plus 12→13 succeeds; duplicate at 12 is a no-op; all module kinds and missing-source placeholders count; unknown/duplicate stored entries do not count twice; unreadable/not-loaded additions remain no-ops.
- [ ] Add tests that loading existing 13+ entries or losing entitlement never trims; removing to 11 allows another add; `.missing(seed:)` saves exactly 12 rendered unique modules for free and all entries for Plus. Preserve existing `.loaded` order and entries.
- [ ] Run focused tests to observe expected failures, then guard before `mutate`:

```swift
guard state.canEdit, let layout = state.layout,
      layout.entries.contains(where: { $0.id == item.kind.persistentID }) == false
else { return .none }
guard state.isEntitled || state.modules.count < Self.freeControlLimit else {
    return .send(.delegate(.plusRequired(macID: layout.macID)))
}
return mutate(&state) { $0.add(item.kind, title: item.title) }
```

- [ ] In `applyLoad(.missing(seed:))`, for free access select `seed.modules.prefix(Self.freeControlLimit)` IDs and keep only those first known unique entries in rendered order. This handles malformed duplicate/unknown seed fixtures without counting invisible entries. Assign and save the capped new seed; leave `.loaded` and Plus seeds unchanged. Rerun focused tests.

### Task 2: Authoritative access and paywall handoff

**Interfaces:** Root `pendingCustomizePaywallMacID: UUID? = nil` and root intent `.customizeGalleryDidDismiss`. An initial-resolution flag and root-only pending seed preserve uncapped Plus imports when layout I/O wins the startup race. Set `state.customize.isEntitled = state.plusAccess.canAccess` immediately before and immediately after `core.reduce`.

- [ ] Add root tests with child access deliberately stale in both directions. Root active access must allow the 13th addition; root inactive access must block it. Verify purchase/restore and expiration update the child bit and subsequent add outcome without reopening Customize. Include Debug bypass with existing shared-preference isolation.
- [ ] Add a rapid-tap test: start with 11 modules, send two distinct `.customize(.addTapped)` actions before effect settling; exactly one module is added and saved, and the second requests Plus.
- [ ] Add handoff tests: blocked gallery addition closes the gallery, leaves editing active, stores source Mac ID and presents no sibling paywall yet. Only `.customizeGalleryDidDismiss` consumes pending and opens `.customizeControls`. Normal/repeated callbacks open nothing. Ignore pending when selected Mac or page changed or Plus activated; always clear pending even on stale callbacks. Off-gallery blocked adds can show directly. A delayed delegate from the old Mac is ignored even if the new Mac is also at quota.
- [ ] Implement before/after root entitlement synchronization so the child sees current root access before handling `.addTapped` or `.layoutLoaded`. Do not authorize through effects or check only in `reduceCustomize`, because the child Scope runs before that handler.
- [ ] Handle child `.delegate(.plusRequired(macID: layout.macID))` in `reduceCustomize`: first require the emitted source Mac still matches both root and child selection, Customize remains selected, access is inactive and quota is still full. If gallery is presented, record the emitted source Mac ID, close gallery and clear search while preserving editing/layout. Otherwise call `presentPaywall(.customizeControls, state: &state)`. Merge `syncCustomizeDemand` after closing the gallery.
- [ ] Add gallery `.sheet` `onDismiss` forwarding `.customizeGalleryDidDismiss`. Consume pending, then require matching selected Mac, `.customize` selected page and inactive access before presenting. Do not use a delay or activate both sibling sheets. Do not queue an automatic addition after purchase; retrying the item is validated afresh.
- [ ] Run focused root/child tests. Exact existing state expectations may need the synchronized child entitlement added; report adjustments without weakening assertions.

### Task 3: Paywall copy, translations, documentation and verification

**Interfaces:** `RemotePlusFeature.customizeControls` uses `square.grid.2x2` and existing generic active/detail messages. Suggested copy keys:

| Surface | English source |
| --- | --- |
| Subtitle | Add up to 12 controls for free. Unlock unlimited controls with OnlyRemote Plus. |
| Title | Unlimited Customize Controls |
| Description | Place more than 12 switches, buttons, sliders and status modules on each Mac’s Customize page. |
| General `.all` description | Unlimited Customize controls, Sound Mixer, Brightness, Screenshots & Record, Aphrodite personal tools and advanced trackpad gestures. |

- [ ] Add translation regression keys, implement all exhaustive `RemotePlusFeature` cases, and translate all four new/changed keys into cs, de, en, es, fil, fr, hr, it, ja, ko, nl, pl, pt-BR, ru, sk, so, tr, uk, zh-Hans and zh-Hant. Keep existing product, billing and purchase strings unchanged.
- [ ] Update architecture wording so “nonmembers can add Plus modules” clearly means within the 12-module quota, while status/usage operation remains free and only placement past 12 is a Plus benefit.
- [ ] Run focused tests, then the full suite:

```sh
rtk proxy xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests
rtk proxy Scripts/check-thin-targets.sh
rtk git diff --check
```

- [ ] Runtime-check free 12th and 13th adds from different gallery tabs, smooth gallery dismissal/paywall presentation, explanatory copy, purchase/restore retry behavior, existing 13+ layout preservation, and Plus uncapped addition. Verify controls stay available in the gallery so tapping beyond quota can explain the limit.
- [ ] Independently review quota, entitlement synchronization, first-load cap, duplicate semantics, persistence safety and sheet handoff; commit task files and the saved plan explicitly after fixes. Report actual tests and any unavailable runtime checks.

## Self-review

The requested limit and explanatory paywall are covered without changing existing per-control operation gates. The main correctness risks are checking after child mutation, asynchronous authorization races, new-layout seeding bypass, counting invisible entries, and sibling-sheet presentation collisions; each has a specific implementation rule and regression scenario above.
