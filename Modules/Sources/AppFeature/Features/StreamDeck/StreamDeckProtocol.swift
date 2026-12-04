import Defines
import Extensions
import Foundation
import Switches

enum StreamDeckRequest: Equatable {
    private struct Payload: Decodable {
        enum Operation: String, Decodable {
            case list
            case status
            case toggle
        }

        let operation: Operation
        let id: String?
    }

    case list
    case status(SwitchType)
    case toggle(SwitchType)

    static let controls: [SwitchType] = [.keepAwake, .darkMode, .hiddeDesktop]

    init?(frame: Data) {
        guard let request = try? JSONDecoder().decode(Payload.self, from: frame) else { return nil }
        if request.operation == .list {
            guard request.id == nil else { return nil }
            self = .list
            return
        }
        guard let type = Self.controls.first(where: { String($0.legacyIdentifier) == request.id }) else {
            return nil
        }
        self = request.operation == .status ? .status(type) : .toggle(type)
    }
}

struct StreamDeckResponse: Encodable {
    enum Failure: String, Encodable {
        case unavailable
        case invalidRequest
        case operationFailed
    }

    enum State: String, Encodable {
        case on
        case off
        case unknown

        init(_ value: Bool?) {
            switch value {
            case true?: self = .on
            case false?: self = .off
            case nil: self = .unknown
            }
        }
    }

    struct Control: Encodable {
        let id: String
        let title: String
    }

    var controls: [Control]?
    var state: State?
    var error: Failure?
}

@MainActor
private final class StreamDeckCommands {
    private var toggling = Set<SwitchType>()

    func respond(to request: StreamDeckRequest) async -> StreamDeckResponse {
        switch request {
        case .list:
            return .init(controls: StreamDeckRequest.controls.map { type in
                .init(id: String(type.legacyIdentifier), title: type.barInfo().title.localized())
            })
        case let .status(type):
            return .init(state: .init(await ExternalSwitchStatus.read(type)))
        case let .toggle(type):
            return await toggle(type)
        }
    }

    private func toggle(_ type: SwitchType) async -> StreamDeckResponse {
        guard toggling.insert(type).inserted else { return .init(error: .unavailable) }
        defer { toggling.remove(type) }

        let provider = type.getNewSwitchInstance()
        guard type.barInfo().controlType == .Switch,
              RemoteCatalogProvider.availability(for: type, control: provider).isAvailable,
              let status = await ExternalSwitchStatus.read(type),
              !Task.isCancelled else { return .init(error: .unavailable) }

        defer { NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: type) }
        do {
            try await provider.operateSwitch(isOn: !status)
            return .init(state: .init(await ExternalSwitchStatus.read(type)))
        } catch {
            return .init(error: .operationFailed)
        }
    }
}

extension StreamDeckBridge {
    static let shared = {
        let commands = StreamDeckCommands()
        return StreamDeckBridge(
            directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".onlyswitch"),
            respond: commands.respond
        )
    }()
}
