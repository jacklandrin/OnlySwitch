import Foundation

/// Applied by both sides. With them the longest possible snapshot fits one encrypted frame.
public enum RemoteHomeAssistantLimits {
    /// Entities in one snapshot.
    public static let entities = 500
    /// Entity ids in one scope. Less than `entities`, so what the phone asks for by id is never cut off.
    public static let scopeIDs = 256
    /// Longer ids are dropped, never cut.
    public static let idBytes = 255
    /// Commands of one phone that wait for their result.
    public static let pendingCommands = 32

    /// Texts: at most so many characters and bytes of UTF-8.
    fileprivate static let name = (characters: 120, bytes: 512)
    fileprivate static let state = (characters: 64, bytes: 256)
    /// Also the device.
    fileprivate static let section = (characters: 80, bytes: 256)
    fileprivate static let unit = (characters: 16, bytes: 64)
    /// Also the symbol.
    fileprivate static let deviceClass = (characters: 64, bytes: 64)
}

private extension String {
    /// Without control characters and within the limit, never cut inside a character.
    func limited(to limit: (characters: Int, bytes: Int)) -> String {
        let clean = String(String.UnicodeScalarView(
            unicodeScalars.filter { $0.properties.generalCategory != .control }
        ))
        var bytes = 0
        var characters = 0
        var end = clean.startIndex
        while end < clean.endIndex, characters < limit.characters {
            bytes += clean[end].utf8.count
            guard bytes <= limit.bytes else { break }
            characters += 1
            clean.formIndex(after: &end)
        }
        return String(clean[..<end])
    }
}

/// What a phone wants to see.
public struct RemoteHomeAssistantScope: Codable, Equatable, Sendable {
    /// The entities ticked in the settings of the Mac.
    public let includesSelected: Bool
    /// These entities if Home Assistant has them, ticked or not. In the given order, each once.
    public let entityIDs: [String]

    public init(includesSelected: Bool, entityIDs: [String]) {
        self.includesSelected = includesSelected
        // Not lazy: a lazy sequence can be passed twice, which would find every id already seen.
        var seen = Set<String>()
        let usable = entityIDs.filter { $0.utf8.count <= RemoteHomeAssistantLimits.idBytes && seen.insert($0).inserted }
        self.entityIDs = Array(usable.prefix(RemoteHomeAssistantLimits.scopeIDs))
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            includesSelected: try container.decodeIfPresent(Bool.self, forKey: .includesSelected) ?? false,
            entityIDs: try container.decodeIfPresent([String].self, forKey: .entityIDs) ?? []
        )
    }

    /// Ends the subscription.
    public static let none = Self(includesSelected: false, entityIDs: [])
    public static let all = Self(includesSelected: true, entityIDs: [])
    public static func entities(_ ids: [String]) -> Self { .init(includesSelected: false, entityIDs: ids) }
    /// For an open gallery above placed modules, which can show entities that are no longer ticked.
    public static func all(and ids: [String]) -> Self { .init(includesSelected: true, entityIDs: ids) }

    public var isEmpty: Bool { !includesSelected && entityIDs.isEmpty }
}

/// Replaces the subscription before it. There is at most one per session.
public struct RemoteHomeAssistantSubscription: Codable, Equatable, Sendable {
    /// Returned in every snapshot, so that the phone can tell those of an earlier scope apart.
    public let id: UUID
    public let scope: RemoteHomeAssistantScope

    public init(id: UUID, scope: RemoteHomeAssistantScope) {
        self.id = id
        self.scope = scope
    }
}

public struct RemoteHomeAssistantEntity: Codable, Equatable, Identifiable, Sendable {
    /// An unknown value decodes as `.readOnly`.
    public enum Control: String, Codable, Equatable, Sendable {
        case toggle, dimmableLight, run, press, readOnly
    }

    public let id: String
    public let name: String
    /// As Home Assistant reports it: `on`, `off`, `unavailable`, `unknown`, or any other text.
    public let state: String
    /// For a state that is a number or a time: the phone formats it in its own language.
    public let unit: String?
    public let deviceClass: String?
    /// The title above the entity. `nil` for entities without an area.
    public let section: String?
    public let device: String?
    /// An SF Symbol.
    public let symbol: String
    public let control: Control
    /// What the slider of the Mac shows, 0 to 100. `nil` for everything but a dimmable light.
    public let brightness: Int?
    /// Ticked in the settings of the Mac. Only these are offered for placing.
    public let isSelected: Bool
    /// Whether the Mac accepts a command now.
    public let canOperate: Bool

    public init(
        id: String, name: String, state: String, unit: String? = nil, deviceClass: String? = nil,
        section: String? = nil, device: String? = nil, symbol: String, control: Control, brightness: Int? = nil,
        isSelected: Bool, canOperate: Bool
    ) {
        self.id = id
        self.name = name.limited(to: RemoteHomeAssistantLimits.name)
        self.state = state.limited(to: RemoteHomeAssistantLimits.state)
        self.unit = unit?.limited(to: RemoteHomeAssistantLimits.unit)
        self.deviceClass = deviceClass?.limited(to: RemoteHomeAssistantLimits.deviceClass)
        self.section = section?.limited(to: RemoteHomeAssistantLimits.section)
        self.device = device?.limited(to: RemoteHomeAssistantLimits.section)
        self.symbol = symbol.limited(to: RemoteHomeAssistantLimits.deviceClass)
        self.control = control
        self.brightness = brightness.map { min(max($0, 0), 100) }
        self.isSelected = isSelected
        self.canOperate = canOperate
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String? { try container.decodeIfPresent(String.self, forKey: key) }
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            state: try container.decode(String.self, forKey: .state),
            unit: try text(.unit),
            deviceClass: try text(.deviceClass),
            section: try text(.section),
            device: try text(.device),
            symbol: try text(.symbol) ?? "circle.grid.2x2",
            control: (try? container.decode(Control.self, forKey: .control)) ?? .readOnly,
            brightness: try container.decodeIfPresent(Int.self, forKey: .brightness),
            isSelected: try container.decodeIfPresent(Bool.self, forKey: .isSelected) ?? false,
            canOperate: try container.decodeIfPresent(Bool.self, forKey: .canOperate) ?? false
        )
    }
}

