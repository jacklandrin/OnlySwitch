import AVFAudio
import Dependencies
import DependenciesMacros

enum RemoteMicrophonePermission: Equatable, Sendable { case undetermined, denied, granted }
enum RemoteMicrophoneError: Error, Equatable, Sendable { case unavailable, interrupted }

@DependencyClient
struct RemoteMicrophoneClient: Sendable {
    var permission: @Sendable () -> RemoteMicrophonePermission = { .denied }
    /// Shows the system prompt the first time. Call only from an explicit user action.
    var requestPermission: @Sendable () async -> Bool = { false }
    /// Records until `finish`, then delivers the rest and ends. Ending the stream early stops the microphone at once.
    var record: @Sendable () -> AsyncThrowingStream<Data, any Error> = { .finished() }
    var finish: @Sendable () async -> Void
}

extension RemoteMicrophoneClient: DependencyKey {
    static let liveValue = Self(
        permission: {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: .granted
            case .undetermined: .undetermined
            default: .denied
            }
        },
        requestPermission: { await AVAudioApplication.requestRecordPermission() },
        record: { RemoteMicrophoneRecorder.shared.record() },
        finish: { RemoteMicrophoneRecorder.shared.finish() }
    )
    static let testValue = Self()
    /// Review Demo never opens the microphone.
    static let reviewDemo = Self(permission: { .denied }, requestPermission: { false }, record: { .finished() }, finish: {})
}

extension DependencyValues {
    var remoteMicrophone: RemoteMicrophoneClient {
        get { self[RemoteMicrophoneClient.self] }
        set { self[RemoteMicrophoneClient.self] = newValue }
    }
}
