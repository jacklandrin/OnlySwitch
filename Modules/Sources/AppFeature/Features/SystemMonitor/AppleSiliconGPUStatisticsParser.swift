import Foundation
import SystemMonitor

/// Reads the `PerformanceStatistics` dictionary of an `AGXAccelerator` registry entry.
///
/// The keys are undocumented, so every value is validated and parsed independently of the others.
enum AppleSiliconGPUStatisticsParser {
    static func usage(from properties: [String: Any]) -> Double? {
        fraction(properties["Device Utilization %"])
    }

    static func statistics(from properties: [String: Any]) -> SystemMonitorGPUStatistics? {
        let statistics = SystemMonitorGPUStatistics(
            rendererUsage: fraction(properties["Renderer Utilization %"]),
            tilerUsage: fraction(properties["Tiler Utilization %"]),
            memoryInUseBytes: byteCount(properties["In use system memory"])
        )
        return statistics.isEmpty ? nil : statistics
    }

    private static func fraction(_ property: Any?) -> Double? {
        guard let percent = number(property)?.doubleValue, percent.isFinite else { return nil }
        return min(max(percent / 100, 0), 1)
    }

    private static func byteCount(_ property: Any?) -> UInt64? {
        guard let number = number(property) else { return nil }
        let value = number.doubleValue
        guard value.isFinite, value >= 0, value < Double(UInt64.max) else { return nil }
        return number.uint64Value
    }

    /// Booleans also bridge to `NSNumber`, but are not readings.
    private static func number(_ property: Any?) -> NSNumber? {
        guard let number = property as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number
    }
}
