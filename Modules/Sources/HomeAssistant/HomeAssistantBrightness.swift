import Foundation

/// Converts between percent and Home Assistant's 1 to 255.
public enum HomeAssistantBrightness {
    /// At least 1, because a light that is on is never at 0 %.
    public static func percent(fromRaw raw: Int) -> Int {
        let raw = min(max(raw, 0), 255)
        return max(1, Int((Double(raw) * 100 / 255).rounded()))
    }
    /// At least 1. 0 % is not a brightness but `turn_off`.
    public static func raw(fromPercent percent: Int) -> Int {
        let percent = min(max(percent, 0), 100)
        return max(1, Int((Double(percent) * 255 / 100).rounded()))
    }
}
