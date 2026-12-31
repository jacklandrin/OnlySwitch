/// Current usage of the CPU cores of one type, in core order.
public struct SystemMonitorCPUCoreGroup: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case superCore = "super"
        case performance
        case efficiency
        case unknown

        /// Core types added by a newer version decode as `unknown` instead of dropping the snapshot.
        public init(from decoder: any Decoder) throws {
            let rawValue = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: rawValue) ?? .unknown
        }
    }

    public let kind: Kind
    public let usages: [Double]

    public init(kind: Kind, usages: [Double]) {
        self.kind = kind
        self.usages = usages
    }

    public var averageUsage: Double? {
        usages.isEmpty ? nil : usages.reduce(0, +) / Double(usages.count)
    }
}
