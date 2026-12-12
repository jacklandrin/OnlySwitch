# OnlyRemote Customize: Wide Media Player Modules Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On OnlyRemote's Customize tab, Radio Player, Apple Music and Spotify modules show the track (artwork, title, subtitle) and transport buttons (previous, play/pause, next) at **wide** size, like OnlyControl's wide player card on macOS. Newly added media modules default to wide.

**Architecture:**
- **Protocol 1.13 (`supportsMediaRemote`).** `RemoteControlStatus` gains an optional `media: RemoteMediaStatus?`: title, subtitle, isPlaying, supported commands, access state and a small artwork thumbnail with a digest. `RemoteControlAction` gains `.media(RemoteMediaCommand)`, which goes through the existing `actionRequest`/`RemoteCommandRouter` pipeline.
- **The Mac builds `media` from the existing `NowPlayingClient`.** It uses the same snapshot as OnlyControl, which never launches a player and never prompts. The artwork becomes a ≤ 120 px, ≤ 32 KiB thumbnail made on the Mac. Remote artwork is fetched only from `https` URLs, with timeout and size caps, and is cached by URL. The iPhone never fetches a URL.
- **Artwork bytes are sent once per session.** The status scheduler resends every status every 3 s without deduplication, so `RemotePeerSession` strips the artwork bytes when the same digest was already sent to that session. The iPhone restores the bytes from its previous status when the digest matches. A peer below 1.13 never receives `media`.
- **The iPhone keeps the business logic out of views.**
  - A pure `RemoteCustomizeMediaPresentation` decides the text, the buttons and whether the module is enabled.
  - `DashboardFeature.mediaCommandTapped` chooses `.media(command)` when the Mac advertises the command. Otherwise, on an older Mac, play/pause uses the existing `setState` toggle.
  - Customize forwards the tap through `RemoteCustomizeOperation.mediaCommand`, which is blocked in edit mode as before.

**Tech Stack:** Swift 6, TCA (`TestStore`), Swift Testing, SwiftUI (iOS 18+, Liquid Glass behind `#available(iOS 26, *)` through the existing `RemoteCustomizeModuleSurface`), ImageIO/CryptoKit on macOS, String Catalogs.

## Global Constraints

- User request (translated): "In OnlyRemote's Customize page, Radio, Apple Music and Spotify modules should, at wide size, show music info and media buttons like OnlyControl's wide player tile on macOS. Newly added ones default to wide." The user chose TDD: write each task's failing tests first.
- Scope is exactly three built-in ids (`RemoteControlID.kind == .builtIn`):
  - Radio Player `"8192"`
  - Spotify `"16777216"`
  - Apple Music `"33554432"`

  Background Noises (`"536870912"`), Evolutions and Shortcuts are **not** media modules.
- Sizes: media ids use `allowedSizes == [.wide, .small]`, so the default is wide. Every other control keeps `[.small, .wide]`.
  - Saved sizes are never rewritten. A stored `small` radio stays small.
  - The new-user seed's Radio Player becomes wide because it uses `kind.defaultSize`.
  - Do not change `MacCustomizeLayout.currentVersion` or any persisted id format.
- The **small** media module is unchanged: the existing `RemoteCustomizeControlTile`. The Controls tab (`ControlTileView`) is unchanged.
- Protocol:
  - `RemoteProtocolVersion.current` becomes `1.13`, and `supportsMediaRemote` is `minor >= 13`.
  - The iPhone never sends `.media` to a Mac below 1.13 (`RemoteClientSession.send` throws `.upgradeRequired`).
  - A Mac answers `.media` from a peer below 1.13 with an `actionResult` failure `.upgradeRequired` and does not close the session.
  - A Mac never sends `media` to a peer below 1.13.
  - `RemoteMessage.swift` (452 lines) is **not modified**.
- Old Mac fallback: when a status has no `media`, the wide media module shows the control title, the `secondaryInformation` subtitle, and one play/pause button that sends the existing `.setState(!isOn)`.
- Permissions:
  - Status polling uses `NowPlayingClient.snapshot`, which never prompts.
  - `.media` commands use `NowPlayingClient.perform`. For Music and Spotify this sends Apple Events exactly as the existing remote play toggle (`operateSwitch`) already does. It can therefore show the macOS Automation prompt only in the same situations the existing toggle can.
  - `requestAccess`, `openApp` and `openAutomationSettings` are **never** reachable from OnlyRemote. Commands never launch a player: `perform` returns early when the app is not running.
- Artwork:
  - The Mac produces the thumbnail: longest side ≤ 120 px; PNG if it fits (it keeps transparency), otherwise JPEG at quality 0.75, then 0.55, then 0.35; ≤ 32 KiB, otherwise no artwork.
  - Remote URLs: `https` only (the final response URL must also be `https`), 5 s request timeout, ≤ 1 MiB body, ephemeral session without cookies, at most 16 cached entries, and failures are cached too.
  - `RemoteMediaArtwork` drops oversize `data` when decoding. Title and subtitle are trimmed and truncated to 200 characters.
- Plus: media modules are free controls. No new paywall gating. The 12-module free quota is unchanged.
- Code location: all code goes into `Modules` package modules (thin targets). Mac code in `Modules/Sources/AppFeature/Features/RemoteAccess/...`, iOS code in `Modules/Sources/OnlyRemoteFeature/...`, shared contract in `Modules/Sources/RemoteCore/`. `OnlyRemoteFeature` must not import `OnlyControl`.
- No Swift source file may exceed 500 lines (test files exempt). Watch these: `RemoteClientSession.swift` (433), `RemoteReviewDemoClient.swift` (409), `DashboardFeature.swift` (394), `RemoteHost.swift` (464, not modified), `RemoteMessage.swift` (452, not modified).
- Logging: production code only uses `Logger.remote` (`Modules/Sources/Extensions/Logger++.swift`) at `.debug`/`.error`. Never log URLs, titles or artwork; keep default private redaction. No `print`, `debugPrint`, `dump` or `NSLog`.
- Localization: add five keys by hand to `OnlySwitchRemote/Localizable.xcstrings`, with `"extractionState" : "manual"` and `translated` values in all 20 languages (cs, de, en, es, fil, fr, hr, it, ja, ko, nl, pl, pt-BR, ru, sk, so, tr, uk, zh-Hans, zh-Hant). Copy the values from the macOS catalog `Localization/Localizable.xcstrings`. The keys are `Play`, `Pause`, `Next`, `Previous` and `Not Playing`. `Not Running` and `Unavailable` already exist.
- Do not touch or stage the uncommitted `doc/plan/2026-12-12-onlyremote-new-user-defaults.md` or `Styled/`.
- Git: commit only when the coordinating agent says so. Then commit directly on `main`, staging files by explicit path. Every commit message ends with exactly:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
- Commands (from the repo root `/Users/boliu/Developer/OnlySwitch`):
  - macOS package suites: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' test -only-testing:ModulesTests/<Suite>` or `-only-testing:AppFeatureTests/<Suite>`.
  - iOS suites: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/<Suite>`. If the destination is missing, use `xcrun simctl list devices available` to pick any iOS 26.x iPhone.
  - `swift test` in `Modules/` does not work (ARCHITECTURE.md).

---

## Skills & constraints (AGENTS.md phases 3–4)

**Skills that apply:**
- `swift-testing-pro` applies to every task. Use `struct` suites with `@Test`, without a `test` prefix. Write `#expect(x == false)`, not `!x`. Use `try #require`. Keep fixtures private per file. Never weaken an existing assertion; update it to the new exact value.
- `swift-concurrency-pro` applies to Tasks 2–4: the artwork actor, the `@MainActor` provider and router closures, `RemotePeerSession` actor state, and `Sendable` contract types.
- `swiftui-pro` applies to Task 7, the media module view.

`app-store-review` does not apply. `writing-plans` produced this document.

**Architecture:**
- `RemoteCore` holds the wire contract only, with no platform imports beyond Foundation.
- The Mac adapters (`NowPlayingClient`, ImageIO, URLSession) are injected as closures or clients, so tests use fakes.
- iOS views render pure presentations and send intents. The decision between `setState` and `.media` lives in `DashboardFeature`.

**Concurrency:**
- New contract types are `Sendable` value types.
- `RemoteMediaArtworkStore` is an actor. Its fetch closure is `@Sendable`, and in-flight work is held in `Task`s keyed by URL.
- Provider and router closures stay `@MainActor @Sendable`, as their neighbors are.
- No `@unchecked Sendable`, no `DispatchQueue`.

**Security and privacy:**
- The iPhone never receives URLs, only ≤ 32 KiB image bytes that the Mac re-encoded.
- The Mac fetches only `https`, with caps, and only while some peer subscribes to that control.
- Decoding is tolerant: unknown commands or access values are dropped or mapped to `.unavailable`, so a future Mac cannot break an older iPhone.
- Text is length-capped.

**Accessibility:**
- Each transport button has its own label: "Previous", "Play" or "Pause", "Next".
- Artwork is decorative.
- The module is a `.contain` container labeled with the title, whose value is the subtitle or the status.
- Dynamic Type: `ViewThatFits` falls back to a single row.
- Reduce Transparency and Increase Contrast come from `RemoteCustomizeModuleSurface`.
- Light and dark mode use semantic colors only.

**Assumptions:**
- A session's status stream is ordered and the iPhone keeps statuses for the session's lifetime, so per-session artwork deduplication is safe. A missing match simply shows the control icon until the digest changes or the next session.
- `DashboardFeature` clears statuses only on Mac selection change, which also replaces the session.

## Background facts (verified in code)

`RC/` = `Modules/Sources/RemoteCore/`, `AF/` = `Modules/Sources/AppFeature/Features/RemoteAccess/`, `RF/` = `Modules/Sources/OnlyRemoteFeature/`, `T-RF/` = `Modules/Tests/OnlyRemoteFeatureTests/`, `T-AF/` = `Modules/Tests/AppFeatureTests/RemoteAccess/`, `T-M/` = `Modules/Tests/ModulesTests/`.

| Topic | Fact | Location |
| --- | --- | --- |
| Status DTO | `RemoteControlStatus` has synthesized Codable and the memberwise public init `(id:isAvailable:unavailableReason:isOn:secondaryInformation:isProcessing:revision:updatedAt:)`. A new optional field decodes as `nil` from old Macs. Old iPhones ignore unknown keys. | `RC/RemoteControlStatus.swift` |
| Action DTO | `RemoteControlAction` has a custom Codable with keys `type`/`value`. An unknown `type` fails decoding of the whole message, so the new case needs version gating. | `RC/RemoteAction.swift` (100 lines) |
| Version | `current = 1.12`. It is pinned in `T-M/RemoteCoreTests.swift:30,47,195,218`, `T-M/RemoteTrackpadContractTests.swift:93` and `T-M/AphroditeRemoteContractTests.swift:8`. | `RC/RemoteProtocolVersion.swift` |
| Scheduler | `RemoteStatusScheduler` calls `provider.status(id, revision)` every 3 s per subscribed id and delivers **every** result to every subscribed session's sink. It has no deduplication, and the revision always increases. | `AF/Host/RemoteStatusScheduler.swift` |
| Sink | The `.subscriptionUpdate(ids)` handler passes `{ try await self.sendStatus(status) }`. `sendStatus` sends `.statusChanged`. `RemotePeerSession` is an `actor` with `negotiatedVersion`. | `AF/Host/RemotePeerSession+Messages.swift:44-48`, `AF/Host/RemotePeerSession.swift:252` |
| Action path (Mac) | `.actionRequest` → `router.perform` → `actionResult`, then `refreshRequested(controlID)`. `RemoteCommandRouter.executeBuiltIn` checks availability, then calls `validate(action:for:)`, which accepts `(Button, trigger)`, `(Switch, setState)` and `(Player, setState)`. | `AF/Host/RemotePeerSession+Messages.swift:50-61`, `AF/Commands/RemoteCommandRouter.swift` |
| Live router | `RemoteCommandRouter.live` has an exhaustive `switch action` in `runEvolution`. | `AF/Commands/RemoteCommandRouter+Live.swift:58-64` |
| Host status | `RemoteCatalogProvider.init(builtIns:makeBuiltIn:shortcutNames:evolutions:evolutionStatus:now:)` (`@MainActor`). The built-in branch returns `Self.status(for:control:revision:now:)`. A player's `isOn` is its play state, and `secondaryInformation` is the radio station (Music and Spotify send `""`). | `AF/Catalog/RemoteCatalogProvider+Live.swift` (246 lines) |
| NowPlaying | `NowPlayingClient { snapshot, perform, requestAccess, openApp, openAutomationSettings }` in `OnlyControl`. The live value `NowPlayingClient.appLive` (internal, `AppFeature`). Snapshot fields: `title?`, `subtitle?`, `artwork?` (`.image(Data)` / `.remote(URL)` / `.symbol`), `isPlaying`, `commands: Set<NowPlayingCommand>`, `access: NowPlayingAccess`. Radio artwork is a favicon `URL` (http or https) or `.symbol("radio")`. Apple Music artwork is raw `Data`. Spotify artwork is an https `*.scdn.co` URL. Without Automation access the commands are `[.playPause, .next]`. When the app is not running the snapshot is `idle(access: .appNotRunning)` with no commands. | `Modules/Sources/OnlyControl/NowPlaying/*`, `Modules/Sources/AppFeature/Features/OnlyControl/NowPlaying/*` |
| macOS wide card | 34 pt artwork plus titles (`title ?? fallback`; subtitle, else "Not Running" when the app is not running, else "Not Playing" when there is no title), then the access row and compact transport (previous, play/pause, next, hiding unsupported commands). | `Modules/Sources/OnlyControl/Views/NowPlayingCardView.swift:61-77`, `NowPlayingTitles.swift`, `NowPlayingTransportButtons.swift` |
| iOS action path | `DashboardFeature.startAction` (player → `.setState(!isOn)`), `sendAction(_:invocation:state:)`, `canTrigger(id)` (authenticated, not in flight, descriptor available, status not stale, not processing). `apply(_:to:)` accepts only higher revisions. The first live status per id replaces directly (`DashboardFeature+ConnectionEvents.swift:68-83`). | `RF/Features/Dashboard/DashboardFeature*.swift` |
| Client gate pattern | `RemoteClientSession+Trackpad.swift` throws `.upgradeRequired` when `protocolVersion` is too old. `send(_ request:)` is at `RemoteClientSession.swift:296`. | `RF/Dependencies/` |
| Customize | `RemoteCustomizeModuleKind.allowedSizes` (first = default). `MacCustomizeLayout.add`/`seeded` and `RemoteDefaultControls.customize` use `kind.defaultSize`. `RemoteCustomizeModuleView` dispatches `.control(id)` to `RemoteCustomizeControlTile`. `RemoteCustomizeOperation.ownerAction` maps to owner actions. `RemoteCustomizeFeature.moduleOperated` is ignored while `isEditing`, and `RemoteCustomizeEditChrome` also absorbs taps. Grid: 12 pt spacing, minimum cell 76 pt (150 pt at accessibility sizes); a wide module is 2×1 cells, about 179×83 pt on iPhone 17 Pro. | `RF/Features/Customize/...` |
| Pinned sizes | `T-RF/RemoteDefaultControlsTests.swift:32` expects all seed entries `.small`. `T-RF/RemoteCustomizeModuleKindTests.swift:53-58` covers `.darkMode` only (still `[.small, .wide]`). | |
| Demo | `RemoteReviewDemoRuntime` builds the same five controls in `init` (`RemoteReviewDemoClient.swift:45-50`) and in `restoreCanonicalSeed()` (`:371-377`). `send(_:)` has an exhaustive `switch invocation.request.action` (`:323-326`). Fixture helpers `makeDescriptor`/`makeStatus` are in `RemoteReviewDemoRuntime+Fixtures.swift`. | `RF/Dependencies/` |
| Localization | `RemoteCustomizeStrings.keys` and `RemoteCustomizeLocalizationTests.newKeys` enforce `translated` in 20 languages and `extractionState == "manual"` for new keys. | `RF/Features/Customize/RemoteCustomizeStrings.swift`, `T-RF/RemoteCustomizeLocalizationTests.swift` |

