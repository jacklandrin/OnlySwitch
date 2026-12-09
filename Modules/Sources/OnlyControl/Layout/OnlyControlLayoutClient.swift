import ComposableArchitecture
import Extensions
import Foundation
import OSLog

public enum OnlyControlLayoutLoadResult: Equatable, Sendable {
    case missing
    case loaded(OnlyControlLayout)
    /// Stored data this build cannot read (corrupt or newer). Never overwrite it automatically.
    case unreadable
}

public struct OnlyControlLayoutClient: Sendable {
    public var load: @Sendable () -> OnlyControlLayoutLoadResult
    public var save: @Sendable (OnlyControlLayout) -> Void
    /// Read-only: the legacy order weights are only used for the one-time migration.
    public var legacyOrderWeights: @Sendable () -> [String: Int]

    public init(
        load: @escaping @Sendable () -> OnlyControlLayoutLoadResult = { .missing },
        save: @escaping @Sendable (OnlyControlLayout) -> Void = { _ in },
        legacyOrderWeights: @escaping @Sendable () -> [String: Int] = { [:] }
    ) {
        self.load = load
        self.save = save
        self.legacyOrderWeights = legacyOrderWeights
    }

    public static func userDefaults(
        _ defaults: UserDefaults,
        key: String = UserDefaults.Key.onlyControlLayout,
        legacyKey: String = UserDefaults.Key.onlyControlOrderWeight
    ) -> Self {
        // `UserDefaults` is documented as thread-safe but not declared `Sendable`.
        let defaults = UncheckedSendable(defaults)
        return Self(
            load: {
                guard let value = defaults.value.object(forKey: key) else { return .missing }
                guard let data = value as? Data,
                      let layout = try? JSONDecoder().decode(OnlyControlLayout.self, from: data),
                      layout.version <= OnlyControlLayout.currentVersion
                else {
                    Logger.settings.warning("Only Control layout is unreadable; keeping the stored value")
                    return .unreadable
                }
                return .loaded(layout)
            },
            save: { layout in
                do {
                    defaults.value.set(try JSONEncoder().encode(layout), forKey: key)
                } catch {
                    Logger.settings.error("Failed to encode the Only Control layout")
                }
            },
            legacyOrderWeights: {
                defaults.value.dictionary(forKey: legacyKey) as? [String: Int] ?? [:]
            }
        )
    }
}

extension OnlyControlLayoutClient: DependencyKey {
    public static let liveValue = Self.userDefaults(.standard)
    /// Inert on purpose, so reducer tests need no override.
    public static let testValue = Self()
}

public extension DependencyValues {
    var onlyControlLayout: OnlyControlLayoutClient {
        get { self[OnlyControlLayoutClient.self] }
        set { self[OnlyControlLayoutClient.self] = newValue }
    }
}
