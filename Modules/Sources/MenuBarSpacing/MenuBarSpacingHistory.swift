import Foundation

/// The values OnlySwitch has seen, with the date from which each applied. macOS does not report which value
/// a running process read, so this is what "pending" is estimated from.
public struct MenuBarSpacingHistory: Codable, Equatable, Sendable {
    private struct Change: Codable, Equatable, Sendable {
        let value: Int
        let date: Date
    }

    private static let limit = 50
    private var initial: Int
    private var changes: [Change] = []

    public init(initial: Int) {
        self.initial = initial
    }

    public mutating func record(_ value: Int, at date: Date) {
        guard value != (changes.last?.value ?? initial) else { return }
        changes.append(Change(value: value, date: date))
        if changes.count > Self.limit { initial = changes.removeFirst().value }
    }

    public func value(at date: Date) -> Int {
        changes.last { $0.date <= date }?.value ?? initial
    }
}
