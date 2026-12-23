import ComposableArchitecture
import CoreGraphics

/// Reads what is in front. Nothing here can change another app, and only `ScreenGuideScreenClient.capture` takes pictures.
@DependencyClient
public struct ScreenGuideTeachClient: Sendable {
    public var surroundings: @Sendable () async -> ScreenGuideTeachSurroundings = { .init(context: nil, bundleID: nil) }
    /// The title, the windows and the titles in the menu bar of the app in front.
    public var scene: @Sendable (ScreenGuideContext) async -> ScreenGuideTeachScene = { .init(pid: $0.pid, title: nil, windows: []) }
    /// Finds the control a step means and remembers it for `watch`. `captured` is the frame of the picture.
    public var aim: @Sendable (ScreenGuideTeachProposal, ScreenGuideContext, _ captured: CGRect) async -> ScreenGuideTeachAim = { _, _, _ in .init() }
    /// One snapshot per `ScreenGuideTeachWatch.interval` until the stream is dropped. While something secret is in front, a
    /// snapshot holds only that.
    public var watch: @Sendable () -> AsyncStream<ScreenGuideTeachSnapshot> = { .finished }
}

extension ScreenGuideTeachClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideTeach: ScreenGuideTeachClient {
        get { self[ScreenGuideTeachClient.self] }
        set { self[ScreenGuideTeachClient.self] = newValue }
    }
}