/// Everything in the scope of the subscription, in the order of the Mac's tab. Never a part of it.
///
/// An entity the phone asked for that is not listed while `status` is `.connected` is missing in Home Assistant.
/// In any other status it is only unknown. That the Mac itself is offline is known from the connection to it.
public struct RemoteHomeAssistantSnapshot: Codable, Equatable, Sendable {
    /// An unknown value decodes as `.offline`. Carries no address and no cause.
    public enum Status: String, Codable, Equatable, Sendable {
        /// No server is set up on the Mac.
        case notConfigured
        case connecting
        case connected
        /// Home Assistant cannot be reached. The Mac tries again by itself.
        case offline
        /// Only someone at the Mac can continue, for example with a new token.
        case needsAttention
    }

    public let subscriptionID: UUID
    public let status: Status
    /// Without a connection these are the last known values.
    public let entities: [RemoteHomeAssistantEntity]

    public init(subscriptionID: UUID, status: Status, entities: [RemoteHomeAssistantEntity]) {
        self.subscriptionID = subscriptionID
        self.status = status
        self.entities = Array(
            entities.lazy
                .filter { $0.id.utf8.count <= RemoteHomeAssistantLimits.idBytes }
                .prefix(RemoteHomeAssistantLimits.entities)
        )
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            subscriptionID: try container.decode(UUID.self, forKey: .subscriptionID),
            status: (try? container.decode(Status.self, forKey: .status)) ?? .offline,
            entities: try container.decodeIfPresent([RemoteHomeAssistantEntity].self, forKey: .entities) ?? []
        )
    }
}

public struct RemoteHomeAssistantCommand: Codable, Equatable, Sendable {
    /// On the wire an object with `kind`, and `percent` and `isFinal` for `setBrightness`.
    public enum Action: Codable, Equatable, Sendable {
        case turnOn, turnOff, run, press
        /// 0 to 100. `isFinal` is false while the slider is dragged.
        case setBrightness(percent: Int, isFinal: Bool)
        /// Anything this version does not know. Refused with a result instead of closing the session.
        case unsupported

        private enum CodingKeys: String, CodingKey {
            case kind, percent, isFinal
        }

        private enum Kind: String, Codable {
            case turnOn, turnOff, run, press, setBrightness, unsupported
        }

        public init(from decoder: any Decoder) throws {
            // Never throws: an error would close the session of a newer phone.
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            switch try? container?.decode(Kind.self, forKey: .kind) {
            case .turnOn: self = .turnOn
            case .turnOff: self = .turnOff
            case .run: self = .run
            case .press: self = .press
            case .setBrightness:
                guard let percent = try? container?.decode(Int.self, forKey: .percent) else {
                    self = .unsupported
                    return
                }
                self = .setBrightness(
                    percent: min(max(percent, 0), 100),
                    isFinal: (try? container?.decode(Bool.self, forKey: .isFinal)) ?? true
                )
            case .unsupported, nil: self = .unsupported
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .turnOn: try container.encode(Kind.turnOn, forKey: .kind)
            case .turnOff: try container.encode(Kind.turnOff, forKey: .kind)
            case .run: try container.encode(Kind.run, forKey: .kind)
            case .press: try container.encode(Kind.press, forKey: .kind)
            case .unsupported: try container.encode(Kind.unsupported, forKey: .kind)
            case let .setBrightness(percent, isFinal):
                try container.encode(Kind.setBrightness, forKey: .kind)
                try container.encode(percent, forKey: .percent)
                try container.encode(isFinal, forKey: .isFinal)
            }
        }
    }

    public let requestID: UUID
    public let entityID: String
    public let action: Action

    public init(requestID: UUID, entityID: String, action: Action) {
        self.requestID = requestID
        self.entityID = entityID
        self.action = action
    }
}

/// Exactly one for every command, unless the session ends first.
public struct RemoteHomeAssistantCommandResult: Codable, Equatable, Sendable {
    /// Only a category, never a text of Home Assistant. An unknown value decodes as `.unconfirmed`.
    public enum Failure: String, Codable, Equatable, Sendable {
        /// Home Assistant does not have the entity, or this phone may not operate it.
        case notFound
        /// The action does not fit the entity.
        case notSupported
        /// The entity cannot be operated in its present state.
        case unavailable
        /// The Mac is not connected to Home Assistant. Nothing was sent.
        case notConnected
        /// Home Assistant refused it, or too many commands are waiting.
        case rejected
        /// Sent, but it is not known whether it worked. Never sent again.
        case unconfirmed
    }

    public let requestID: UUID
    /// `nil` if it worked. For a value of a running drag: if the Mac accepted it.
    public let failure: Failure?

    public init(requestID: UUID, failure: Failure?) {
        self.requestID = requestID
        self.failure = failure
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let requestID = try container.decode(UUID.self, forKey: .requestID)
        guard container.contains(.failure), try !container.decodeNil(forKey: .failure) else {
            self.init(requestID: requestID, failure: nil)
            return
        }
        // Whatever it is, it is not a success.
        self.init(
            requestID: requestID,
            failure: (try? container.decode(Failure.self, forKey: .failure)) ?? .unconfirmed
        )
    }
}
