import Foundation
import MenuBarSpacing
import OSLog

/// Reads and writes the spacing preference and keeps the history that "pending" is estimated from.
actor MenuBarSpacingPreferenceStore {
    enum SaveError: Error { case notStored }

    static let spacingKey = "NSStatusItemSpacing"
    static let paddingKey = "NSStatusItemSelectionPadding"
    /// Per Mac, so it is not part of a settings backup.
    static let historyKey = "menuBarSpacingHistory"

    private let read: @Sendable (String) -> Int?
    private let readAnyHost: @Sendable (String) -> Int?
    private let write: @Sendable (String, Int?) -> Void
    private let synchronize: @Sendable () -> Bool
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let ownLaunchDate: Date?

    init(
        read: @escaping @Sendable (String) -> Int?,
        readAnyHost: @escaping @Sendable (String) -> Int? = { _ in nil },
        write: @escaping @Sendable (String, Int?) -> Void,
        synchronize: @escaping @Sendable () -> Bool,
        defaults: sending UserDefaults,
        now: @escaping @Sendable () -> Date,
        ownLaunchDate: Date?
    ) {
        self.read = read
        self.readAnyHost = readAnyHost
        self.write = write
        self.synchronize = synchronize
        self.defaults = defaults
        self.now = now
        self.ownLaunchDate = ownLaunchDate
    }

    /// Another tool may have stored a string.
    static func number(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: number.intValue
        case let string as String: Int(string.trimmingCharacters(in: .whitespaces))
        default: nil
        }
    }

    /// What apps use: the current host's value, else the one for any host, else the default.
    func load() -> MenuBarSpacingValue {
        value(of: read(Self.spacingKey) ?? readAnyHost(Self.spacingKey) ?? MenuBarSpacingLimits.defaultValue)
    }

    /// Whether a current-host value exists that a reset would act on.
    func hasStoredOverride() -> Bool {
        read(Self.spacingKey) != nil || read(Self.paddingKey) != nil
    }

    /// The default removes both keys, which leaves macOS in charge. A key that also has an any-host value
    /// is written instead, or that value would apply again.
    func save(_ spacing: Int) throws -> MenuBarSpacingValue {
        // Notices a value another tool set, before it is overwritten.
        _ = load()
        let isDefault = spacing == MenuBarSpacingLimits.defaultValue
        let stored = isDefault && readAnyHost(Self.spacingKey) == nil ? nil : spacing
        let padding = isDefault && readAnyHost(Self.paddingKey) == nil
            ? nil : MenuBarSpacingLimits.selectionPadding(for: spacing)
        write(Self.spacingKey, stored)
        write(Self.paddingKey, padding)
        guard synchronize(), read(Self.paddingKey) == padding, read(Self.spacingKey) == stored else {
            Logger.app.error("The menu bar spacing preference was not stored")
            throw SaveError.notStored
        }
        return value(of: spacing)
    }

    /// The history and the current value, for judging which running apps are pending.
    func state() -> (history: MenuBarSpacingHistory, spacing: Int) {
        let spacing = load().spacing
        return (history(current: spacing), spacing)
    }

    private func value(of spacing: Int) -> MenuBarSpacingValue {
        var history = history(current: spacing)
        history.record(spacing, at: now())
        store(history)
        let isPending = ownLaunchDate.map { history.value(at: $0) != spacing } ?? false
        return .init(spacing: spacing, ownAppIsPending: isPending)
    }

    private func history(current: Int) -> MenuBarSpacingHistory {
        defaults.data(forKey: Self.historyKey)
            .flatMap { try? JSONDecoder().decode(MenuBarSpacingHistory.self, from: $0) }
            ?? MenuBarSpacingHistory(initial: current)
    }

    private func store(_ history: MenuBarSpacingHistory) {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: Self.historyKey)
    }
}