## Design decisions

1. **Per-session artwork deduplication instead of a separate artwork message.**
   - Without it, three wide media modules would resend up to 3 × 32 KiB every 3 s.
   - A new artwork request message would need another protocol path, and `RemoteMessage.swift` is near the 500-line limit.
   - Instead, `RemotePeerSession` keeps `sentArtworkDigests[id]` and strips `data` when the digest was already sent in this session. The digest itself always travels.
   - The iPhone (`RemoteControlStatus.restoringArtwork(from:)`) copies the bytes from its previous status for that id when the digests match. Otherwise it shows the control icon.
   - Removing an id from the subscription forgets its digest, so re-adding it resends the bytes.
2. **`media` is computed for every 1.13-capable status but stripped for older peers.** The scheduler shares one status across sessions. The cost on the Mac is one NowPlaying snapshot per media control every 3 s, only while some iPhone subscribes to it (Radio is a default, so it is usually subscribed today). Artwork fetching is non-blocking: the first poll returns no artwork, and a later poll picks up the cached thumbnail.
3. **The action-result status stays the router's own `revision: 0` status.** `DashboardFeature.apply` ignores revision 0. `refreshRequested(controlID)` immediately pushes a scheduler status with `media`.
4. **Old-Mac detection is `status.media == nil`.** A 1.13 Mac always sends `media` (possibly empty) for the three ids. An older Mac never does. No new negotiated-version plumbing into `DashboardFeature` is needed. `RemoteClientSession.send` still gates `.media` on the negotiated version as a second line of defense.
5. **Modules are disabled while the player app is not running.** The Mac marks Music and Spotify unavailable when they are not running (`isVisible`), so `canTrigger` is false. The presentation shows "Not Running" and the snapshot has no commands. No remote "Grant Access" or "Open App" button is added, which is not in scope and would mean new permission surfaces.
6. **The wide layout follows `NowPlayingCardView.wideCard`.**
   - Row 1: artwork (thumbnail or the control's catalog icon) and titles. Row 2: trailing compact transport buttons.
   - When the cell is too short for two rows (large Dynamic Type at the standard cell size), `ViewThatFits` uses one row: titles and play/pause only.
   - Transport buttons are 36×30 pt hit areas placed side by side. This is a deliberate compromise to fit a one-row-tall cell, like macOS's compact 24 pt buttons. At accessibility sizes the 150 pt cells use the two-row layout with 44 pt buttons.

## File structure

Create:
- `RC/RemoteMediaStatus.swift`: `RemoteMediaCommand`, `RemoteMediaAccess`, `RemoteMediaLimits`, `RemoteMediaArtwork`, `RemoteMediaStatus` (tolerant Codable).
- `RC/RemoteControlID+Media.swift`: the media control ids and `isMediaPlayer`.
- `AF/Media/RemoteMediaStatusMapper.swift`: maps `SwitchType` → source, `NowPlayingSnapshot` → `RemoteMediaStatus`, and the command/access enums.
- `AF/Media/RemoteMediaThumbnail.swift`: thumbnail encoder and digest (ImageIO, CryptoKit).
- `AF/Media/RemoteMediaArtworkStore.swift`: actor with a capped, cached, non-blocking artwork pipeline and the live https fetch.
- `AF/Media/RemoteMediaStatusProvider.swift`: `@MainActor` closure that combines the NowPlaying snapshot and the artwork store.
- `AF/Media/RemoteMediaStatusDelivery.swift`: per-session version stripping and artwork deduplication.
- `RF/Features/Dashboard/DashboardFeature+Media.swift`: `startMediaCommand`.
- `RF/Features/Customize/RemoteCustomizeMediaPresentation.swift`: pure presentation.
- `RF/Features/Customize/Views/RemoteCustomizeMediaModule.swift`: the wide media module view.
- `RF/Dependencies/RemoteReviewDemoRuntime+Media.swift`: demo radio fixture and command handling.
- Tests:
  - `T-M/RemoteMediaContractTests.swift`
  - `T-AF/RemoteMediaStatusMapperTests.swift`
  - `T-AF/RemoteMediaThumbnailTests.swift`
  - `T-AF/RemoteMediaArtworkStoreTests.swift`
  - `T-AF/RemoteMediaStatusDeliveryTests.swift`
  - `T-AF/RemoteMediaHostTests.swift` (router, provider, end-to-end gate)
  - `T-RF/DashboardFeatureMediaTests.swift`
  - `T-RF/RemoteCustomizeMediaPresentationTests.swift`
  - `T-RF/RemoteReviewDemoMediaTests.swift`

Modify:
- `RC/RemoteControlStatus.swift`: `media` field, `replacingMedia`, `restoringArtwork`.
- `RC/RemoteAction.swift`: `.media`, `isSupported(by:)`.
- `RC/RemoteProtocolVersion.swift`: 1.13.
- `AF/Catalog/RemoteCatalogProvider+Live.swift`: `mediaStatus` parameter and `live` wiring.
- `AF/Commands/RemoteCommandRouter.swift`, `AF/Commands/RemoteCommandRouter+Live.swift`: `performMedia`.
- `AF/Host/RemotePeerSession.swift`: `mediaDelivery` and `sendStatus`.
- `AF/Host/RemotePeerSession+Messages.swift`: the action gate and `retain`.
- `RF/Dependencies/RemoteClientSession.swift`: the `send` gate.
- `RF/Features/Dashboard/DashboardFeature.swift`, `DashboardFeature+ConnectionEvents.swift`: the new action and artwork restore.
- `RF/Features/Customize/RemoteCustomizeModuleKind.swift`, `RemoteCustomizeOperation.swift`, `Views/RemoteCustomizeModuleView.swift`, `RemoteCustomizeStrings.swift`.
- `RF/App/RemoteAppFeature+Customize.swift`: `ownerAction`.
- `RF/Dependencies/RemoteReviewDemoClient.swift`: the radio control and the `.media` case.
- `OnlySwitchRemote/Localizable.xcstrings`.
- `ARCHITECTURE.md`.
- Existing tests whose pins change: `T-M/RemoteCoreTests.swift`, `T-M/RemoteTrackpadContractTests.swift`, `T-M/AphroditeRemoteContractTests.swift`, `T-RF/RemoteDefaultControlsTests.swift`, `T-RF/RemoteCustomizeModuleKindTests.swift`, `T-RF/RemoteAppFeatureCustomizeTests.swift`, `T-RF/RemoteCustomizeFeatureTests.swift`, `T-RF/RemoteCustomizeLocalizationTests.swift`, plus any demo test that pins the demo catalog (Task 8).

---

### Task 1: RemoteCore media contract and protocol 1.13

**Files:**
- Create: `Modules/Sources/RemoteCore/RemoteMediaStatus.swift`, `Modules/Sources/RemoteCore/RemoteControlID+Media.swift`
- Modify: `Modules/Sources/RemoteCore/RemoteControlStatus.swift`, `Modules/Sources/RemoteCore/RemoteAction.swift`, `Modules/Sources/RemoteCore/RemoteProtocolVersion.swift`
- Test: `Modules/Tests/ModulesTests/RemoteMediaContractTests.swift`. Update the version pins in `RemoteCoreTests.swift` (lines 30, 47, 195, 218; at 193 change `future` to `minor: 14`), `RemoteTrackpadContractTests.swift:93` and `AphroditeRemoteContractTests.swift:8` from `minor: 12` to `minor: 13`.

**Interfaces:**
- Produces:
  - `public enum RemoteMediaCommand: String, Codable, CaseIterable, Hashable, Sendable { case playPause, next, previous }`
  - `public enum RemoteMediaAccess: String, Codable, Hashable, Sendable { case notRequired, granted, notDetermined, denied, appNotRunning, unavailable }`
  - `public enum RemoteMediaLimits { maximumTextLength = 200, maximumArtworkBytes = 32 * 1024, maximumArtworkPixelSize = 120, maximumDigestLength = 64 }`
  - `public struct RemoteMediaArtwork: Codable, Equatable, Sendable { digest: String; data: Data?; init(digest:data:); var withoutData: Self }`
  - `public struct RemoteMediaStatus: Codable, Equatable, Sendable { title: String?; subtitle: String?; isPlaying: Bool; commands: Set<RemoteMediaCommand>; access: RemoteMediaAccess; artwork: RemoteMediaArtwork?; init(title:subtitle:isPlaying:commands:access:artwork:); func replacingArtwork(_:) -> Self }`
  - `RemoteControlStatus.media: RemoteMediaStatus?` (init parameter `media: RemoteMediaStatus? = nil`, last), `func replacingMedia(_:) -> RemoteControlStatus`, `func restoringArtwork(from previous: RemoteControlStatus?) -> RemoteControlStatus`
  - `RemoteControlAction.media(RemoteMediaCommand)`, `func isSupported(by version: RemoteProtocolVersion) -> Bool`
  - `RemoteProtocolVersion.supportsMediaRemote` (`minor >= 13`), `current == 1.13`
  - `RemoteControlID.radioPlayer`, `.spotifyPlayer`, `.appleMusicPlayer`, `static let mediaPlayers: [RemoteControlID]`, `var isMediaPlayer: Bool`

- [x] **Step 1: Write the failing tests**

`Modules/Tests/ModulesTests/RemoteMediaContractTests.swift`:

```swift
import Foundation
import Testing
@testable import RemoteCore

struct RemoteMediaContractTests {
    private static let artworkBytes = Data(repeating: 7, count: 64)

    private static func media(artwork: RemoteMediaArtwork? = .init(digest: "abc", data: artworkBytes)) -> RemoteMediaStatus {
        .init(title: "Song", subtitle: "Artist", isPlaying: true,
              commands: [.playPause, .next], access: .granted, artwork: artwork)
    }

    private static func status(media: RemoteMediaStatus?, revision: UInt64 = 5) -> RemoteControlStatus {
        .init(id: .spotifyPlayer, isAvailable: true, unavailableReason: nil, isOn: true,
              secondaryInformation: "", isProcessing: false, revision: revision,
              updatedAt: Date(timeIntervalSince1970: 1_800_000_000), media: media)
    }

    @Test func protocolOneThirteenEnablesMediaRemote() {
        #expect(RemoteProtocolVersion.current == .init(major: 1, minor: 13))
        #expect(RemoteProtocolVersion(major: 1, minor: 12).supportsMediaRemote == false)
        #expect(RemoteProtocolVersion(major: 1, minor: 13).supportsMediaRemote)
    }

    @Test func mediaPlayerIDsAreTheThreeBuiltIns() {
        #expect(RemoteControlID.mediaPlayers.map(\.value) == ["8192", "33554432", "16777216"])
        #expect(RemoteControlID.mediaPlayers.allSatisfy { $0.kind == .builtIn && $0.isMediaPlayer })
        #expect(RemoteControlID(kind: .builtIn, value: "536870912").isMediaPlayer == false)   // Background Noises
        #expect(RemoteControlID(kind: .shortcut, value: "8192").isMediaPlayer == false)
    }

    @Test func statusWithMediaRoundTrips() throws {
        let status = Self.status(media: Self.media())
        let decoded = try JSONDecoder().decode(RemoteControlStatus.self, from: JSONEncoder().encode(status))
        #expect(decoded == status)
        let message = RemoteMessage.statusChanged(status)
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test func legacyStatusPayloadDecodesWithoutMedia() throws {
        let json = #"{"id":{"kind":"builtIn","value":"8192"},"isAvailable":true,"isOn":false,"#
            + #""secondaryInformation":"Jazz","isProcessing":false,"revision":3,"updatedAt":0}"#
        let decoded = try JSONDecoder().decode(RemoteControlStatus.self, from: Data(json.utf8))
        #expect(decoded.media == nil)
        #expect(decoded.secondaryInformation == "Jazz")
    }

    @Test func unknownCommandsAndAccessFromANewerMacAreTolerated() throws {
        let json = #"{"title":"  ","subtitle":"Artist","isPlaying":true,"commands":["next","shuffle"],"access":"future"}"#
        let decoded = try JSONDecoder().decode(RemoteMediaStatus.self, from: Data(json.utf8))
        #expect(decoded.title == nil)                 // blank text is dropped
        #expect(decoded.commands == [.next])
        #expect(decoded.access == .unavailable)
        #expect(decoded.artwork == nil)
    }

    @Test func limitsAreEnforcedOnInitAndDecode() throws {
        let long = String(repeating: "x", count: 500)
        let media = RemoteMediaStatus(title: long, subtitle: nil, isPlaying: false, commands: [], access: .notRequired,
                                      artwork: .init(digest: String(repeating: "d", count: 100),
                                                     data: Data(count: RemoteMediaLimits.maximumArtworkBytes + 1)))
        #expect(media.title?.count == RemoteMediaLimits.maximumTextLength)
        #expect(media.artwork?.digest.count == RemoteMediaLimits.maximumDigestLength)
        #expect(media.artwork?.data == nil)
        let oversized = #"{"digest":"a","data":""# + Data(count: RemoteMediaLimits.maximumArtworkBytes + 1).base64EncodedString() + #""}"#
        #expect(try JSONDecoder().decode(RemoteMediaArtwork.self, from: Data(oversized.utf8)).data == nil)
    }

    @Test func commandsEncodeInStableOrder() throws {
        let media = RemoteMediaStatus(title: nil, subtitle: nil, isPlaying: false,
                                      commands: [.next, .previous, .playPause], access: .granted, artwork: nil)
        let json = String(decoding: try JSONEncoder().encode(media), as: UTF8.self)
        #expect(json.contains(#""commands":["playPause","next","previous"]"#))
    }

    @Test func mediaActionRoundTripsAndIsVersionGated() throws {
        for command in RemoteMediaCommand.allCases {
            let action = RemoteControlAction.media(command)
            #expect(try JSONDecoder().decode(RemoteControlAction.self, from: JSONEncoder().encode(action)) == action)
            #expect(action.isSupported(by: .init(major: 1, minor: 12)) == false)
            #expect(action.isSupported(by: .init(major: 1, minor: 13)))
        }
        #expect(RemoteControlAction.setState(true).isSupported(by: .init(major: 1, minor: 0)))
        #expect(RemoteControlAction.trigger.isSupported(by: .init(major: 1, minor: 0)))
        let json = String(decoding: try JSONEncoder().encode(RemoteControlAction.media(.next)), as: UTF8.self)
        #expect(json.contains(#""type":"media""#) && json.contains(#""value":"next""#))
    }

    @Test func restoringArtworkCopiesBytesOnlyForTheSameDigest() {
        let full = Self.status(media: Self.media(), revision: 1)
        let digestOnly = Self.status(media: Self.media(artwork: .init(digest: "abc", data: nil)), revision: 2)
        #expect(digestOnly.restoringArtwork(from: full).media?.artwork?.data == Self.artworkBytes)
        #expect(digestOnly.restoringArtwork(from: full).revision == 2)

        let changed = Self.status(media: Self.media(artwork: .init(digest: "new", data: nil)), revision: 3)
        #expect(changed.restoringArtwork(from: full).media?.artwork?.data == nil)
        #expect(digestOnly.restoringArtwork(from: nil) == digestOnly)
        let newBytes = Self.status(media: Self.media(artwork: .init(digest: "abc", data: Data([1]))), revision: 4)
        #expect(newBytes.restoringArtwork(from: full).media?.artwork?.data == Data([1]))   // incoming bytes win
    }
}
```

- [x] **Step 2: Run the tests and confirm they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' test -only-testing:ModulesTests/RemoteMediaContractTests`
Expected: build FAILURE (`cannot find 'RemoteMediaStatus' in scope`, `type 'RemoteControlID' has no member 'spotifyPlayer'`).

- [x] **Step 3: Implement the contract**

`Modules/Sources/RemoteCore/RemoteMediaStatus.swift`:

```swift
import Foundation

public enum RemoteMediaCommand: String, Codable, CaseIterable, Hashable, Sendable {
    case playPause, next, previous
}

/// Mirrors OnlyControl's `NowPlayingAccess`; unknown values decode as `.unavailable`.
public enum RemoteMediaAccess: String, Codable, Hashable, Sendable {
    case notRequired, granted, notDetermined, denied, appNotRunning, unavailable
}

public enum RemoteMediaLimits {
    public static let maximumTextLength = 200
    public static let maximumArtworkBytes = 32 * 1024
    public static let maximumArtworkPixelSize = 120
    public static let maximumDigestLength = 64
}

/// A Mac-made thumbnail. `data` is omitted when this session already received the same `digest`.
public struct RemoteMediaArtwork: Codable, Equatable, Sendable {
    public let digest: String
    public let data: Data?

    public init(digest: String, data: Data?) {
        self.digest = String(digest.prefix(RemoteMediaLimits.maximumDigestLength))
        self.data = data.flatMap { $0.isEmpty || $0.count > RemoteMediaLimits.maximumArtworkBytes ? nil : $0 }
    }

    private enum CodingKeys: String, CodingKey { case digest, data }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(digest: try container.decode(String.self, forKey: .digest),
                  data: try container.decodeIfPresent(Data.self, forKey: .data))
    }

    public var withoutData: Self { .init(digest: digest, data: nil) }
}

/// Now-playing details for Radio Player, Apple Music and Spotify (protocol 1.13).
public struct RemoteMediaStatus: Codable, Equatable, Sendable {
    public let title: String?
    public let subtitle: String?
    public let isPlaying: Bool
    public let commands: Set<RemoteMediaCommand>
    public let access: RemoteMediaAccess
    public let artwork: RemoteMediaArtwork?

    public init(
        title: String?, subtitle: String?, isPlaying: Bool,
        commands: Set<RemoteMediaCommand>, access: RemoteMediaAccess, artwork: RemoteMediaArtwork?
    ) {
        self.title = Self.clean(title)
        self.subtitle = Self.clean(subtitle)
        self.isPlaying = isPlaying
        self.commands = commands
        self.access = access
        self.artwork = artwork
    }

    public func replacingArtwork(_ artwork: RemoteMediaArtwork?) -> Self {
        .init(title: title, subtitle: subtitle, isPlaying: isPlaying, commands: commands, access: access, artwork: artwork)
    }

    private enum CodingKeys: String, CodingKey { case title, subtitle, isPlaying, commands, access, artwork }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawCommands = try container.decodeIfPresent([String].self, forKey: .commands) ?? []
        let rawAccess = try container.decodeIfPresent(String.self, forKey: .access)
        self.init(
            title: try container.decodeIfPresent(String.self, forKey: .title),
            subtitle: try container.decodeIfPresent(String.self, forKey: .subtitle),
            isPlaying: try container.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false,
            commands: Set(rawCommands.compactMap(RemoteMediaCommand.init(rawValue:))),
            access: rawAccess.flatMap(RemoteMediaAccess.init(rawValue:)) ?? .unavailable,
            artwork: try? container.decodeIfPresent(RemoteMediaArtwork.self, forKey: .artwork)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encode(isPlaying, forKey: .isPlaying)
        try container.encode(RemoteMediaCommand.allCases.filter(commands.contains).map(\.rawValue), forKey: .commands)
        try container.encode(access, forKey: .access)
        try container.encodeIfPresent(artwork, forKey: .artwork)
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), trimmed.isEmpty == false else { return nil }
        return String(trimmed.prefix(RemoteMediaLimits.maximumTextLength))
    }
}
```

`Modules/Sources/RemoteCore/RemoteControlID+Media.swift`:

```swift
public extension RemoteControlID {
    /// `SwitchType.legacyIdentifier` values; these built-ins carry `RemoteControlStatus.media` (protocol 1.13).
    static let radioPlayer = Self(kind: .builtIn, value: "8192")
    static let appleMusicPlayer = Self(kind: .builtIn, value: "33554432")
    static let spotifyPlayer = Self(kind: .builtIn, value: "16777216")
    static let mediaPlayers: [Self] = [.radioPlayer, .appleMusicPlayer, .spotifyPlayer]

    var isMediaPlayer: Bool { Self.mediaPlayers.contains(self) }
}
```

`RemoteControlStatus.swift`:
- Add `public let media: RemoteMediaStatus?` after `updatedAt`.
- Add the init parameter `media: RemoteMediaStatus? = nil` last, and assign it.
- Keep the synthesized Codable.
- Append:

```swift
public extension RemoteControlStatus {
    func replacingMedia(_ media: RemoteMediaStatus?) -> Self {
        .init(id: id, isAvailable: isAvailable, unavailableReason: unavailableReason, isOn: isOn,
              secondaryInformation: secondaryInformation, isProcessing: isProcessing,
              revision: revision, updatedAt: updatedAt, media: media)
    }

    /// The Mac omits artwork bytes it already sent in this session; reuse the previous bytes for the same digest.
    func restoringArtwork(from previous: RemoteControlStatus?) -> Self {
        guard let media, let artwork = media.artwork, artwork.data == nil,
              let previousArtwork = previous?.media?.artwork, previousArtwork.digest == artwork.digest,
              let data = previousArtwork.data else { return self }
        return replacingMedia(media.replacingArtwork(.init(digest: artwork.digest, data: data)))
    }
}
```

`RemoteAction.swift`:
- Add `case media(RemoteMediaCommand)` to the enum and `case media` to `Kind`.
- Decoding: `case .media: self = .media(try container.decode(RemoteMediaCommand.self, forKey: .value))`.
- Encoding: `case let .media(command): try container.encode(Kind.media, forKey: .type); try container.encode(command, forKey: .value)`.
- Append:

```swift
public extension RemoteControlAction {
    /// Older Macs cannot decode newer actions, so clients must not send them.
    func isSupported(by version: RemoteProtocolVersion) -> Bool {
        if case .media = self { return version.supportsMediaRemote }
        return true
    }
}
```

`RemoteProtocolVersion.swift`:
- Set `current = Self(major: 1, minor: 13)`.
- Add:

```swift
    /// Now-playing details in control statuses and `RemoteControlAction.media` transport commands.
    public var supportsMediaRemote: Bool { minor >= 13 }
```

Update the six version pins listed under **Files**.

- [x] **Step 4: Run the tests and confirm they pass**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' test -only-testing:ModulesTests/RemoteMediaContractTests -only-testing:ModulesTests/RemoteCoreTests -only-testing:ModulesTests/RemoteTrackpadContractTests -only-testing:ModulesTests/AphroditeRemoteContractTests`
Expected: PASS. The Mac app still fails to compile until Task 3 adds the `.media` cases to the exhaustive switches in `RemoteCommandRouter` and `RemoteReviewDemoClient`. If the scheme build is blocked, do Task 3 Step 3's two `switch` additions and Task 8's `case .media` first (see their exact code), then re-run.

- [ ] **Step 5: Commit** (only when instructed)

```bash
git add Modules/Sources/RemoteCore/RemoteMediaStatus.swift Modules/Sources/RemoteCore/RemoteControlID+Media.swift Modules/Sources/RemoteCore/RemoteControlStatus.swift Modules/Sources/RemoteCore/RemoteAction.swift Modules/Sources/RemoteCore/RemoteProtocolVersion.swift Modules/Tests/ModulesTests/RemoteMediaContractTests.swift Modules/Tests/ModulesTests/RemoteCoreTests.swift Modules/Tests/ModulesTests/RemoteTrackpadContractTests.swift Modules/Tests/ModulesTests/AphroditeRemoteContractTests.swift
git commit -m "feat(remote): add protocol 1.13 media status and commands

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Mac media mapping, thumbnails and artwork store

**Files:**
- Create: `Modules/Sources/AppFeature/Features/RemoteAccess/Media/RemoteMediaStatusMapper.swift`, `.../Media/RemoteMediaThumbnail.swift`, `.../Media/RemoteMediaArtworkStore.swift`, `.../Media/RemoteMediaStatusProvider.swift`
- Test: `Modules/Tests/AppFeatureTests/RemoteAccess/RemoteMediaStatusMapperTests.swift`, `RemoteMediaThumbnailTests.swift`, `RemoteMediaArtworkStoreTests.swift`

**Interfaces:**
- Consumes: Task 1 types; `NowPlayingSnapshot`, `NowPlayingCommand`, `NowPlayingAccess`, `NowPlayingArtwork`, `NowPlayingClient`, `OnlyControlMediaSource` (module `OnlyControl`); `NowPlayingClient.appLive` (AppFeature); `SwitchType`.
- Produces:
  - `enum RemoteMediaStatusMapper { static func source(for: SwitchType) -> OnlyControlMediaSource?; static func status(from: NowPlayingSnapshot, artwork: RemoteMediaArtwork?) -> RemoteMediaStatus; static func remoteCommand(_: NowPlayingCommand) -> RemoteMediaCommand; static func nowPlayingCommand(_: RemoteMediaCommand) -> NowPlayingCommand; static func remoteAccess(_: NowPlayingAccess) -> RemoteMediaAccess }`
  - `enum RemoteMediaThumbnail { static func make(from: Data, maxPixelSize: Int = 120, maxBytes: Int = 32768) -> Data?; static func digest(_: Data) -> String }`
  - `actor RemoteMediaArtworkStore { typealias Fetch = @Sendable (URL) async throws -> Data; init(fetch:); func artwork(for: NowPlayingArtwork?) async -> RemoteMediaArtwork?; func waitForPendingFetches() async; static let shared: RemoteMediaArtworkStore }`
  - `struct RemoteMediaStatusProvider: Sendable { var status: @MainActor @Sendable (SwitchType) async -> RemoteMediaStatus?; static let unavailable; static func make(nowPlaying:artworkStore:) -> Self; static let live }`

- [x] **Step 1: Write the failing tests**

`RemoteMediaStatusMapperTests.swift`:

```swift
import Foundation
import OnlyControl
import RemoteCore
import Switches
import Testing
@testable import AppFeature

struct RemoteMediaStatusMapperTests {
    @Test func onlyRadioMusicAndSpotifyAreMediaSources() {
        #expect(RemoteMediaStatusMapper.source(for: .radioStation) == .radio)
        #expect(RemoteMediaStatusMapper.source(for: .applemusic) == .appleMusic)
        #expect(RemoteMediaStatusMapper.source(for: .spotify) == .spotify)
        #expect(RemoteMediaStatusMapper.source(for: .backNoises) == nil)
        #expect(RemoteMediaStatusMapper.source(for: .darkMode) == nil)
    }

    @Test func snapshotFieldsMapOneToOne() {
        let snapshot = NowPlayingSnapshot(
            source: .spotify, title: "Song", subtitle: "Artist", artwork: .remote(URL(string: "https://i.scdn.co/a")!),
            isPlaying: true, progress: nil, commands: [.playPause, .next], access: .denied
        )
        let artwork = RemoteMediaArtwork(digest: "d", data: Data([1]))
        #expect(RemoteMediaStatusMapper.status(from: snapshot, artwork: artwork) == RemoteMediaStatus(
            title: "Song", subtitle: "Artist", isPlaying: true, commands: [.playPause, .next], access: .denied, artwork: artwork
        ))
    }

    @Test func idleNotRunningSnapshotHasNoCommands() {
        let status = RemoteMediaStatusMapper.status(from: .idle(.appleMusic, access: .appNotRunning), artwork: nil)
        #expect(status.commands.isEmpty)
        #expect(status.access == .appNotRunning)
        #expect(status.title == nil)
    }

    @Test func enumsMapBothWays() {
        for command in RemoteMediaCommand.allCases {
            #expect(RemoteMediaStatusMapper.remoteCommand(RemoteMediaStatusMapper.nowPlayingCommand(command)) == command)
        }
        let pairs: [(NowPlayingAccess, RemoteMediaAccess)] = [
            (.notRequired, .notRequired), (.granted, .granted), (.notDetermined, .notDetermined),
            (.denied, .denied), (.appNotRunning, .appNotRunning), (.unavailable, .unavailable),
        ]
        for (local, remote) in pairs { #expect(RemoteMediaStatusMapper.remoteAccess(local) == remote) }
    }

    @MainActor
    @Test func providerCombinesSnapshotAndArtworkAndSkipsOtherSwitches() async {
        let store = RemoteMediaArtworkStore(fetch: { _ in throw URLError(.notConnectedToInternet) })
        let provider = RemoteMediaStatusProvider.make(
            nowPlaying: NowPlayingClient(snapshot: { source in
                NowPlayingSnapshot(source: source, title: "Jazz FM", subtitle: nil, artwork: .symbol("radio"),
                                   isPlaying: false, progress: nil, commands: [.playPause, .next, .previous],
                                   access: .notRequired)
            }),
            artworkStore: store
        )
        let radio = await provider.status(.radioStation)
        #expect(radio?.title == "Jazz FM")
        #expect(radio?.commands == [.playPause, .next, .previous])
        #expect(radio?.artwork == nil)
        #expect(await provider.status(.darkMode) == nil)
        #expect(await provider.status(.backNoises) == nil)
    }
}
```

`RemoteMediaThumbnailTests.swift`:

```swift
import CoreGraphics
import Foundation
import ImageIO
import RemoteCore
import Testing
import UniformTypeIdentifiers
@testable import AppFeature

