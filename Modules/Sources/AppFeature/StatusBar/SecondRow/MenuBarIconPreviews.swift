import ApplicationServices
import Dependencies
import Foundation
import Observation

struct MenuBarPreviewClient: Sendable {
    typealias Capture = @Sendable ([MenuBarRowItem]) async -> [MenuBarRowItem: CGImage]

    var permitted: @MainActor @Sendable () -> Bool
    var snapshot: Capture
    var refresh: Capture?
}

extension MenuBarPreviewClient: DependencyKey {
    static var liveValue: Self {
        let capture = MenuBarIconCapture()
        let refresh: Capture?
        if #available(macOS 27, *) {
            refresh = nil
        } else {
            refresh = { items in await capture.refresh(items) }
        }
        return Self(
            permitted: {
                Preferences.shared.showLiveMenuBarIcons &&
                    Preferences.shared.resolvedMenuBarStyle == .secondRow &&
                    AXIsProcessTrusted() && CGPreflightScreenCaptureAccess()
            },
            snapshot: { await capture.snapshot($0) },
            refresh: refresh
        )
    }

    static let testValue = Self(permitted: { false }, snapshot: { _ in [:] })
}

/// Snapshots belong to a single collapse. Only visible panel items are published.
@MainActor @Observable
final class MenuBarIconPreviews {
    private(set) var images: [MenuBarRowItem: CGImage] = [:] {
        didSet { layers = images.compactMapValues(MenuBarIconLayers.init) }
    }
    /// Present for images whose neutral lines need the panel's color.
    private(set) var layers: [MenuBarRowItem: MenuBarIconLayers] = [:]
    private let client: MenuBarPreviewClient
    @ObservationIgnored private var snapshots: [MenuBarRowItem: CGImage] = [:]
    @ObservationIgnored private var visible = Set<MenuBarRowItem>()
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var capture: Task<[MenuBarRowItem: CGImage], Never>?

    init(client: MenuBarPreviewClient) {
        self.client = client
    }

    isolated deinit { clear() }

    func prepare(_ items: [MenuBarRowItem]) async {
        clear()
        guard !items.isEmpty, client.permitted(), !Task.isCancelled else { return }
        let current = generation
        let request = Task { [client] in await client.snapshot(items) }
        capture = request
        let result = await withTaskCancellationHandler {
            await request.value
        } onCancel: {
            request.cancel()
        }
        guard current == generation else { return }
        capture = nil
        guard !Task.isCancelled, client.permitted() else { return }
        let candidates = Set(items)
        snapshots = result.filter { candidates.contains($0.key) }
    }

    func start(_ items: [MenuBarRowItem]) {
        stop()
        guard !items.isEmpty else { return }
        guard client.permitted() else { clear(); return }
        visible = Set(items).intersection(snapshots.keys)
        guard !visible.isEmpty else { return }
        images = displayImages(in: snapshots)
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                await self.update()
            }
        }
    }

    func update() async {
        guard !visible.isEmpty else { return }
        guard client.permitted() else { clear(); return }
        guard let refresh = client.refresh else { return }
        let current = generation
        let fresh = await refresh(Array(visible))
        guard current == generation, !Task.isCancelled else { return }
        guard client.permitted() else { clear(); return }
        images = displayImages(in: fresh)
    }

    private func displayImages(in captures: [MenuBarRowItem: CGImage]) -> [MenuBarRowItem: CGImage] {
        captures.filter { item, image in
            // Wider items can contain a text or numeric status that app artwork cannot convey.
            visible.contains(item) && (image.width >= 2 * image.height || MenuBarIconCapture.hasColor(image))
        }
    }

    func stop() {
        generation = UUID()
        loop?.cancel()
        loop = nil
        visible.removeAll()
        images.removeAll()
    }

    func clear() {
        stop()
        capture?.cancel()
        capture = nil
        snapshots.removeAll()
    }
}
