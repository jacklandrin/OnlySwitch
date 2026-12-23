import AVFoundation
import ComposableArchitecture
import VisionKit

struct RemoteCameraClient: DependencyKey, Sendable {
    var requestAccess: @MainActor @Sendable () async -> Bool

    static let liveValue = Self {
        guard DataScannerViewController.isSupported else { return false }
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        return allowed && DataScannerViewController.isAvailable
    }
    static let testValue = Self { false }
}

extension DependencyValues {
    var remoteCamera: RemoteCameraClient {
        get { self[RemoteCameraClient.self] }
        set { self[RemoteCameraClient.self] = newValue }
    }
}

@Reducer
struct PairingScannerFeature {
    @ObservableState
    struct State: Equatable {
        enum Phase: Equatable { case idle, requesting, scanning, failed, finished(String) }
        var phase = Phase.idle
    }

    enum Action: Equatable {
        case start, authorized(Bool), detected(String), failed
    }

    @Dependency(\.remoteCamera) var camera

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .start:
                guard state.phase == .idle else { return .none }
                state.phase = .requesting
                return .run { [camera] send in
                    let allowed = await camera.requestAccess()
                    try Task.checkCancellation()
                    await send(.authorized(allowed))
                }
            case let .authorized(allowed):
                guard state.phase == .requesting else { return .none }
                state.phase = allowed ? .scanning : .failed
            case let .detected(text):
                guard state.phase == .scanning else { return .none }
                state.phase = .finished(text)
            case .failed:
                guard state.phase == .scanning else { return .none }
                state.phase = .failed
            }
            return .none
        }
    }
}
