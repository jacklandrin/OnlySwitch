import Foundation

enum HomeAssistantBackoff {
    /// 1, 2, 4, 8, 16, 30, then 60 s. `attempt` starts at 1. `jitter` from -1 to 1 shifts the delay by
    /// up to 20 %.
    static func delay(attempt: Int, jitter: Double) -> Duration {
        let steps: [Double] = [1, 2, 4, 8, 16, 30, 60]
        let seconds = steps[min(max(attempt, 1), steps.count) - 1]
        return .seconds(seconds * (1 + 0.2 * min(max(jitter, -1), 1)))
    }
}
