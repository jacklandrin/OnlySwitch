/// GPU readings beyond the overall utilization. Each one is independently optional.
public struct SystemMonitorGPUStatistics: Codable, Equatable, Sendable {
    public let rendererUsage: Double?
    public let tilerUsage: Double?
    public let memoryInUseBytes: UInt64?

    public init(
        rendererUsage: Double? = nil,
        tilerUsage: Double? = nil,
        memoryInUseBytes: UInt64? = nil
    ) {
        self.rendererUsage = rendererUsage
        self.tilerUsage = tilerUsage
        self.memoryInUseBytes = memoryInUseBytes
    }

    public var isEmpty: Bool {
        rendererUsage == nil && tilerUsage == nil && memoryInUseBytes == nil
    }
}
