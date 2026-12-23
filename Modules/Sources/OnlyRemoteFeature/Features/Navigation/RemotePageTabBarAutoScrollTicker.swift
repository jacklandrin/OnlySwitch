import SwiftUI

/// Calls `onStep` with the elapsed seconds about 60 times a second while `isActive`. The loop belongs to
/// `.task(id:)`, so it is cancelled when `isActive` turns false or the view disappears.
///
/// The running loop keeps the `onStep` it started with, so the closure must read only `@State`.
struct RemotePageTabBarAutoScrollTicker: ViewModifier {
    private static let frame = Duration.milliseconds(16)
    /// Caps one step, so a stalled main thread can't make the list jump.
    private static let longestStep = Duration.milliseconds(33)

    let isActive: Bool
    let onStep: @MainActor (CGFloat) -> Void

    func body(content: Content) -> some View {
        content.task(id: isActive) {
            guard isActive else { return }
            let clock = ContinuousClock()
            var previous = clock.now
            while Task.isCancelled == false {
                do {
                    try await clock.sleep(for: Self.frame)
                } catch {
                    return
                }
                let now = clock.now
                let elapsed = min(previous.duration(to: now), Self.longestStep)
                previous = now
                onStep(CGFloat(elapsed / .seconds(1)))
            }
        }
    }
}
