import Foundation

private enum Limits {
    static let spacing = 0...24
    static let entries = 64

    static func name(_ name: String) -> String { String(name.prefix(120)) }
    static func names(_ names: [String]) -> [String] { names.prefix(entries).map(name) }
}

/// One running Mac app with menu bar icons. The id names one process, so it is of no use after a restart.
public struct RemoteMenuBarSpacingApp: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let hasDockIcon: Bool
    /// Probably still uses the old spacing.
    public let isPending: Bool
    /// Quitting it can interrupt the person at the Mac, so it is never selected for them.
    public let needsCare: Bool

    public init(id: String, name: String, hasDockIcon: Bool, isPending: Bool, needsCare: Bool = false) {
        self.id = id
        self.name = Limits.name(name)
        self.hasDockIcon = hasDockIcon
        self.isPending = isPending
        self.needsCare = needsCare
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            hasDockIcon: try container.decodeIfPresent(Bool.self, forKey: .hasDockIcon) ?? false,
            isPending: try container.decodeIfPresent(Bool.self, forKey: .isPending) ?? false,
            needsCare: try container.decodeIfPresent(Bool.self, forKey: .needsCare) ?? false
        )
    }
}

public struct RemoteMenuBarSpacingSnapshot: Codable, Equatable, Sendable {
    public enum AppsStatus: String, Codable, Equatable, Sendable {
        case notScanned, needsAccessibility, complete, incomplete
    }

    public let revision: UInt64
    /// 0...24 points.
    public let spacing: Int
    public let appsStatus: AppsStatus
    /// The apps the phone may ask the Mac to restart.
    public let apps: [RemoteMenuBarSpacingApp]
    /// Apps with icons that must be restarted at the Mac.
    public let manualNames: [String]
    public let ownAppIsPending: Bool
    public let isApplying: Bool
    public let completed: Int
    public let total: Int
    /// Names of apps that are still running or could not be reopened.
    public let problems: [String]
    /// The Mac is still saving or looking for apps, so `isPending` can belong to an earlier spacing.
    public let isUpdatingApps: Bool
    /// The last spacing could not be saved on the Mac.
    public let saveFailed: Bool

    public init(
        revision: UInt64, spacing: Int, appsStatus: AppsStatus, apps: [RemoteMenuBarSpacingApp], manualNames: [String],
        ownAppIsPending: Bool, isApplying: Bool, completed: Int, total: Int, problems: [String],
        isUpdatingApps: Bool = false, saveFailed: Bool = false
    ) {
        self.revision = revision
        self.spacing = min(max(spacing, Limits.spacing.lowerBound), Limits.spacing.upperBound)
        self.appsStatus = appsStatus
        self.apps = Array(apps.prefix(Limits.entries))
        self.manualNames = Limits.names(manualNames)
        self.ownAppIsPending = ownAppIsPending
        self.isApplying = isApplying
        self.total = max(0, total)
        self.completed = min(max(0, completed), self.total)
        self.problems = Limits.names(problems)
        self.isUpdatingApps = isUpdatingApps
        self.saveFailed = saveFailed
    }

    /// An unknown status decodes as `.notScanned`, so a newer Mac never breaks an older client.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            revision: try container.decode(UInt64.self, forKey: .revision),
            spacing: try container.decode(Int.self, forKey: .spacing),
            appsStatus: (try? container.decode(AppsStatus.self, forKey: .appsStatus)) ?? .notScanned,
            apps: try container.decodeIfPresent([RemoteMenuBarSpacingApp].self, forKey: .apps) ?? [],
            manualNames: try container.decodeIfPresent([String].self, forKey: .manualNames) ?? [],
            ownAppIsPending: try container.decodeIfPresent(Bool.self, forKey: .ownAppIsPending) ?? false,
            isApplying: try container.decodeIfPresent(Bool.self, forKey: .isApplying) ?? false,
            completed: try container.decodeIfPresent(Int.self, forKey: .completed) ?? 0,
            total: try container.decodeIfPresent(Int.self, forKey: .total) ?? 0,
            problems: try container.decodeIfPresent([String].self, forKey: .problems) ?? [],
            isUpdatingApps: try container.decodeIfPresent(Bool.self, forKey: .isUpdatingApps) ?? false,
            saveFailed: try container.decodeIfPresent(Bool.self, forKey: .saveFailed) ?? false
        )
    }
}

public enum RemoteMenuBarSpacingCommand: Codable, Equatable, Sendable {
    case setSpacing(Int)
    case reset
    case refreshApps
    /// Quits and reopens exactly these apps, by the ids of the last snapshot.
    case apply(appIDs: [String])
}
