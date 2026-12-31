import Foundation

public enum MenuBarSpacingLimits {
    public static let range = 0...24
    public static let defaultValue = 16

    /// Rounds and limits a slider or stored value; a value that is not a number means the default.
    public static func clamped(_ value: Double) -> Int {
        guard value.isFinite else { return defaultValue }
        return Int(min(max(value.rounded(), Double(range.lowerBound)), Double(range.upperBound)))
    }

    /// Keeps the highlight of an item from covering its neighbours, without growing at large spacing.
    public static func selectionPadding(for spacing: Int) -> Int {
        min(spacing, defaultValue)
    }
}

/// One running app with menu bar icons. The id names one process, not the app.
public struct MenuBarSpacingApp: Equatable, Identifiable, Sendable {
    public let id: String
    public let bundleID: String, name: String
    public let hasDockIcon: Bool, isPending: Bool
    /// Restarting it may stop connections, recordings or running tasks, so it is never preselected.
    public let needsCare: Bool

    public init(
        id: String, bundleID: String, name: String, hasDockIcon: Bool, isPending: Bool, needsCare: Bool = false
    ) {
        self.id = id
        self.bundleID = bundleID
        self.name = name
        self.hasDockIcon = hasDockIcon
        self.isPending = isPending
        self.needsCare = needsCare
    }
}

public struct MenuBarSpacingOwners: Equatable, Sendable {
    public enum Status: Equatable, Sendable { case notScanned, needsAccessibility, complete, incomplete }

    public var status: Status
    /// Sorted by name.
    public var apps: [MenuBarSpacingApp]
    /// Apps with icons that OnlySwitch must not restart itself.
    public var manualNames: [String]

    public init(status: Status = .notScanned, apps: [MenuBarSpacingApp] = [], manualNames: [String] = []) {
        self.status = status
        self.apps = apps
        self.manualNames = manualNames
    }
}

public enum MenuBarSpacingResult: Equatable, Sendable { case reopened, stillRunning, couldNotReopen, skipped }

public struct MenuBarSpacingReport: Equatable, Sendable {
    public var total: Int
    /// By app id.
    public var results: [String: MenuBarSpacingResult]
    public var isFinished: Bool

    public init(total: Int, results: [String: MenuBarSpacingResult] = [:], isFinished: Bool = false) {
        self.total = total
        self.results = results
        self.isFinished = isFinished
    }
}

public struct MenuBarSpacingValue: Equatable, Sendable {
    public var spacing: Int
    public var ownAppIsPending: Bool

    public init(spacing: Int, ownAppIsPending: Bool) {
        self.spacing = spacing
        self.ownAppIsPending = ownAppIsPending
    }
}