struct RemoteMediaThumbnailTests {
    /// Encodes a `width`×`height` image; `noise` fills it with random pixels (worst case for compression).
    private static func png(width: Int, height: Int, noise: Bool = false) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if noise, let buffer = context.data?.assumingMemoryBound(to: UInt8.self) {
            for index in 0..<(context.bytesPerRow * height) { buffer[index] = UInt8.random(in: 0...255) }
        } else {
            context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private static func pixelSize(_ data: Data) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }

    @Test func largeImageIsScaledToTheLongestSideLimit() throws {
        let thumbnail = try #require(RemoteMediaThumbnail.make(from: try Self.png(width: 600, height: 300)))
        let (width, height) = try Self.pixelSize(thumbnail)
        #expect(max(width, height) == RemoteMediaLimits.maximumArtworkPixelSize)
        #expect(thumbnail.count <= RemoteMediaLimits.maximumArtworkBytes)
    }

    @Test func noisyImageStillFitsTheByteLimit() throws {
        let thumbnail = try #require(RemoteMediaThumbnail.make(from: try Self.png(width: 1_000, height: 1_000, noise: true)))
        #expect(thumbnail.count <= RemoteMediaLimits.maximumArtworkBytes)
    }

    @Test func undecodableOrUnfittableInputProducesNothing() throws {
        #expect(RemoteMediaThumbnail.make(from: Data("not an image".utf8)) == nil)
        #expect(RemoteMediaThumbnail.make(from: Data()) == nil)
        #expect(RemoteMediaThumbnail.make(from: try Self.png(width: 200, height: 200, noise: true), maxBytes: 16) == nil)
    }

