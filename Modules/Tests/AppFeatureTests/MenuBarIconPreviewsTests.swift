import CoreGraphics
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarIconPreviewsTests {
    private let item = MenuBarRowItem(bundle: "test", key: "left", pid: 7, name: "One", display: 1)

    private func image(colorful: Bool = true, width: Int = 4) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: 4, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.9, green: colorful ? 0.2 : 0.9, blue: colorful ? 0.4 : 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: 4))
        return try #require(context.makeImage())
    }

    @Test func deniedPermissionNeverSamples() async {
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { false },
            snapshot: { _ in Issue.record("Unexpected capture"); return [:] }
        ))
        await previews.prepare([item])
        previews.start([item])
        #expect(previews.images.isEmpty)
    }

    @Test func visibleItemsOnlyAndRevokePurgesSnapshot() async throws {
        let icon = try image()
        let other = MenuBarRowItem(bundle: "test", key: "right", pid: 7, name: "Two", display: 1)
        let permission = Permission()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { permission.allowed }, snapshot: { _ in [item: icon, other: icon] }
        ))
        await previews.prepare([item, other])
        #expect(previews.images.isEmpty)
        previews.start([item])
        #expect(previews.images.keys.sorted { $0.key < $1.key } == [item])
        previews.stop()
        #expect(previews.images.isEmpty)
        previews.start([other])
        #expect(previews.images[other] != nil)
        permission.allowed = false
        await previews.update()
        #expect(previews.images.isEmpty)
        permission.allowed = true
        previews.start([item])
        #expect(previews.images.isEmpty)
        previews.stop()
    }

    @Test func stoppedSessionRejectsLateRefresh() async throws {
        let icon = try image()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true }, snapshot: { _ in [item: icon] }, refresh: { _ in [item: icon] }
        ))
        await previews.prepare([item])
        previews.start([item])
        await previews.update()
        #expect(previews.images[item] != nil)
        previews.clear()
        await previews.update()
        #expect(previews.images.isEmpty)
    }

    @Test func graySnapshotFallsBackAndCanRefreshToColor() async throws {
        let gray = try image(colorful: false)
        let color = try image()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true },
            snapshot: { _ in [item: gray] },
            refresh: { _ in [item: color] }
        ))
        await previews.prepare([item])
        previews.start([item])
        #expect(previews.images[item] == nil)
        await previews.update()
        #expect(previews.images[item] == color)
        previews.stop()
    }

    @Test func wideGrayStatusKeepsOriginalArtwork() async throws {
        let icon = try image(colorful: false, width: 10)
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true }, snapshot: { _ in [item: icon] }
        ))
        await previews.prepare([item])
        previews.start([item])
        #expect(previews.images[item] == icon)
        previews.stop()
    }

    @Test func refreshCannotPublishAfterClosingOrUseAnEarlierCollapse() async throws {
        let icon = try image()
        let (entered, signal) = AsyncStream<Void>.makeStream()
        let (resume, release) = AsyncStream<Void>.makeStream()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true }, snapshot: { _ in [item: icon] },
            refresh: { _ in
                signal.yield()
                for await _ in resume { break }
                return [item: icon]
            }
        ))
        await previews.prepare([item])
        previews.start([item])
        let pending = Task { await previews.update() }
        for await _ in entered { break }
        previews.stop()
        release.finish()
        await pending.value
        #expect(previews.images.isEmpty)
        previews.clear()
        previews.start([item])
        await previews.update()
        #expect(previews.images.isEmpty)
        signal.finish()
    }

    @Test func heldImagesSurviveExpansionAndRecollapse() async throws {
        let icon = try image()
        let newIcon = try image(width: 8)
        // A recollapse collects the same icon with another frame, which makes it a new value.
        var recollected = item
        recollected.captureFrame = CGRect(x: 5, y: 0, width: 8, height: 24)
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true },
            snapshot: { [item] items in items == [item] ? [item: icon] : [items[0]: newIcon] }
        ))
        await previews.prepare([item])
        previews.start([item])
        let before = previews.images
        #expect(before == [item: icon])
        previews.hold()
        previews.expansionCleared()
        #expect(previews.images == before)
        await previews.prepare([recollected])
        #expect(previews.images == before)
        previews.start([recollected])
        #expect(previews.images == [recollected: newIcon])
        previews.stop()
    }

    @Test(.timeLimit(.minutes(1))) func closingDuringPrepareKeepsNewSnapshots() async throws {
        let icon = try image()
        let (entered, signal) = AsyncStream<Void>.makeStream()
        let (resume, release) = AsyncStream<Void>.makeStream()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true },
            snapshot: { [item] _ in
                signal.yield()
                for await _ in resume { break }
                return [item: icon]
            }
        ))
        let pending = Task { await previews.prepare([item]) }
        for await _ in entered { break }
        previews.stop()
        release.finish()
        await pending.value
        #expect(previews.images.isEmpty)
        previews.start([item])
        #expect(previews.images == [item: icon])
        previews.stop()
        signal.finish()
    }

    @Test func permissionLossClearsHeldImages() async throws {
        let icon = try image()
        let permission = Permission()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { permission.allowed }, snapshot: { [item] _ in [item: icon] }
        ))
        await previews.prepare([item])
        previews.start([item])
        previews.hold()
        await previews.update()
        #expect(previews.images == [item: icon])
        permission.allowed = false
        await previews.update()
        #expect(previews.images.isEmpty)
    }

    @Test func explicitClearOverridesHold() async throws {
        let icon = try image()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true }, snapshot: { [item] _ in [item: icon] }
        ))
        await previews.prepare([item])
        previews.start([item])
        previews.hold()
        previews.clear()
        #expect(previews.images.isEmpty)
        previews.start([item])
        #expect(previews.images.isEmpty, "The snapshots must be gone too")
        // The hold ended as well, so an expansion clears the images again.
        await previews.prepare([item])
        previews.start([item])
        #expect(previews.images == [item: icon])
        previews.expansionCleared()
        #expect(previews.images.isEmpty)
    }

    @Test func heldLoopNeverRefreshes() async throws {
        let icon = try image()
        let previews = MenuBarIconPreviews(client: .init(
            permitted: { true },
            snapshot: { [item] _ in [item: icon] },
            refresh: { _ in
                Issue.record("Unexpected refresh while held")
                return [:]
            }
        ))
        await previews.prepare([item])
        previews.start([item])
        previews.hold()
        // The loop's own step, without waiting for its interval.
        await previews.update()
        #expect(previews.images == [item: icon])
        previews.stop()
    }

    @MainActor private final class Permission { var allowed = true }
}