    @Test func digestIsStableShortHex() {
        let digest = RemoteMediaThumbnail.digest(Data([1, 2, 3]))
        #expect(digest == RemoteMediaThumbnail.digest(Data([1, 2, 3])))
        #expect(digest != RemoteMediaThumbnail.digest(Data([1, 2, 4])))
        #expect(digest.count == 16)
        #expect(digest.allSatisfy(\.isHexDigit))
    }
}
```

`RemoteMediaArtworkStoreTests.swift`:

```swift
import CoreGraphics
import Foundation
import ImageIO
import OnlyControl
import RemoteCore
import Testing
import UniformTypeIdentifiers
@testable import AppFeature

struct RemoteMediaArtworkStoreTests {
    private actor FetchLog {
        private(set) var urls: [URL] = []
        func record(_ url: URL) { urls.append(url) }
    }

    private static func png() throws -> Data {
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test func localImageDataBecomesAThumbnailWithDigest() async throws {
        let store = RemoteMediaArtworkStore(fetch: { _ in Issue.record("must not fetch"); return Data() })
        let artwork = try #require(await store.artwork(for: .image(try Self.png())))
        let data = try #require(artwork.data)
        #expect(artwork.digest == RemoteMediaThumbnail.digest(data))
        #expect(await store.artwork(for: .image(try Self.png())) == artwork)
    }

    @Test func symbolsNilAndInsecureURLsNeverFetch() async {
        let log = FetchLog()
        let store = RemoteMediaArtworkStore(fetch: { url in await log.record(url); return Data() })
        #expect(await store.artwork(for: nil) == nil)
        #expect(await store.artwork(for: .symbol("radio")) == nil)
        #expect(await store.artwork(for: .remote(URL(string: "http://radio.example/icon.png")!)) == nil)
        #expect(await store.artwork(for: .remote(URL(string: "file:///etc/hosts")!)) == nil)
        await store.waitForPendingFetches()
        #expect(await log.urls.isEmpty)
    }

    @Test func httpsArtworkIsFetchedOnceWithoutBlockingThePoll() async throws {
        let log = FetchLog()
        let image = try Self.png()
        let url = URL(string: "https://i.scdn.co/image/abc")!
        let store = RemoteMediaArtworkStore(fetch: { url in await log.record(url); return image })
        #expect(await store.artwork(for: .remote(url)) == nil)   // first poll: fetch starts in the background
        await store.waitForPendingFetches()
        let artwork = try #require(await store.artwork(for: .remote(url)))
        #expect(artwork.data != nil)
        #expect(await store.artwork(for: .remote(url)) == artwork)
        #expect(await log.urls == [url])
    }

    @Test func failedAndOversizedDownloadsAreCachedAsMissing() async {
        let log = FetchLog()
        let failing = URL(string: "https://example.com/missing.png")!
        let huge = URL(string: "https://example.com/huge.png")!
        let store = RemoteMediaArtworkStore(fetch: { url in
            await log.record(url)
            if url == failing { throw URLError(.badServerResponse) }
            return Data(count: RemoteMediaArtworkStore.maximumDownloadBytes + 1)
        })
        for url in [failing, huge] {
            #expect(await store.artwork(for: .remote(url)) == nil)
            await store.waitForPendingFetches()
            #expect(await store.artwork(for: .remote(url)) == nil)
        }
        #expect(await log.urls == [failing, huge])   // not retried every poll
    }

    @Test func cacheIsBounded() async throws {
        let image = try Self.png()
        let store = RemoteMediaArtworkStore(fetch: { _ in image })
        for index in 0...RemoteMediaArtworkStore.capacity {
            _ = await store.artwork(for: .remote(URL(string: "https://example.com/\(index).png")!))
            await store.waitForPendingFetches()
        }
        #expect(await store.cachedEntryCount == RemoteMediaArtworkStore.capacity)
    }
}
```

- [x] **Step 2: Run the tests and confirm they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' test -only-testing:AppFeatureTests/RemoteMediaStatusMapperTests -only-testing:AppFeatureTests/RemoteMediaThumbnailTests -only-testing:AppFeatureTests/RemoteMediaArtworkStoreTests`
Expected: build FAILURE (`cannot find 'RemoteMediaStatusMapper' in scope`).

- [x] **Step 3: Implement**

`Media/RemoteMediaStatusMapper.swift`:

```swift
import OnlyControl
import RemoteCore
import Switches

/// Maps OnlyControl's now-playing model to the remote contract. Background Noises is not a remote media module.
enum RemoteMediaStatusMapper {
    static func source(for type: SwitchType) -> OnlyControlMediaSource? {
        switch type {
        case .radioStation: .radio
        case .applemusic: .appleMusic
        case .spotify: .spotify
        default: nil
        }
    }

    static func status(from snapshot: NowPlayingSnapshot, artwork: RemoteMediaArtwork?) -> RemoteMediaStatus {
        RemoteMediaStatus(
            title: snapshot.title, subtitle: snapshot.subtitle, isPlaying: snapshot.isPlaying,
            commands: Set(snapshot.commands.map(remoteCommand)), access: remoteAccess(snapshot.access), artwork: artwork
        )
    }

    static func remoteCommand(_ command: NowPlayingCommand) -> RemoteMediaCommand {
        switch command {
        case .playPause: .playPause
        case .next: .next
        case .previous: .previous
        }
    }

    static func nowPlayingCommand(_ command: RemoteMediaCommand) -> NowPlayingCommand {
        switch command {
        case .playPause: .playPause
        case .next: .next
        case .previous: .previous
        }
    }

    static func remoteAccess(_ access: NowPlayingAccess) -> RemoteMediaAccess {
        switch access {
        case .notRequired: .notRequired
        case .granted: .granted
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .appNotRunning: .appNotRunning
        case .unavailable: .unavailable
        }
    }
}
```

`Media/RemoteMediaThumbnail.swift`:

```swift
import CryptoKit
import Foundation
import ImageIO
import RemoteCore
import UniformTypeIdentifiers

/// Re-encodes artwork into a small image the iPhone can show without fetching anything.
enum RemoteMediaThumbnail {
    static func make(
        from data: Data,
        maxPixelSize: Int = RemoteMediaLimits.maximumArtworkPixelSize,
        maxBytes: Int = RemoteMediaLimits.maximumArtworkBytes
    ) -> Data? {
        guard data.isEmpty == false,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
              ] as CFDictionary)
        else { return nil }
        // PNG keeps transparent favicons; photos usually need JPEG to fit.
        if let png = encode(image, type: .png, quality: nil), png.count <= maxBytes { return png }
        for quality in [0.75, 0.55, 0.35] {
            if let jpeg = encode(image, type: .jpeg, quality: quality), jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }

    /// 16 hex characters of SHA-256; identifies the thumbnail bytes within a session.
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func encode(_ image: CGImage, type: UTType, quality: Double?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else { return nil }
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
```

`Media/RemoteMediaArtworkStore.swift`:

```swift
import Extensions
import Foundation
import OnlyControl
import RemoteCore

/// Turns now-playing artwork into cached thumbnails. Remote images are fetched in the background
/// (https only, capped), so a status poll never waits on the network.
actor RemoteMediaArtworkStore {
    typealias Fetch = @Sendable (URL) async throws -> Data

    static let capacity = 16
    static let maximumDownloadBytes = 1_048_576
    static let shared = RemoteMediaArtworkStore(fetch: liveFetch)

    private let fetch: Fetch
    /// `nil` values remember failures so they are not retried every poll.
    private var cache: [String: RemoteMediaArtwork?] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<Void, Never>] = [:]

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
    }

    var cachedEntryCount: Int { cache.count }

    func artwork(for artwork: NowPlayingArtwork?) async -> RemoteMediaArtwork? {
        switch artwork {
        case nil, .symbol:
            return nil
        case let .image(data):
            let key = "image:" + RemoteMediaThumbnail.digest(data)
            if let entry = cache[key] { return entry }
            let result = Self.thumbnailArtwork(from: data)
            remember(result, for: key)
            return result
        case let .remote(url):
            guard url.scheme?.lowercased() == "https" else { return nil }
            let key = "url:" + url.absoluteString
            if let entry = cache[key] { return entry }
            if inFlight[key] == nil {
                inFlight[key] = Task { [fetch] in
                    let data = try? await fetch(url)
                    let result = data.flatMap { $0.count <= Self.maximumDownloadBytes ? Self.thumbnailArtwork(from: $0) : nil }
                    self.finish(key, result)
                }
            }
            return nil
        }
    }

    /// Test hook: waits for background downloads started so far.
    func waitForPendingFetches() async {
        for task in Array(inFlight.values) { await task.value }
    }

    private func finish(_ key: String, _ result: RemoteMediaArtwork?) {
        inFlight[key] = nil
        if result == nil { Logger.remote.debug("Media artwork unavailable") }
        remember(result, for: key)
    }

    private func remember(_ result: RemoteMediaArtwork?, for key: String) {
        if cache.updateValue(result, forKey: key) == nil { order.append(key) }
        while order.count > Self.capacity { cache[order.removeFirst()] = nil }
    }

    private static func thumbnailArtwork(from data: Data) -> RemoteMediaArtwork? {
        RemoteMediaThumbnail.make(from: data).map { RemoteMediaArtwork(digest: RemoteMediaThumbnail.digest($0), data: $0) }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    static let liveFetch: Fetch = { url in
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.url?.scheme?.lowercased() == "https",
              http.expectedContentLength <= Int64(maximumDownloadBytes) else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > maximumDownloadBytes { throw URLError(.dataLengthExceedsMaximum) }
        }
        return data
    }
}
```

> Note: `cache[order.removeFirst()] = nil` on a `[String: RemoteMediaArtwork?]` dictionary **removes** the key (assigning `nil` to a dictionary subscript always removes it). `updateValue(nil, forKey:)` stores a cached failure. Both are intended.

`Media/RemoteMediaStatusProvider.swift`:

```swift
import OnlyControl
import RemoteCore
import Switches

/// Now-playing details for the three remote media controls. Never launches a player or prompts.
struct RemoteMediaStatusProvider: Sendable {
    var status: @MainActor @Sendable (SwitchType) async -> RemoteMediaStatus?

    static let unavailable = Self { _ in nil }

    static func make(nowPlaying: NowPlayingClient, artworkStore: RemoteMediaArtworkStore) -> Self {
        Self { type in
            guard let source = RemoteMediaStatusMapper.source(for: type) else { return nil }
            let snapshot = await nowPlaying.snapshot(source)
            let artwork = await artworkStore.artwork(for: snapshot.artwork)
            return RemoteMediaStatusMapper.status(from: snapshot, artwork: artwork)
        }
    }

    static let live = make(nowPlaying: .appLive, artworkStore: .shared)
}
```

- [x] **Step 4: Run the tests and confirm they pass** (same command as Step 2). Expected: PASS.

- [ ] **Step 5: Commit** (only when instructed): the four source files and three test files, message `feat(remote): build media status and artwork thumbnails on the Mac`, ending with the Co-Authored-By line.

---

### Task 3: Mac host wiring (status, commands, per-session delivery, gate)

**Files:**
- Create: `Modules/Sources/AppFeature/Features/RemoteAccess/Media/RemoteMediaStatusDelivery.swift`
- Modify:
  - `AF/Catalog/RemoteCatalogProvider+Live.swift` (init lines 8-15, built-in branch lines 26-40, `live` lines 74-90)
  - `AF/Commands/RemoteCommandRouter.swift` (stored properties, init, `executeBuiltIn` lines 126-133)
  - `AF/Commands/RemoteCommandRouter+Live.swift` (`runEvolution` switch, new `performMedia`)
  - `AF/Host/RemotePeerSession.swift` (property and `sendStatus`)
  - `AF/Host/RemotePeerSession+Messages.swift` (`.subscriptionUpdate`, `.actionRequest`)
- Test: `Modules/Tests/AppFeatureTests/RemoteAccess/RemoteMediaStatusDeliveryTests.swift`, `Modules/Tests/AppFeatureTests/RemoteAccess/RemoteMediaHostTests.swift`

**Interfaces:**
- Consumes: Tasks 1–2.
- Produces:
  - `struct RemoteMediaStatusDelivery: Sendable { mutating func prepare(_: RemoteControlStatus, supportsMedia: Bool) -> RemoteControlStatus; mutating func retain(_: Set<RemoteControlID>) }`
  - `RemoteCatalogProvider.init(..., evolutionStatus:, mediaStatus: @escaping @MainActor @Sendable (SwitchType) async -> RemoteMediaStatus? = { _ in nil }, now:)`
  - `RemoteCommandRouter.init(..., runEvolution:, performMedia: @escaping @MainActor @Sendable (RemoteMediaCommand, OnlyControlMediaSource) async throws -> Void = { _, _ in throw actionNotSupported }, cache:)`

- [x] **Step 1: Write the failing tests**

`RemoteMediaStatusDeliveryTests.swift`:

```swift
import Foundation
import RemoteCore
import Testing
@testable import AppFeature

struct RemoteMediaStatusDeliveryTests {
    private static func status(_ id: RemoteControlID = .radioPlayer, digest: String?, data: Data? = Data([1, 2])) -> RemoteControlStatus {
        let artwork = digest.map { RemoteMediaArtwork(digest: $0, data: data) }
        return RemoteControlStatus(
            id: id, isAvailable: true, unavailableReason: nil, isOn: true, secondaryInformation: "Jazz",
            isProcessing: false, revision: 1, updatedAt: .init(timeIntervalSince1970: 0),
            media: .init(title: "Jazz", subtitle: nil, isPlaying: true, commands: [.playPause], access: .notRequired, artwork: artwork)
        )
    }

    @Test func legacyPeersNeverReceiveMedia() {
        var delivery = RemoteMediaStatusDelivery()
        let prepared = delivery.prepare(Self.status(digest: "a"), supportsMedia: false)
        #expect(prepared.media == nil)
        #expect(prepared.secondaryInformation == "Jazz")
    }

    @Test func artworkBytesAreSentOncePerDigest() {
        var delivery = RemoteMediaStatusDelivery()
        #expect(delivery.prepare(Self.status(digest: "a"), supportsMedia: true).media?.artwork?.data == Data([1, 2]))
        let repeated = delivery.prepare(Self.status(digest: "a"), supportsMedia: true)
        #expect(repeated.media?.artwork == RemoteMediaArtwork(digest: "a", data: nil))
        #expect(repeated.media?.title == "Jazz")
        #expect(delivery.prepare(Self.status(digest: "b"), supportsMedia: true).media?.artwork?.data == Data([1, 2]))
    }

    @Test func artworkLossOrUnsubscribeForgetsTheDigest() {
        var delivery = RemoteMediaStatusDelivery()
        _ = delivery.prepare(Self.status(digest: "a"), supportsMedia: true)
        _ = delivery.prepare(Self.status(digest: nil), supportsMedia: true)
        #expect(delivery.prepare(Self.status(digest: "a"), supportsMedia: true).media?.artwork?.data != nil)

        _ = delivery.prepare(Self.status(.spotifyPlayer, digest: "s"), supportsMedia: true)
        delivery.retain([.radioPlayer])
        #expect(delivery.prepare(Self.status(.spotifyPlayer, digest: "s"), supportsMedia: true).media?.artwork?.data != nil)
        #expect(delivery.prepare(Self.status(digest: "a"), supportsMedia: true).media?.artwork?.data == nil)
    }

    @Test func idsAreTrackedIndependently() {
        var delivery = RemoteMediaStatusDelivery()
        _ = delivery.prepare(Self.status(.radioPlayer, digest: "x"), supportsMedia: true)
        #expect(delivery.prepare(Self.status(.spotifyPlayer, digest: "x"), supportsMedia: true).media?.artwork?.data != nil)
    }
}
```

`RemoteMediaHostTests.swift` (router, provider and end-to-end; reuse `FakeSwitch` from `RemoteMacTestValues.swift` and `RemoteHostTestClient`):

```swift
import Foundation
import OnlyControl
import RemoteCore
import Switches
import Testing
@testable import AppFeature

@MainActor
private final class MediaCommandLog {
    var commands: [(RemoteMediaCommand, OnlyControlMediaSource)] = []
}

private func request(_ id: RemoteControlID, _ action: RemoteControlAction) -> RemoteActionRequest {
    .init(requestID: UUID(), controlID: id, action: action)
}

@MainActor
struct RemoteMediaRouterTests {
    @Test func mediaCommandRunsThroughNowPlayingForTheThreePlayers() async {
        let log = MediaCommandLog()
        let cases: [(SwitchType, RemoteControlID, OnlyControlMediaSource)] = [
            (.radioStation, .radioPlayer, .radio), (.applemusic, .appleMusicPlayer, .appleMusic), (.spotify, .spotifyPlayer, .spotify),
        ]
        for (type, id, source) in cases {
            let control = FakeSwitch(type: type, visible: true)
            let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                             performMedia: { command, source in log.commands.append((command, source)) })
            let result = await router.perform(request(id, .media(.next)))
            #expect(result.error == nil)
            #expect(control.operationCount == 0)
            #expect(log.commands.last?.0 == .next)
            #expect(log.commands.last?.1 == source)
        }
    }

    @Test func mediaCommandIsRejectedForOtherControls() async {
        let log = MediaCommandLog()
        for type in [SwitchType.darkMode, .backNoises] {
            let control = FakeSwitch(type: type, visible: true)
            let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                             performMedia: { command, source in log.commands.append((command, source)) })
            let result = await router.perform(request(.init(kind: .builtIn, value: String(type.legacyIdentifier)), .media(.playPause)))
            #expect(result.error?.code == .actionNotSupported)
        }
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in nil },
                                         installedShortcutNames: { ["Focus"] },
                                         performMedia: { command, source in log.commands.append((command, source)) })
        #expect(await router.perform(request(.init(kind: .shortcut, value: "Focus"), .media(.next))).error?.code == .actionNotSupported)
        #expect(log.commands.isEmpty)
    }

    @Test func unavailablePlayerIsRejectedBeforeRunning() async {
        let log = MediaCommandLog()
        let control = FakeSwitch(type: .spotify, visible: false)
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                         performMedia: { command, source in log.commands.append((command, source)) })
        #expect(await router.perform(request(.spotifyPlayer, .media(.playPause))).error?.code == .controlUnavailable)
        #expect(log.commands.isEmpty)
    }

    @Test func existingPlayerToggleStillUsesSetState() async {
        let control = FakeSwitch(type: .radioStation, visible: true)
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                         performMedia: { _, _ in Issue.record("must not run") })
        #expect(await router.perform(request(.radioPlayer, .setState(true))).error == nil)
        #expect(control.operationCount == 1)
    }

    @Test func providerAttachesMediaOnlyToMediaPlayers() async throws {
        let media = RemoteMediaStatus(title: "Jazz FM", subtitle: nil, isPlaying: true, commands: [.playPause],
                                      access: .notRequired, artwork: nil)
        let provider = RemoteCatalogProvider(
            builtIns: { [.radioStation, .darkMode] },
            makeBuiltIn: { FakeSwitch(type: $0, visible: true) },
            shortcutNames: { [] },
            evolutions: { [] },
            mediaStatus: { $0 == .radioStation ? media : nil }
        )
        #expect(try await provider.status(.radioPlayer, 7).media == media)
        #expect(try await provider.status(.radioPlayer, 7).revision == 7)
        #expect(try await provider.status(.init(kind: .builtIn, value: "2"), 8).media == nil)
    }
}

struct RemoteMediaHostTests {
    private static let pairingCode = "ABCDEFGH2345"
    private static let media = RemoteMediaStatus(
        title: "Jazz FM", subtitle: "Live", isPlaying: true, commands: [.playPause, .next],
        access: .notRequired, artwork: .init(digest: "d1", data: Data([9, 9]))
    )

    private func connect(version: RemoteProtocolVersion, log: MediaCommandLog) async throws -> (RemoteHost, RemoteHostTestClient) {
        let descriptor = RemoteControlDescriptor(
            id: .radioPlayer, title: "Radio Player", behavior: .player, icon: .systemSymbol("radio"),
            isAvailable: true, unavailableReason: nil, isDestructive: false,
            supportsStatus: true, supportsSecondaryInformation: true
        )
        let (router, provider) = await MainActor.run {
            let control = FakeSwitch(type: .radioStation, visible: true)
            let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                             performMedia: { command, source in log.commands.append((command, source)) })
            let provider = RemoteCatalogProvider(
                catalog: { [descriptor] },
                status: { id, revision in
                    RemoteControlStatus(id: id, isAvailable: true, unavailableReason: nil, isOn: true,
                                        secondaryInformation: "Jazz FM", isProcessing: false, revision: revision,
                                        updatedAt: .now, media: Self.media)
                }
            )
            return (router, provider)
        }
        let host = RemoteHost.testing(catalog: [descriptor], catalogProvider: provider, router: router, pairingCode: Self.pairingCode)
        let endpoint = try await host.startForTesting(port: 0)
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: version)
        try await client.pair(code: Self.pairingCode)
        return (host, client)
    }

    @Test(.timeLimit(.minutes(1)))
    func currentPeerReceivesMediaAndCanSendCommands() async throws {
        let log = await MediaCommandLog()
        let (host, client) = try await connect(version: .current, log: log)
        defer { Task { await host.stop() } }
        try await client.subscribe([.radioPlayer])
        #expect(try await client.nextStatus(for: .radioPlayer).media == Self.media)
        let result = try await client.send(request(.radioPlayer, .media(.next)))
        #expect(result.error == nil)
        #expect(await MainActor.run { log.commands.map { $0.0 } } == [.next])
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyPeerGetsNoMediaAndMediaActionsAskForAnUpgrade() async throws {
        let log = await MediaCommandLog()
        let (host, client) = try await connect(version: .init(major: 1, minor: 12), log: log)
        defer { Task { await host.stop() } }
        try await client.subscribe([.radioPlayer])
        let status = try await client.nextStatus(for: .radioPlayer)
        #expect(status.media == nil)
        #expect(status.secondaryInformation == "Jazz FM")
        let result = try await client.send(request(.radioPlayer, .media(.playPause)))
        #expect(result.error?.code == .upgradeRequired)
        try await client.sendMessage(.ping(5))   // the session stays open
        #expect(try await client.nextMessage() == .pong(5))
        #expect(await MainActor.run { log.commands.isEmpty })
        await client.close()
    }
}
```

> If `RemoteActionResult.error` is not visible from this file, it is the test helper in `RemoteMacTestValues.swift:37`, which is internal to the test target, so it is visible. If `RemoteHostTestClient.send` waits for an `actionResult` while status pushes interleave, use it as is: it already skips unrelated messages (see `RemoteHostTestClient.swift:197`).

- [x] **Step 2: Run the tests and confirm they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' test -only-testing:AppFeatureTests/RemoteMediaStatusDeliveryTests -only-testing:AppFeatureTests/RemoteMediaRouterTests -only-testing:AppFeatureTests/RemoteMediaHostTests`
Expected: build FAILURE (`extra argument 'performMedia'`, `cannot find 'RemoteMediaStatusDelivery'`).

- [x] **Step 3: Implement**

`Media/RemoteMediaStatusDelivery.swift`:

```swift
import RemoteCore

/// Per-session shaping of control statuses: peers below 1.13 never see `media`, and artwork bytes
/// go to a session only once per digest (the iPhone restores them with `restoringArtwork(from:)`).
struct RemoteMediaStatusDelivery: Sendable {
    private var sentArtworkDigests: [RemoteControlID: String] = [:]

    mutating func prepare(_ status: RemoteControlStatus, supportsMedia: Bool) -> RemoteControlStatus {
        guard let media = status.media else { return status }
        guard supportsMedia else { return status.replacingMedia(nil) }
        guard let artwork = media.artwork, artwork.data != nil else {
            if media.artwork == nil { sentArtworkDigests[status.id] = nil }
            return status
        }
        if sentArtworkDigests[status.id] == artwork.digest {
            return status.replacingMedia(media.replacingArtwork(artwork.withoutData))
        }
        sentArtworkDigests[status.id] = artwork.digest
        return status
    }

    mutating func retain(_ ids: Set<RemoteControlID>) {
        sentArtworkDigests = sentArtworkDigests.filter { ids.contains($0.key) }
    }
}
```

`RemotePeerSession.swift`:
- Add the stored property `var mediaDelivery = RemoteMediaStatusDelivery()` next to `negotiatedVersion`.
- Replace `sendStatus`:

```swift
    func sendStatus(_ status: RemoteControlStatus) async throws {
        let prepared = mediaDelivery.prepare(status, supportsMedia: negotiatedVersion?.supportsMediaRemote == true)
        try await sendEncrypted(.statusChanged(prepared))
    }
```

`RemotePeerSession+Messages.swift`:
- In `.subscriptionUpdate(ids)`, add `mediaDelivery.retain(ids)` as the first line.
- In `.actionRequest(request)`, insert before `router.perform`:

```swift
            guard request.action.isSupported(by: negotiatedVersion ?? .init(major: 1, minor: 0)) else {
                let error = RemoteProtocolError(code: .upgradeRequired, message: "Media controls require a newer OnlyRemote")
                try await sendEncrypted(.actionResult(.init(requestID: request.requestID, result: .failure(error))))
                return
            }
```

`RemoteCatalogProvider+Live.swift`:
- Add the parameter `mediaStatus: @escaping @MainActor @Sendable (SwitchType) async -> RemoteMediaStatus? = { _ in nil },` between `evolutionStatus` and `now`.
- In the `.builtIn` branch:

```swift
                let base = await Self.status(for: type, control: makeBuiltIn(type), revision: revision, now: now())
                return base.replacingMedia(await mediaStatus(type))
```

- In `live`, add `mediaStatus: RemoteMediaStatusProvider.live.status,`.

`RemoteCommandRouter.swift`:
- Add `private let performMedia: @MainActor @Sendable (RemoteMediaCommand, OnlyControlMediaSource) async throws -> Void`.
- Add the init parameter after `runEvolution`, with this default:

```swift
        performMedia: @escaping @MainActor @Sendable (RemoteMediaCommand, OnlyControlMediaSource) async throws -> Void = { _, _ in
            throw RemoteProtocolError(code: .actionNotSupported, message: "Media actions are unavailable")
        },
```

- Assign it.
- In `executeBuiltIn`, replace `try validate(action:...)` and the following `switch request.action { ... }` with:

```swift
        if case let .media(command) = request.action {
            guard let source = RemoteMediaStatusMapper.source(for: type) else { throw actionNotSupported() }
            try await performMedia(command, source)
        } else {
            try validate(action: request.action, for: type.barInfo().controlType)
            switch request.action {
            case let .setState(isOn):
                try await control.operateSwitch(isOn: isOn)
            case .trigger:
                try await control.operateSwitch(isOn: true)
            case .media:
                break   // handled above
            }
        }
```

`validate` is unchanged. Its `default` already rejects `.media`, so Evolution players reject it. The `.shortcut` branch already requires `.trigger`.

`RemoteCommandRouter+Live.swift`:
- In `runEvolution`, add `case .media: throw RemoteProtocolError(code: .actionNotSupported, message: "This action is not supported by the control")`.
- Add the argument:

```swift
            performMedia: { command, source in
                // Same Apple Events as the existing remote play toggle; never requests access or launches apps.
                await NowPlayingClient.appLive.perform(RemoteMediaStatusMapper.nowPlayingCommand(command), source)
            },
```

Add `import OnlyControl` to `RemoteCommandRouter+Live.swift`. `RemoteCommandRouter.swift` already imports it.

- [x] **Step 4: Run the tests and confirm they pass** (Step 2 command plus `-only-testing:AppFeatureTests/RemoteCommandRouterTests -only-testing:AppFeatureTests/RemoteCatalogProviderTests -only-testing:AppFeatureTests/RemoteHostIntegrationTests`). Expected: PASS.

- [ ] **Step 5: Commit** (only when instructed): message `feat(remote): stream media status and route media commands on the Mac`.

---

### Task 4: iPhone client gate and Dashboard media command routing

**Files:**
- Create: `Modules/Sources/OnlyRemoteFeature/Features/Dashboard/DashboardFeature+Media.swift`
- Modify:
  - `RF/Dependencies/RemoteClientSession.swift:296` (`send`)
  - `RF/Features/Dashboard/DashboardFeature.swift`: `Action` enum, reducer switch next to `.tileTapped`, `apply`
  - `RF/Features/Dashboard/DashboardFeature+ConnectionEvents.swift:68-83`
- Test: `Modules/Tests/OnlyRemoteFeatureTests/DashboardFeatureMediaTests.swift`

**Interfaces:**
- Consumes: `RemoteControlAction.media`, `isSupported(by:)`, `RemoteControlStatus.restoringArtwork(from:)`.
- Produces: `DashboardFeature.Action.mediaCommandTapped(RemoteControlID, RemoteMediaCommand)`, `func startMediaCommand(_ id: RemoteControlID, command: RemoteMediaCommand, state: inout State) -> Effect<Action>`.

- [x] **Step 1: Write the failing tests**

`DashboardFeatureMediaTests.swift`:

```swift
import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

private actor SentRequests {
    private(set) var values: [RemoteActionRequest] = []
    func record(_ invocation: RemoteActionInvocation) -> RemoteActionResult {
        values.append(invocation.request)
        return .init(requestID: invocation.request.requestID, result: .success(nil))
    }
}

@MainActor
struct DashboardFeatureMediaTests {
    private let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000901")!
    private let mac = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000902")!, displayName: "Studio",
                                lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

    private func media(commands: Set<RemoteMediaCommand>, artwork: RemoteMediaArtwork? = nil) -> RemoteMediaStatus {
        .init(title: "Song", subtitle: "Artist", isPlaying: true, commands: commands, access: .granted, artwork: artwork)
    }

    private func status(_ id: RemoteControlID, isOn: Bool, revision: UInt64, media: RemoteMediaStatus?) -> RemoteControlStatus {
        .init(id: id, isAvailable: true, unavailableReason: nil, isOn: isOn, secondaryInformation: nil,
              isProcessing: false, revision: revision, updatedAt: .init(timeIntervalSince1970: TimeInterval(revision)), media: media)
    }

    private func state(_ id: RemoteControlID, behavior: RemoteControlDescriptor.Behavior = .player,
                       status: RemoteControlStatus) -> DashboardFeature.State {
        let descriptor = RemoteControlDescriptor(id: id, title: "Player", behavior: behavior, icon: .systemSymbol("radio"),
                                                 isAvailable: true, unavailableReason: nil, isDestructive: false,
                                                 supportsStatus: true, supportsSecondaryInformation: true)
        var state = DashboardFeature.State(pairedMacs: [mac], selectedMacID: mac.id, descriptors: [descriptor],
                                           statuses: [id: .init(value: status, isStale: false)],
                                           orderedSelectedIDs: [id], connectionState: .authenticated)
        state.activeSessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000903")!
        state.liveStatusControlIDs = [id]
        return state
    }

    private func makeStore(_ state: DashboardFeature.State, sent: SentRequests) -> TestStoreOf<DashboardFeature> {
        TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { await sent.record($0) }
        }
    }

    @Test func advertisedCommandIsSentAsMediaAction() async {
        let sent = SentRequests()
        let store = makeStore(state(.spotifyPlayer, status: status(.spotifyPlayer, isOn: true, revision: 2,
                                                                media: media(commands: [.playPause, .next]))), sent: sent)
        await store.send(.mediaCommandTapped(.spotifyPlayer, .next)) {
            $0.requestsInFlight = [.spotifyPlayer]
            $0.requestIDs = [.spotifyPlayer: requestID]
        }
        await store.receive(.actionResponse(.spotifyPlayer, requestID, .success(.init(requestID: requestID, result: .success(nil))))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
        }
        #expect(await sent.values.map(\.action) == [.media(.next)])
    }

    @Test func unadvertisedCommandDoesNothing() async {
        let sent = SentRequests()
        let store = makeStore(state(.appleMusicPlayer, status: status(.appleMusicPlayer, isOn: true, revision: 2,
                                                                   media: media(commands: [.playPause, .next]))), sent: sent)
        await store.send(.mediaCommandTapped(.appleMusicPlayer, .previous))
        #expect(await sent.values.isEmpty)
    }

    @Test func olderMacFallsBackToTheExistingPlayToggle() async {
        let sent = SentRequests()
        let store = makeStore(state(.radioPlayer, status: status(.radioPlayer, isOn: false, revision: 2, media: nil)), sent: sent)
        await store.send(.mediaCommandTapped(.radioPlayer, .next))   // no skip on an old Mac
        await store.send(.mediaCommandTapped(.radioPlayer, .playPause)) {
            $0.requestsInFlight = [.radioPlayer]
            $0.requestIDs = [.radioPlayer: requestID]
        }
        await store.receive(.actionResponse(.radioPlayer, requestID, .success(.init(requestID: requestID, result: .success(nil))))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
        }
        #expect(await sent.values.map(\.action) == [.setState(true)])
    }

    @Test func nonMediaOrUnoperableControlsIgnoreMediaCommands() async {
        let sent = SentRequests()
        let darkMode = RemoteControlID(kind: .builtIn, value: "2")
        let switchStore = makeStore(state(darkMode, behavior: .switch, status: status(darkMode, isOn: false, revision: 2, media: nil)), sent: sent)
        await switchStore.send(.mediaCommandTapped(darkMode, .playPause))

        var stale = state(.radioPlayer, status: status(.radioPlayer, isOn: false, revision: 2, media: media(commands: [.playPause])))
        stale.statuses[.radioPlayer]?.isStale = true
        await makeStore(stale, sent: sent).send(.mediaCommandTapped(.radioPlayer, .playPause))

        var offline = state(.radioPlayer, status: status(.radioPlayer, isOn: false, revision: 2, media: media(commands: [.playPause])))
        offline.connectionState = .offline(nil)
        await makeStore(offline, sent: sent).send(.mediaCommandTapped(.radioPlayer, .playPause))
        #expect(await sent.values.isEmpty)
    }

    @Test func pushedStatusWithoutArtworkBytesKeepsTheSessionsLastBytes() async {
        let full = status(.radioPlayer, isOn: true, revision: 2,
                          media: media(commands: [.playPause], artwork: .init(digest: "d", data: Data([4, 2]))))
        let store = TestStore(initialState: state(.radioPlayer, status: full)) { DashboardFeature() }
        let digestOnly = status(.radioPlayer, isOn: false, revision: 3,
                                media: media(commands: [.playPause], artwork: .init(digest: "d", data: nil)))
        await store.send(.connectionEvent(.status(mac.id, digestOnly))) {
            $0.statuses[.radioPlayer] = .init(value: digestOnly.restoringArtwork(from: full), isStale: false)
        }
        #expect(store.state.statuses[.radioPlayer]?.value.media?.artwork?.data == Data([4, 2]))
        #expect(store.state.statuses[.radioPlayer]?.value.isOn == false)
    }
}
```

TDD phase also added `RemoteConnectionClientTests.mediaActionsRequireProtocolThirteen(minor:)` (12, 13): on a 1.12 Mac `RemoteClientSession.send(.media)` must throw `.upgradeRequired` without writing to the wire; on 1.13 it sends the `actionRequest` unchanged.

If `RemoteConnectionEvent.status` handling also sends follow-up effects in this state, add the exact `await store.receive(...)` lines that the failure output names. Do not switch to non-exhaustive testing.

- [x] **Step 2: Run the tests and confirm they fail**

Run: `xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests/DashboardFeatureMediaTests`
Expected: build FAILURE (`type 'DashboardFeature.Action' has no member 'mediaCommandTapped'`).

- [x] **Step 3: Implement**

`DashboardFeature+Media.swift`:

```swift
import ComposableArchitecture
import RemoteCore

extension DashboardFeature {
    /// A transport tap on a wide media module. A 1.13 Mac advertises its commands in `status.media`;
    /// an older Mac (no `media`) only supports play/pause through the existing toggle.
    func startMediaCommand(_ id: RemoteControlID, command: RemoteMediaCommand, state: inout State) -> Effect<Action> {
        guard id.isMediaPlayer, state.canTrigger(id),
              let descriptor = state.descriptors[id: id], descriptor.behavior == .player,
              let macID = state.selectedMacID, let sessionID = state.activeSessionID else { return .none }
        let status = state.statuses[id]?.value
        let action: RemoteControlAction
        if let media = status?.media {
            guard media.commands.contains(command) else { return .none }
            action = .media(command)
        } else if command == .playPause {
            action = .setState(!(status?.isOn ?? false))
        } else {
            return .none
        }
        let request = RemoteActionRequest(requestID: uuid(), controlID: id, action: action)
        return sendAction(id, invocation: .init(macID: macID, sessionID: sessionID, request: request), state: &state)
    }
}
```

`DashboardFeature.swift`:
- Add `case mediaCommandTapped(RemoteControlID, RemoteMediaCommand)` after `case tileTapped(RemoteControlID)`.
- In the reducer, after the `.tileTapped` case:

```swift
            case let .mediaCommandTapped(id, command):
                return startMediaCommand(id, command: command, state: &state)
```

- In `apply(_:to:)`, the first line becomes `let status = status.restoringArtwork(from: state.statuses[status.id]?.value)`. Shadowing the parameter keeps the remaining lines unchanged.

`DashboardFeature+ConnectionEvents.swift`: in both "first live status" branches (`.statusSnapshot` and `.status`), assign `.init(value: status.restoringArtwork(from: state.statuses[status.id]?.value), isStale: false)`.

`RemoteClientSession.swift`, `send(_ request:)`: add at the top:

```swift
        guard request.action.isSupported(by: protocolVersion) else {
            throw RemoteProtocolError(code: .upgradeRequired, message: "Update OnlySwitch on the selected Mac")
        }
```

Confirm `wc -l` stays under 500 for `DashboardFeature.swift` and `RemoteClientSession.swift`.

- [x] **Step 4: Run the tests and confirm they pass**

Run the Step 2 command plus `-only-testing:OnlyRemoteFeatureTests/DashboardFeatureTests`. Expected: PASS.

- [ ] **Step 5: Commit** (only when instructed): message `feat(onlyremote): route media transport commands from the dashboard`.

---

### Task 5: Customize size defaults and media operation

**Files:**
- Modify: `RF/Features/Customize/RemoteCustomizeModuleKind.swift` (`allowedSizes`), `RF/Features/Customize/RemoteCustomizeOperation.swift`, `RF/App/RemoteAppFeature+Customize.swift` (`ownerAction`)
- Test: `T-RF/RemoteCustomizeModuleKindTests.swift`, `T-RF/RemoteDefaultControlsTests.swift:32`, `T-RF/RemoteAppFeatureCustomizeTests.swift:95-104`, `T-RF/RemoteCustomizeFeatureTests.swift` (Operating section)

**Interfaces:**
- Consumes: `RemoteControlID.isMediaPlayer`, `DashboardFeature.Action.mediaCommandTapped`.
- Produces: `RemoteCustomizeOperation.mediaCommand(RemoteControlID, RemoteMediaCommand)`.

- [x] **Step 1: Write the failing tests**

Append to `RemoteCustomizeModuleKindTests`:

```swift
    @Test func mediaPlayersDefaultToWideButKeepSavedSmall() {
        for id in RemoteControlID.mediaPlayers {
            let kind = RemoteCustomizeModuleKind.control(id)
            #expect(kind.allowedSizes == [.wide, .small])
            #expect(kind.defaultSize == .wide)
            #expect(kind.clampedSize(.small) == .small)
            #expect(kind.clampedSize(.banner) == .wide)
        }
        #expect(RemoteCustomizeModuleKind.control(.init(kind: .builtIn, value: "536870912")).defaultSize == .small)
        #expect(RemoteCustomizeModuleKind.control(.init(kind: .shortcut, value: "8192")).defaultSize == .small)
    }

    @Test func addingAMediaPlayerPlacesItWide() {
        var layout = MacCustomizeLayout(macID: UUID(), entries: [.init(id: "control.builtIn.8192", size: .small)])
        layout.add(.control(.spotifyPlayer), title: "Spotify")
        #expect(layout.entries.map(\.size) == [.small, .wide])
        #expect(layout.modules.map(\.size) == [.small, .wide])
    }
```

In `RemoteDefaultControlsTests.freshCustomizeHasSixDefaultsEvenWithoutCatalogData`, replace line 32 with:

```swift
            #expect(layout.entries.map(\.size) == [.small, .wide, .small, .small, .small, .small])
```

Run the whole `RemoteDefaultControlsTests` and `MacCustomizeLayoutTests` suites. Any other assertion that pins the Radio seed entry's size changes to `.wide`, and only that one.

In `RemoteAppFeatureCustomizeTests.operationsMapToTheOwningTabsOwnActions`, add:

```swift
        #expect(RemoteCustomizeOperation.mediaCommand(.radioPlayer, .next).ownerAction == .dashboard(.mediaCommandTapped(.radioPlayer, .next)))
```

In `RemoteCustomizeFeatureTests`, add:

```swift
    @Test func mediaCommandsAreForwardedOnlyOutsideEditMode() async {
        let store = TestStore(initialState: loadedState([.init(id: "control.builtIn.8192", size: .wide)])) { RemoteCustomizeFeature() }
        await store.send(.moduleOperated(.mediaCommand(.radioPlayer, .playPause)))
        await store.receive(.delegate(.operate(.mediaCommand(.radioPlayer, .playPause))))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.send(.moduleOperated(.mediaCommand(.radioPlayer, .next)))   // absorbed while arranging
    }
```

- [x] **Step 2: Run the tests and confirm they fail**

Run: `xcodebuild ... -scheme OnlySwitchRemote ... test -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeModuleKindTests -only-testing:OnlyRemoteFeatureTests/RemoteDefaultControlsTests -only-testing:OnlyRemoteFeatureTests/RemoteAppFeatureCustomizeTests -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeFeatureTests -only-testing:OnlyRemoteFeatureTests/MacCustomizeLayoutTests` (full destination as in Global Constraints).
Expected: build FAILURE (`no member 'mediaCommand'`).

- [x] **Step 3: Implement**

`RemoteCustomizeModuleKind.allowedSizes`:

```swift
    var allowedSizes: [RemoteCustomizeModuleSize] {
        switch self {
        // Media players show their track and transport when wide, so new ones start wide.
        case let .control(id) where id.isMediaPlayer: [.wide, .small]
        case .control, .systemStatus: [.small, .wide]
        case .agentUsage: [.wide, .small]
        case .systemVolume, .appVolume, .brightness: [.wide, .banner]
        }
    }
```

`RemoteCustomizeOperation`: add `case mediaCommand(RemoteControlID, RemoteMediaCommand)` after `controlTapped`.

`ownerAction`: add `case let .mediaCommand(id, command): .dashboard(.mediaCommandTapped(id, command))`.

- [x] **Step 4: Run the tests and confirm they pass** (Step 2 command). Expected: PASS.

- [ ] **Step 5: Commit** (only when instructed): message `feat(onlyremote): default Customize media players to wide`.

---

### Task 6: Localization of transport strings

**Files:**
- Modify: `OnlySwitchRemote/Localizable.xcstrings`, `RF/Features/Customize/RemoteCustomizeStrings.swift`, `T-RF/RemoteCustomizeLocalizationTests.swift`

- [x] **Step 1: Write the failing test.** Append `"Play", "Pause", "Next", "Previous", "Not Playing"` to `RemoteCustomizeStrings.keys` and to `RemoteCustomizeLocalizationTests.newKeys`. (TDD phase added them to `newKeys` only; the implementer must also append them to the production `RemoteCustomizeStrings.keys`.)

- [x] **Step 2: Run it and confirm it fails.** Run `-only-testing:OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests`. Expected: FAIL `missing key Play`.

- [x] **Step 3: Copy the entries from the macOS catalog** (run from the repo root):

```bash
python3 - <<'PY'
import json, collections
remote_path, mac_path = 'OnlySwitchRemote/Localizable.xcstrings', 'Localization/Localizable.xcstrings'
languages = ["cs","de","en","es","fil","fr","hr","it","ja","ko","nl","pl","pt-BR","ru","sk","so","tr","uk","zh-Hans","zh-Hant"]
remote = json.load(open(remote_path), object_pairs_hook=collections.OrderedDict)
mac = json.load(open(mac_path))['strings']
for key in ["Play", "Pause", "Next", "Previous", "Not Playing"]:
    assert key not in remote['strings'], key
    source = mac[key]['localizations']
    localizations = collections.OrderedDict()
    for language in languages:
        value = source[language]['stringUnit']['value'] if language in source else key
        assert language in source or language == 'en', (key, language)
        localizations[language] = {"stringUnit": {"state": "translated", "value": value}}
    remote['strings'][key] = {"extractionState": "manual", "localizations": localizations}
remote['strings'] = collections.OrderedDict(sorted(remote['strings'].items(), key=lambda item: item[0]))
with open(remote_path, 'w') as handle:
    json.dump(remote, handle, ensure_ascii=False, indent=2, separators=(',', ' : '))
    handle.write('\n')
PY
git diff --stat OnlySwitchRemote/Localizable.xcstrings
```

Check that the diff only **adds** the five entries. If key sorting or whitespace changes other lines, revert the file and insert the five entries in place without re-sorting: load with `object_pairs_hook`, insert each key into a new ordered dict at its sorted position, and skip the full sort. Never remove stale strings.

- [x] **Step 4: Run the test and confirm it passes.** Expected: PASS.

- [ ] **Step 5: Commit** (only when instructed): message `feat(onlyremote): localize media transport strings`.

---

### Task 7: Wide media module (presentation and view)

**Files:**
- Create: `RF/Features/Customize/RemoteCustomizeMediaPresentation.swift`, `RF/Features/Customize/Views/RemoteCustomizeMediaModule.swift`
- Modify: `RF/Features/Customize/Views/RemoteCustomizeModuleView.swift` (the `.control(id)` case)
- Test: `T-RF/RemoteCustomizeMediaPresentationTests.swift`

**Interfaces:**
- Consumes: `ControlTilePresentation`, `ControlTileStatusBadge`, `ControlTileIconView`, `RemoteCustomizeModuleSurface`, `RemoteControlStatus.media`.
- Produces:
  - `struct RemoteCustomizeMediaPresentation: Equatable, Sendable { struct Transport { command; title; symbol }; title; subtitle; artworkData; isPlaying; transports; isEnabled; showsStatusBadge; tile; accessibilityValue; init(fallbackTitle:status:tile:canOperate:) }`
  - `struct RemoteCustomizeMediaModule: View { presentation; descriptor; onCommand: (RemoteMediaCommand) -> Void; onEdit: (() -> Void)? }`

- [x] **Step 1: Write the failing tests**

`RemoteCustomizeMediaPresentationTests.swift`:

```swift
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeMediaPresentationTests {
    private static let descriptor = RemoteControlDescriptor(
        id: .spotifyPlayer, title: "Spotify", behavior: .player, icon: .systemSymbol("music.note"),
        isAvailable: true, unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: true
    )

    private static func status(isOn: Bool = true, available: Bool = true, secondary: String? = nil,
                               media: RemoteMediaStatus?) -> RemoteControlStatus {
        .init(id: .spotifyPlayer, isAvailable: available, unavailableReason: available ? nil : "Spotify is not running on this Mac",
              isOn: isOn, secondaryInformation: secondary, isProcessing: false, revision: 2,
              updatedAt: .init(timeIntervalSince1970: 2), media: media)
    }

    private static func presentation(
        _ status: RemoteControlStatus?, stale: Bool = false,
        connection: DashboardFeature.ConnectionState = .authenticated, canOperate: Bool = true
    ) -> RemoteCustomizeMediaPresentation {
        let tile = ControlTilePresentation(
            descriptor: descriptor, status: status.map { .init(value: $0, isStale: stale) },
            connectionState: connection, isRequestInFlight: false, actionFailure: nil
        )
        return .init(fallbackTitle: "Spotify", status: status, tile: tile, canOperate: canOperate)
    }

    @Test func playingTrackShowsTitlesAndAdvertisedTransportInOrder() {
        let media = RemoteMediaStatus(title: "Song", subtitle: "Artist", isPlaying: true,
                                      commands: [.next, .playPause, .previous], access: .granted,
                                      artwork: .init(digest: "d", data: Data([1])))
        let presentation = Self.presentation(Self.status(media: media))
        #expect(presentation.title == "Song")
        #expect(presentation.subtitle == "Artist")
        #expect(presentation.artworkData == Data([1]))
        #expect(presentation.transports.map(\.command) == [.previous, .playPause, .next])
        #expect(presentation.transports.map(\.title) == [String(localized: "Previous"), String(localized: "Pause"), String(localized: "Next")])
        #expect(presentation.transports.map(\.symbol) == ["backward.fill", "pause.fill", "forward.fill"])
        #expect(presentation.isEnabled)
        #expect(presentation.showsStatusBadge == false)
    }

    @Test func unsupportedCommandsAreHidden() {
        let media = RemoteMediaStatus(title: "Song", subtitle: nil, isPlaying: false, commands: [.playPause, .next],
                                      access: .denied, artwork: nil)
        let presentation = Self.presentation(Self.status(isOn: false, media: media))
        #expect(presentation.transports.map(\.command) == [.playPause, .next])
        #expect(presentation.transports.first?.title == String(localized: "Play"))
        #expect(presentation.subtitle == nil)
    }

    @Test func noTrackFallsBackToControlTitleAndNotPlaying() {
        let media = RemoteMediaStatus(title: nil, subtitle: nil, isPlaying: false, commands: [.playPause],
                                      access: .notRequired, artwork: nil)
        let presentation = Self.presentation(Self.status(isOn: false, media: media))
        #expect(presentation.title == "Spotify")
        #expect(presentation.subtitle == String(localized: "Not Playing"))
    }

    @Test func notRunningPlayerIsDisabledWithoutTransport() {
        let presentation = Self.presentation(Self.status(isOn: false, available: false,
            media: .init(title: nil, subtitle: nil, isPlaying: false, commands: [], access: .appNotRunning, artwork: nil)),
            canOperate: false)
        #expect(presentation.subtitle == String(localized: "Not Running"))
        #expect(presentation.transports.isEmpty)
        #expect(presentation.isEnabled == false)
        #expect(presentation.showsStatusBadge == false)
    }

    @Test func olderMacShowsSecondaryInformationAndOnlyPlayPause() {
        let presentation = Self.presentation(Self.status(isOn: false, secondary: "Jazz FM", media: nil))
        #expect(presentation.title == "Spotify")
        #expect(presentation.subtitle == "Jazz FM")
        #expect(presentation.isPlaying == false)
        #expect(presentation.transports.map(\.command) == [.playPause])
        #expect(presentation.transports.first?.title == String(localized: "Play"))
        #expect(Self.presentation(Self.status(isOn: false, secondary: "", media: nil)).subtitle == nil)
    }

    @Test func staleOfflineOrMissingStateShowsTheStatusBadge() {
        let media = RemoteMediaStatus(title: "Song", subtitle: "Artist", isPlaying: true, commands: [.playPause],
                                      access: .granted, artwork: nil)
        let stale = Self.presentation(Self.status(media: media), stale: true, canOperate: false)
        #expect(stale.showsStatusBadge)
        #expect(stale.subtitle == nil)
        #expect(stale.isEnabled == false)
        #expect(stale.accessibilityValue == stale.tile?.accessibilityValue)
        #expect(Self.presentation(Self.status(media: media), connection: .offline(nil), canOperate: false).showsStatusBadge)

        let missing = RemoteCustomizeMediaPresentation(fallbackTitle: "Radio Player", status: nil, tile: nil, canOperate: false)
        #expect(missing.subtitle == String(localized: "Unavailable"))
        #expect(missing.transports.map(\.command) == [.playPause])
        #expect(missing.isEnabled == false)
    }
}
```

- [x] **Step 2: Run it and confirm it fails.** Run `-only-testing:OnlyRemoteFeatureTests/RemoteCustomizeMediaPresentationTests`. Expected: build FAILURE.

- [x] **Step 3: Implement the presentation**

`RemoteCustomizeMediaPresentation.swift`:

```swift
import Foundation
import RemoteCore

/// What a wide Radio, Apple Music or Spotify module shows. Mirrors OnlyControl's wide player card.
struct RemoteCustomizeMediaPresentation: Equatable, Sendable {
    struct Transport: Equatable, Identifiable, Sendable {
        let command: RemoteMediaCommand
        let title: String
        let symbol: String
        var id: RemoteMediaCommand { command }
    }

    let title: String
    let subtitle: String?
    let artworkData: Data?
    let isPlaying: Bool
    let transports: [Transport]
    let isEnabled: Bool
    /// Offline, stale, working, failed or unavailable: show the shared tile badge instead of the subtitle.
    let showsStatusBadge: Bool
    let tile: ControlTilePresentation?
    let accessibilityValue: String

    init(fallbackTitle: String, status: RemoteControlStatus?, tile: ControlTilePresentation?, canOperate: Bool) {
        let media = status?.media
        title = media?.title ?? fallbackTitle
        artworkData = media?.artwork?.data
        isPlaying = media?.isPlaying ?? (status?.isOn == true)
        self.tile = tile

        let subtitle: String?
        if tile == nil {
            subtitle = String(localized: "Unavailable")
            showsStatusBadge = false
        } else if media?.access == .appNotRunning {
            subtitle = String(localized: "Not Running")
            showsStatusBadge = false
        } else if let tile, tile.visualState != .on, tile.visualState != .off {
            subtitle = nil
            showsStatusBadge = true
        } else if let media {
            subtitle = media.subtitle ?? (media.title == nil ? String(localized: "Not Playing") : nil)
            showsStatusBadge = false
        } else {
            subtitle = status?.secondaryInformation.flatMap { $0.isEmpty ? nil : $0 }
            showsStatusBadge = false
        }
        self.subtitle = subtitle

        // An older Mac (no `media`) supports play/pause only, through the existing toggle.
        let commands = media?.commands ?? [.playPause]
        let isPlaying = isPlaying
        transports = [RemoteMediaCommand.previous, .playPause, .next].filter(commands.contains).map {
            Self.transport($0, isPlaying: isPlaying)
        }
        isEnabled = canOperate && tile != nil && media?.access != .appNotRunning
        accessibilityValue = showsStatusBadge ? (tile?.accessibilityValue ?? "") : (subtitle ?? "")
    }

    private static func transport(_ command: RemoteMediaCommand, isPlaying: Bool) -> Transport {
        switch command {
        case .previous: .init(command: command, title: String(localized: "Previous"), symbol: "backward.fill")
        case .next: .init(command: command, title: String(localized: "Next"), symbol: "forward.fill")
        case .playPause:
            isPlaying
                ? .init(command: command, title: String(localized: "Pause"), symbol: "pause.fill")
                : .init(command: command, title: String(localized: "Play"), symbol: "play.fill")
        }
    }
}
```

- [x] **Step 4: Run the test and confirm it passes.**

- [x] **Step 5: Implement the view**

`Views/RemoteCustomizeMediaModule.swift`:

```swift
import RemoteCore
import SwiftUI
import UIKit

/// A wide Radio Player, Apple Music or Spotify module: artwork, titles and transport, like OnlyControl's wide card.
/// Only the transport buttons are interactive; edit mode is shielded by `RemoteCustomizeEditChrome`.
struct RemoteCustomizeMediaModule: View {
    let presentation: RemoteCustomizeMediaPresentation
    let descriptor: RemoteControlDescriptor?
    let onCommand: (RemoteMediaCommand) -> Void
    var onEdit: (() -> Void)?

    var body: some View {
        // A wide cell is one row tall; large text falls back to a single row with play/pause only.
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 4) {
                MediaHeader(presentation: presentation, descriptor: descriptor)
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    MediaTransport(presentation: presentation, commands: nil, onCommand: onCommand)
                }
            }
            HStack(spacing: 6) {
                MediaHeader(presentation: presentation, descriptor: descriptor, showsArtwork: false)
                MediaTransport(presentation: presentation, commands: [.playPause], onCommand: onCommand)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(RemoteCustomizeModuleSurface())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: presentation.title))
        .accessibilityValue(Text(verbatim: presentation.accessibilityValue))
        .accessibilityActions {
            if let onEdit { Button("Edit", action: onEdit) }
        }
    }
}

private struct MediaHeader: View {
    let presentation: RemoteCustomizeMediaPresentation
    let descriptor: RemoteControlDescriptor?
    var showsArtwork = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var artworkSide = 34.0

    var body: some View {
        HStack(spacing: 8) {
            if showsArtwork {
                MediaArtwork(data: presentation.artworkData, descriptor: descriptor)
                    .equatable()
                    .frame(width: artworkSide, height: artworkSide)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: presentation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if presentation.showsStatusBadge, let tile = presentation.tile {
                    ControlTileStatusBadge(presentation: tile, reduceMotion: reduceMotion)
                } else if let subtitle = presentation.subtitle {
                    Text(verbatim: subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Decodes the thumbnail only when its bytes change, not on every 3-second status push.
private struct MediaArtwork: View, Equatable {
    let data: Data?
    let descriptor: RemoteControlDescriptor?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let descriptor {
                ControlTileIconView(icon: descriptor.icon, isShortcut: false, tint: .accentColor)
                    .padding(6)
            } else {
                Image(systemName: "music.note").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary, in: .rect(cornerRadius: 8, style: .continuous))
        .clipShape(.rect(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.data == rhs.data && lhs.descriptor == rhs.descriptor }
}

private struct MediaTransport: View {
    let presentation: RemoteCustomizeMediaPresentation
    /// `nil` shows every advertised command.
    let commands: Set<RemoteMediaCommand>?
    let onCommand: (RemoteMediaCommand) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(presentation.transports.filter { commands?.contains($0.command) ?? true }) { transport in
                Button(transport.title, systemImage: transport.symbol) { onCommand(transport.command) }
                    .labelStyle(.iconOnly)
                    .font(.callout)
                    .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 44 : 36,
                           minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 30)
                    .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(presentation.isEnabled ? Color.primary : Color.secondary)
        .disabled(presentation.isEnabled == false)
    }
}

#Preview {
    RemoteCustomizeMediaModule(
        presentation: .init(
            fallbackTitle: "Radio Player",
            status: .init(id: .radioPlayer, isAvailable: true, unavailableReason: nil, isOn: true,
                          secondaryInformation: "Jazz FM", isProcessing: false, revision: 1, updatedAt: .now,
                          media: .init(title: "Jazz FM", subtitle: "Live", isPlaying: true,
                                       commands: [.playPause, .next, .previous], access: .notRequired, artwork: nil)),
            tile: nil, canOperate: true
        ),
        descriptor: nil,
        onCommand: { _ in }
    )
    .frame(width: 180, height: 84)
    .padding()
}
```

> Tile and module highlighting: unlike the small tile, the wide media module is never "highlighted" (blue fill when on). It uses the default glass surface, like macOS's card. `ControlTilePresentation`, `ControlTileStatusBadge` and `ControlTileIconView` are existing internal types.

- [x] **Step 6: Dispatch in `RemoteCustomizeModuleView`.** In `case let .control(id):`, wrap the existing tile:

```swift
        case let .control(id):
            let descriptor = dashboard.state.displayDescriptor(for: id)
            let tile = descriptor.map {
                ControlTilePresentation(
                    descriptor: $0,
                    status: dashboard.statuses[id],
                    connectionState: dashboard.connectionState,
                    isRequestInFlight: dashboard.requestsInFlight.contains(id),
                    actionFailure: dashboard.actionFailures[id]
                )
            }
            let title = descriptor?.localizedTitle ?? module.title ?? String(localized: "Unavailable")
            if module.size == .wide, id.isMediaPlayer {
                RemoteCustomizeMediaModule(
                    presentation: .init(fallbackTitle: title, status: dashboard.statuses[id]?.value,
                                        tile: tile, canOperate: dashboard.state.canTrigger(id)),
                    descriptor: descriptor,
                    onCommand: { operate(.mediaCommand(id, $0)) },
                    onEdit: edit
                )
            } else {
                RemoteCustomizeControlTile(
                    title: title, descriptor: descriptor, presentation: tile, size: module.size,
                    isEnabled: dashboard.state.canTrigger(id),
                    action: { operate(.controlTapped(id)) }, onEdit: edit
                )
            }
```

- [x] **Step 7: Build and run.** Run the iOS build command from Global Constraints, then `-only-testing:OnlyRemoteFeatureTests/RemoteCustomizeMediaPresentationTests -only-testing:OnlyRemoteFeatureTests/RemoteCustomizeLocalizationTests`. Expected: BUILD SUCCEEDED and PASS.

- [ ] **Step 8: Commit** (only when instructed): message `feat(onlyremote): show now playing and transport on wide media modules`.

---

### Task 8: Review demo radio with media

**Files:**
- Create: `RF/Dependencies/RemoteReviewDemoRuntime+Media.swift`
- Modify: `RF/Dependencies/RemoteReviewDemoClient.swift` (both `controls` arrays at `:45-50` and `:371-377`, both `statusValues` at `:63-67` and `:386-390`, the `send(_:)` switch at `:323-326` and the status init at `:327-336`)
- Test: `T-RF/RemoteReviewDemoMediaTests.swift`; update exact expectations in demo tests that pin the demo catalog or layout (run `DashboardFeatureTests`, `RemoteConnectionClientTests`, `RemotePersistenceClientTests`, `RemoteAppSmokeTests`, `RemoteCustomizeLayoutPersistenceTests`, `PairingFeatureTests`, `RemoteAppFeatureTests`).

**Interfaces:**
- Produces:
  - `RemoteReviewDemoRuntime.radioDescriptor` (nonisolated static)
  - `makeRadioStatus(stationIndex:isPlaying:revision:updatedAt:) -> RemoteControlStatus`
  - `demoMedia(after action: RemoteControlAction, current: RemoteControlStatus?) -> (isOn: Bool?, media: RemoteMediaStatus?, secondary: String?)`

- [x] **Step 1: Write the failing test**

```swift
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteReviewDemoMediaTests {
    @Test func demoCatalogHasAPlayingRadioWithMedia() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let catalog = try #require(await runtime.catalogs[RemoteReviewDemoRuntime.studioMacID])
        #expect(catalog.controls.contains { $0.id == .radioPlayer && $0.behavior == .player })
        let status = try #require(await runtime.statuses[RemoteReviewDemoRuntime.studioMacID]?.first { $0.id == .radioPlayer })
        let media = try #require(status.media)
        #expect(media.title == RemoteReviewDemoRuntime.demoStations[0])
        #expect(media.commands == [.playPause, .next, .previous])
        #expect(media.artwork == nil)   // the demo never ships image bytes; the control icon shows instead
    }

    @Test func demoMediaCommandsChangeStationAndPlayback() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let mac = RemoteReviewDemoRuntime.studioMacID
        let session = try #require(await runtime.currentSessionIDForTesting)
        func send(_ action: RemoteControlAction) async throws -> RemoteControlStatus {
            let result = try await runtime.send(.init(macID: mac, sessionID: session,
                                                      request: .init(requestID: UUID(), controlID: .radioPlayer, action: action)))
            guard case let .success(status?) = result.result else { throw CancellationError() }
            return status
        }
        let next = try await send(.media(.next))
        #expect(next.media?.title == RemoteReviewDemoRuntime.demoStations[1])
        #expect(next.isOn == true)
        let paused = try await send(.media(.playPause))
        #expect(paused.isOn == false)
        #expect(paused.media?.isPlaying == false)
        let previous = try await send(.media(.previous))
        #expect(previous.media?.title == RemoteReviewDemoRuntime.demoStations[0])
        let toggled = try await send(.setState(true))   // the legacy toggle keeps working
        #expect(toggled.media?.isPlaying == true)
    }
}
```

(TDD phase: the test uses the existing `runtime.connectionSnapshot().authenticatedSessionID`, so no accessor is needed.) `currentSessionIDForTesting`: if the runtime has no accessor for `authenticatedSessionID`, add `var currentSessionIDForTesting: UUID? { authenticatedSessionID }` to the new `+Media` file (actor-isolated, read-only). Check `RemoteConnectionClientTests.swift:95-110` first. If it obtains the session another way (for example through `RemoteConnectionClient.reviewDemo(runtime:)` events), use that and skip the accessor.

- [x] **Step 2: Run it and confirm it fails.** Run `-only-testing:OnlyRemoteFeatureTests/RemoteReviewDemoMediaTests`. Expected: build FAILURE.

- [x] **Step 3: Implement**

`RemoteReviewDemoRuntime+Media.swift`:

```swift
import Foundation
import RemoteCore

extension RemoteReviewDemoRuntime {
    nonisolated static let demoStations = ["Lo-Fi Beats", "Jazz Café", "Morning Classical"]
    nonisolated static let demoStationSubtitle = "Demo Radio"

    nonisolated static var radioDescriptor: RemoteControlDescriptor {
        makeDescriptor(id: .radioPlayer, title: "Radio Player", behavior: .player, icon: "radio", supportsStatus: true)
    }

    nonisolated static func makeRadioStatus(stationIndex: Int, isPlaying: Bool, revision: UInt64, updatedAt: Date) -> RemoteControlStatus {
        let station = demoStations[stationIndex % demoStations.count]
        return RemoteControlStatus(
            id: .radioPlayer, isAvailable: true, unavailableReason: nil, isOn: isPlaying,
            secondaryInformation: station, isProcessing: false, revision: revision, updatedAt: updatedAt,
            media: .init(title: station, subtitle: demoStationSubtitle, isPlaying: isPlaying,
                         commands: [.playPause, .next, .previous], access: .notRequired, artwork: nil)
        )
    }

    /// The radio state after a demo action, starting from the current status.
    nonisolated static func demoRadio(after action: RemoteControlAction, current: RemoteControlStatus?, revision: UInt64,
                                      updatedAt: Date) -> RemoteControlStatus {
        let index = current?.media?.title.flatMap(demoStations.firstIndex(of:)) ?? 0
        let playing = current?.isOn ?? false
        switch action {
        case let .setState(value): return makeRadioStatus(stationIndex: index, isPlaying: value, revision: revision, updatedAt: updatedAt)
        case .trigger, .media(.playPause):
            return makeRadioStatus(stationIndex: index, isPlaying: action == .trigger ? playing : !playing,
                                   revision: revision, updatedAt: updatedAt)
        case .media(.next):
            return makeRadioStatus(stationIndex: index + 1, isPlaying: true, revision: revision, updatedAt: updatedAt)
        case .media(.previous):
            return makeRadioStatus(stationIndex: index + demoStations.count - 1, isPlaying: true, revision: revision, updatedAt: updatedAt)
        }
    }
}
```

`RemoteReviewDemoClient.swift`:
- Append `Self.radioDescriptor` to both `controls` arrays. The dashboard `order` already derives from `controls`, so Radio appears on Controls and in the seeded Customize page.
- Append `Self.makeRadioStatus(stationIndex: 0, isPlaying: true, revision: 104, updatedAt: connectedAt)` to both `statusValues` arrays.
- In `send(_:)`, inside `if descriptor.supportsStatus {`, directly after `let current = statuses[invocation.macID]?.first(where: { $0.id == descriptor.id })` and **before** the existing `isOn` switch, insert:

```swift
            if descriptor.id == .radioPlayer {
                let status = Self.demoRadio(after: invocation.request.action, current: current,
                                            revision: (current?.revision ?? 0) + 1,
                                            updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
                mergeStatus(status, for: invocation.macID)
                let result = RemoteActionResult(requestID: invocation.request.requestID, result: .success(status))
                publish(.action(invocation.macID, result))
                publish(.status(invocation.macID, status))
                return result
            }
```

- Add `case .media: isOn = current?.isOn` to the existing switch. Media actions only reach the radio branch above, but the switch must stay exhaustive.
- Every other demo control rejects `.media`. Add before `let updatedStatus` in `send`:

```swift
        if case .media = invocation.request.action, descriptor.id != .radioPlayer {
            throw RemoteProtocolError(code: .actionNotSupported, message: "This action is not supported by the control")
        }
```

- Check `wc -l` ≤ 500.

- [x] **Step 4: Run the tests and confirm they pass.** Run the new suite, then the demo-related suites listed under **Files**. Where a suite pins the demo catalog (count, order, ids) or a seeded Customize layout, update the expectation to the exact new value: Radio appended last, with a wide seeded size. Never loosen an assertion.

- [ ] **Step 5: Commit** (only when instructed): message `feat(onlyremote): add a media radio to review demo mode`.

---

### Task 9: Documentation and full verification

**Files:**
- Modify: `ARCHITECTURE.md`. Add a paragraph after the Protocol 1.12 paragraph (OnlyRemote tabs section), and one sentence to the Customize paragraph.

- [x] **Step 1: Update `ARCHITECTURE.md`.** Add after the 1.12 paragraph:

> Protocol 1.13 (`supportsMediaRemote`) adds now-playing details for Radio Player (`8192`), Apple Music (`33554432`) and Spotify (`16777216`). `RemoteControlStatus.media` (`RemoteMediaStatus`) carries title, subtitle, play state, advertised commands, access state and an optional artwork thumbnail. Decoding is tolerant: unknown commands are dropped and unknown access maps to `unavailable`. `RemoteControlAction.media(RemoteMediaCommand)` sends previous, play/pause or next through the normal action pipeline.
>
> On the Mac:
> - `RemoteCatalogProvider` adds `media` from `RemoteMediaStatusProvider`. It reuses OnlyControl's `NowPlayingClient` snapshot, which never launches a player or prompts.
> - `RemoteMediaArtworkStore` turns artwork into a ≤ 120 px, ≤ 32 KiB thumbnail. It fetches remote covers only over https (5 s, ≤ 1 MiB, cached by URL, failures cached) and never blocks a status poll.
> - `RemotePeerSession` strips `media` for peers below 1.13. Through `RemoteMediaStatusDelivery`, it sends artwork bytes only once per digest per session; the iPhone restores them with `RemoteControlStatus.restoringArtwork(from:)`.
> - `RemoteCommandRouter` runs `.media` only for those three players, through `NowPlayingClient.perform`. That uses the same Apple Events as the existing play toggle and never requests access or opens apps.
> - A peer below 1.13 that sends `.media` gets `upgradeRequired`, and its session stays open. Clients must not send `.media` to a Mac below 1.13.

Append to the Customize paragraph:

> Media players (Radio Player, Apple Music, Spotify) allow `[.wide, .small]` and are added wide. The wide module (`RemoteCustomizeMediaModule`, pure `RemoteCustomizeMediaPresentation`) shows artwork, titles and advertised transport buttons. Taps go through `RemoteCustomizeOperation.mediaCommand` to `DashboardFeature.mediaCommandTapped`, which falls back to the play/pause toggle when the Mac sends no `media`. Saved small media modules stay small.

- [x] **Step 2: Run structural checks**

```bash
Scripts/check-thin-targets.sh
find Modules/Sources -name '*.swift' -exec wc -l {} + | awk '$1 > 500 && $2 != "total"'   # must print nothing
grep -rnE '\b(print|debugPrint|dump|NSLog)\(' Modules/Sources/RemoteCore/RemoteMediaStatus.swift Modules/Sources/AppFeature/Features/RemoteAccess/Media Modules/Sources/OnlyRemoteFeature/Features/Customize/RemoteCustomizeMediaPresentation.swift Modules/Sources/OnlyRemoteFeature/Features/Customize/Views/RemoteCustomizeMediaModule.swift Modules/Sources/OnlyRemoteFeature/Features/Dashboard/DashboardFeature+Media.swift Modules/Sources/OnlyRemoteFeature/Dependencies/RemoteReviewDemoRuntime+Media.swift   # must print nothing
git diff --check
```

- [x] **Step 3: Run the macOS suites**

```bash
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' test \
  -only-testing:ModulesTests/RemoteMediaContractTests -only-testing:ModulesTests/RemoteCoreTests \
  -only-testing:ModulesTests/RemoteTrackpadContractTests -only-testing:ModulesTests/AphroditeRemoteContractTests \
  -only-testing:AppFeatureTests/RemoteMediaStatusMapperTests -only-testing:AppFeatureTests/RemoteMediaThumbnailTests \
  -only-testing:AppFeatureTests/RemoteMediaArtworkStoreTests -only-testing:AppFeatureTests/RemoteMediaStatusDeliveryTests \
  -only-testing:AppFeatureTests/RemoteMediaRouterTests -only-testing:AppFeatureTests/RemoteMediaHostTests \
  -only-testing:AppFeatureTests/RemoteCommandRouterTests -only-testing:AppFeatureTests/RemoteCatalogProviderTests \
  -only-testing:AppFeatureTests/RemoteHostIntegrationTests -only-testing:AppFeatureTests/RemoteHostTrackpadTests
```

Expected: PASS.

- [x] **Step 4: Run the full iOS suite and both builds**

```bash
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test -only-testing:OnlyRemoteFeatureTests
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch -destination 'platform=macOS' build
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitchRemote -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' build
```

Expected: all pass and BUILD SUCCEEDED.

- [ ] **Step 5: Manual QA checklist** (record the results in this plan's progress section)
  - New Mac + iPhone:
    - Add Spotify, Apple Music and Radio in Customize. Each appears wide.
    - Artwork appears within about 3–6 s of a track change.
    - Previous, play/pause and next work.
    - Without Automation access, Music and Spotify show only play/pause and next.
    - Quitting Spotify shows "Not Running" with the buttons hidden.
    - Disabling Radio in OnlySwitch settings shows Unavailable.
  - Resize a wide media module to small: the existing tile toggles play.
  - In edit mode, transport taps do nothing; the module wiggles; VoiceOver offers Remove, Resize and the other edit actions.
  - VoiceOver outside edit mode: each transport button is announced as "Previous", "Play"/"Pause" or "Next". The module reads as title plus subtitle.
  - Light and dark mode, Reduce Transparency, Increase Contrast, and the largest non-accessibility and accessibility Dynamic Type sizes (one-row fallback or 150 pt cells).
  - iPad width.
  - Older Mac (OnlySwitch before 1.13): the wide module shows the title, the station subtitle and a single play/pause that toggles. No errors.
  - Mac offline: status badge, disabled buttons.
  - Review demo mode: Radio shows "Lo-Fi Beats"; next and previous cycle stations.

- [ ] **Step 6: Commit** (only when instructed): `ARCHITECTURE.md` and this plan's progress notes, message `docs: record OnlyRemote media modules and protocol 1.13`.

---

## Self-review

- **Spec coverage:**

  | Requirement | Task |
  | --- | --- |
  | Wide media info and transport | 7 |
  | New ones default to wide | 5 |
  | TDD | every task starts with failing tests |
  | Protocol and old-Mac fallback | 1, 3, 4, 7 |
  | Permissions | 3 (no new prompt surfaces) |
  | Artwork size and privacy | 2, 3 |
  | Edit-mode inertness | 5 (reducer); `RemoteCustomizeEditChrome` already absorbs taps |
  | Accessibility, glass, Dynamic Type | 7 |
  | Demo | 8 |
  | Localization | 6 |
  | No Plus gating | unchanged |
  | No app version bump | none |

- **Type consistency:**
  - `RemoteMediaCommand`, `RemoteMediaStatus`, `RemoteMediaArtwork(digest:data:)`, `RemoteControlID.radioPlayer/appleMusicPlayer/spotifyPlayer/mediaPlayers/isMediaPlayer`, `restoringArtwork(from:)` and `replacingMedia(_:)` are used identically in Tasks 1–8.
  - `RemoteMediaStatusMapper.source(for:)` is used by the provider (Task 2) and the router (Task 3).
  - `DashboardFeature.Action.mediaCommandTapped(_, _)` (Task 4) is the target of `RemoteCustomizeOperation.mediaCommand(_, _)` (Task 5), which the view sends (Task 7).

- **Known limitations (accepted):**
  - Compact transport hit areas are 36×30 pt at standard text sizes.
  - Http-only radio favicons show the control icon.
  - The persisted offline status may lack artwork bytes after a digest-only update, so the icon shows until the next session.
  - No remote "Grant Access" or "Open App". Track progress is not shown (macOS's wide card does not show it either).
