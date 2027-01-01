import Foundation

public enum RemoteMessage: Codable, Equatable, Sendable {
    case clientHello(ClientHello)
    case serverHello(ServerHello)
    case pairingRequest
    case pairingProof(PairingProof)
    case pairingResult(Result<PairingSuccess, RemoteProtocolError>)
    case pairingPrepared(PairingPrepared)
    case pairingCommit(PairingTransactionCommand)
    case pairingAbort(PairingTransactionCommand)
    case pairingStatusRequest(PairingTransactionCommand)
    case pairingStatus(PairingTransactionStatus)
    case pairingCommitted(PairingTransactionCommand)
    case authenticationProof(AuthenticationProof)
    case authenticationResult(Result<AuthenticationSuccess, RemoteProtocolError>)
    case catalogRequest
    case catalogSnapshot(revision: UInt64, controls: [RemoteControlDescriptor])
    case catalogChanged(revision: UInt64)
    case subscriptionUpdate(Set<RemoteControlID>)
    case statusSnapshot([RemoteControlStatus])
    case statusChanged(RemoteControlStatus)
    case actionRequest(RemoteActionRequest)
    case actionResult(RemoteActionResult)
    case soundMixerSnapshotRequest
    case soundMixerSnapshot(RemoteSoundMixerSnapshot)
    case soundMixerCommand(RemoteSoundMixerCommand)
    case systemMonitorSubscriptionUpdate(Bool)
    case systemMonitorSnapshot(SystemMonitorSnapshot)
    case soundMixerSubscriptionUpdate(Bool)
    case brightnessSubscriptionUpdate(Bool)
    case brightnessSnapshot(RemoteBrightnessSnapshot)
    case brightnessCommand(RemoteBrightnessCommand)
    case menuBarSpacingSubscriptionUpdate(Bool)
    case menuBarSpacingSnapshot(RemoteMenuBarSpacingSnapshot)
    case menuBarSpacingCommand(RemoteMenuBarSpacingCommand)
    case homeAssistantSubscriptionUpdate(RemoteHomeAssistantSubscription)
    case homeAssistantSnapshot(RemoteHomeAssistantSnapshot)
    case homeAssistantCommand(RemoteHomeAssistantCommand)
    case homeAssistantCommandResult(RemoteHomeAssistantCommandResult)
    case trackpadEvents([RemoteTrackpadEvent])
    case trackpadStatusRequest(prompt: Bool)
    case trackpadStatus(RemoteTrackpadStatus)
    case skywalkVoice(RemoteSkywalkVoiceMessage)
    case skywalkVoiceStatus(RemoteSkywalkVoiceStatus)
    case codexUsageRequest(RemoteCodexUsageRequest)
    case codexUsageResult(RemoteCodexUsageResult)
    case claudeUsageRequest(RemoteClaudeUsageRequest)
    case claudeUsageResult(RemoteClaudeUsageResult)
    case aphroditeLibraryRequest
    case aphroditeLibraryManifest(AphroditeRemoteLibraryManifest)
    case aphroditeDocumentChunk(AphroditeRemoteDocumentChunk)
    case aphroditeTransferComplete(UUID)
    case screenshotsSubscriptionUpdate(Bool)
    case screenshotsLibrary(RemoteScreenshotLibrary)
    case screenshotThumbnailsRequest(RemoteScreenshotThumbnailsRequest)
    case screenshotThumbnailsResult(RemoteScreenshotThumbnailsResult)
    case screenshotImageRequest(RemoteScreenshotImageRequest)
    case screenshotImageManifest(RemoteScreenshotImageManifest)
    case screenshotImageChunk(RemoteScreenshotImageChunk)
    case screenshotDeleteRequest(RemoteScreenshotDeleteRequest)
    case screenshotDeleteResult(RemoteScreenshotDeleteResult)
    case screenshotRequestFailed(RemoteScreenshotRequestFailure)
    case ping(UInt64)
    case pong(UInt64)
    case credentialRevoked
    case credentialRevocationProof(CredentialRevocationProof)
    case sessionError(RemoteProtocolError)

    enum CodingKeys: String, CodingKey {
        case type
        case payload
        case revision
        case controls
        case success
        case failure
    }

    enum Kind: String, Codable {
        case clientHello
        case serverHello
        case pairingRequest
        case pairingProof
        case pairingResult
        case pairingPrepared
        case pairingCommit
        case pairingAbort
        case pairingStatusRequest
        case pairingStatus
        case pairingCommitted
        case authenticationProof
        case authenticationResult
        case catalogRequest
        case catalogSnapshot
        case catalogChanged
        case subscriptionUpdate
        case statusSnapshot
        case statusChanged
        case actionRequest
        case actionResult
        case soundMixerSnapshotRequest
        case soundMixerSnapshot
        case soundMixerCommand
        case systemMonitorSubscriptionUpdate
        case systemMonitorSnapshot
        case soundMixerSubscriptionUpdate
        case brightnessSubscriptionUpdate
        case brightnessSnapshot
        case brightnessCommand
        case menuBarSpacingSubscriptionUpdate
        case menuBarSpacingSnapshot
        case menuBarSpacingCommand
        case homeAssistantSubscriptionUpdate
        case homeAssistantSnapshot
        case homeAssistantCommand
        case homeAssistantCommandResult
        case trackpadEvents
        case trackpadStatusRequest
        case trackpadStatus
        case skywalkVoice
        case skywalkVoiceStatus
        case codexUsageRequest
        case codexUsageResult
        case claudeUsageRequest
        case claudeUsageResult
        case aphroditeLibraryRequest
        case aphroditeLibraryManifest
        case aphroditeDocumentChunk
        case aphroditeTransferComplete
        case screenshotsSubscriptionUpdate
        case screenshotsLibrary
        case screenshotThumbnailsRequest
        case screenshotThumbnailsResult
        case screenshotImageRequest
        case screenshotImageManifest
        case screenshotImageChunk
        case screenshotDeleteRequest
        case screenshotDeleteResult
        case screenshotRequestFailed
        case ping
        case pong
        case credentialRevoked
        case credentialRevocationProof
        case sessionError
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .clientHello:
            self = .clientHello(try container.decode(ClientHello.self, forKey: .payload))
        case .serverHello:
            self = .serverHello(try container.decode(ServerHello.self, forKey: .payload))
        case .pairingRequest:
            self = .pairingRequest
        case .pairingProof:
            self = .pairingProof(try container.decode(PairingProof.self, forKey: .payload))
        case .pairingResult:
            self = .pairingResult(try Self.decodeResult(PairingSuccess.self, from: container))
        case .pairingPrepared:
            self = .pairingPrepared(try container.decode(PairingPrepared.self, forKey: .payload))
        case .pairingCommit:
            self = .pairingCommit(try container.decode(PairingTransactionCommand.self, forKey: .payload))
        case .pairingAbort:
            self = .pairingAbort(try container.decode(PairingTransactionCommand.self, forKey: .payload))
        case .pairingStatusRequest:
            self = .pairingStatusRequest(try container.decode(PairingTransactionCommand.self, forKey: .payload))
        case .pairingStatus:
            self = .pairingStatus(try container.decode(PairingTransactionStatus.self, forKey: .payload))
        case .pairingCommitted:
            self = .pairingCommitted(try container.decode(PairingTransactionCommand.self, forKey: .payload))
        case .authenticationProof:
            self = .authenticationProof(try container.decode(AuthenticationProof.self, forKey: .payload))
        case .authenticationResult:
            self = .authenticationResult(try Self.decodeResult(AuthenticationSuccess.self, from: container))
        case .catalogRequest:
            self = .catalogRequest
        case .catalogSnapshot:
            self = .catalogSnapshot(
                revision: try container.decode(UInt64.self, forKey: .revision),
                controls: try container.decode([RemoteControlDescriptor].self, forKey: .controls)
            )
        case .catalogChanged:
            self = .catalogChanged(revision: try container.decode(UInt64.self, forKey: .revision))
        case .subscriptionUpdate:
            self = .subscriptionUpdate(try container.decode(Set<RemoteControlID>.self, forKey: .payload))
        case .statusSnapshot:
            self = .statusSnapshot(try container.decode([RemoteControlStatus].self, forKey: .payload))
        case .statusChanged:
            self = .statusChanged(try container.decode(RemoteControlStatus.self, forKey: .payload))
        case .actionRequest:
            self = .actionRequest(try container.decode(RemoteActionRequest.self, forKey: .payload))
        case .actionResult:
            self = .actionResult(try container.decode(RemoteActionResult.self, forKey: .payload))
        case .soundMixerSnapshotRequest:
            self = .soundMixerSnapshotRequest
        case .soundMixerSnapshot:
            self = .soundMixerSnapshot(try container.decode(RemoteSoundMixerSnapshot.self, forKey: .payload))
        case .soundMixerCommand:
            self = .soundMixerCommand(try container.decode(RemoteSoundMixerCommand.self, forKey: .payload))
        case .systemMonitorSubscriptionUpdate:
            self = .systemMonitorSubscriptionUpdate(try container.decode(Bool.self, forKey: .payload))
        case .systemMonitorSnapshot:
            self = .systemMonitorSnapshot(try container.decode(SystemMonitorSnapshot.self, forKey: .payload))
        case .soundMixerSubscriptionUpdate:
            self = .soundMixerSubscriptionUpdate(try container.decode(Bool.self, forKey: .payload))
        case .brightnessSubscriptionUpdate:
            self = .brightnessSubscriptionUpdate(try container.decode(Bool.self, forKey: .payload))
        case .brightnessSnapshot:
            self = .brightnessSnapshot(try container.decode(RemoteBrightnessSnapshot.self, forKey: .payload))
        case .brightnessCommand:
            self = .brightnessCommand(try container.decode(RemoteBrightnessCommand.self, forKey: .payload))
        case .menuBarSpacingSubscriptionUpdate:
            self = .menuBarSpacingSubscriptionUpdate(try container.decode(Bool.self, forKey: .payload))
        case .menuBarSpacingSnapshot:
            self = .menuBarSpacingSnapshot(try container.decode(RemoteMenuBarSpacingSnapshot.self, forKey: .payload))
        case .menuBarSpacingCommand:
            self = .menuBarSpacingCommand(try container.decode(RemoteMenuBarSpacingCommand.self, forKey: .payload))
        case .homeAssistantSubscriptionUpdate:
            self = .homeAssistantSubscriptionUpdate(try container.decode(RemoteHomeAssistantSubscription.self, forKey: .payload))
        case .homeAssistantSnapshot:
            self = .homeAssistantSnapshot(try container.decode(RemoteHomeAssistantSnapshot.self, forKey: .payload))
        case .homeAssistantCommand:
            self = .homeAssistantCommand(try container.decode(RemoteHomeAssistantCommand.self, forKey: .payload))
        case .homeAssistantCommandResult:
            self = .homeAssistantCommandResult(try container.decode(RemoteHomeAssistantCommandResult.self, forKey: .payload))
        case .trackpadEvents:
            self = .trackpadEvents(try container.decode([RemoteTrackpadEvent].self, forKey: .payload))
        case .trackpadStatusRequest:
            self = .trackpadStatusRequest(
                prompt: try container.decode(TrackpadStatusRequestPayload.self, forKey: .payload).prompt
            )
        case .trackpadStatus:
            self = .trackpadStatus(try container.decode(RemoteTrackpadStatus.self, forKey: .payload))
        case .skywalkVoice:
            self = .skywalkVoice(try container.decode(RemoteSkywalkVoiceMessage.self, forKey: .payload))
        case .skywalkVoiceStatus:
            self = .skywalkVoiceStatus(try container.decode(RemoteSkywalkVoiceStatus.self, forKey: .payload))
        case .codexUsageRequest:
            self = .codexUsageRequest(try container.decode(RemoteCodexUsageRequest.self, forKey: .payload))
        case .codexUsageResult:
            self = .codexUsageResult(try container.decode(RemoteCodexUsageResult.self, forKey: .payload))
        case .claudeUsageRequest:
            self = .claudeUsageRequest(try container.decode(RemoteClaudeUsageRequest.self, forKey: .payload))
        case .claudeUsageResult:
            self = .claudeUsageResult(try container.decode(RemoteClaudeUsageResult.self, forKey: .payload))
        case .aphroditeLibraryRequest:
            self = .aphroditeLibraryRequest
        case .aphroditeLibraryManifest:
            self = .aphroditeLibraryManifest(try container.decode(AphroditeRemoteLibraryManifest.self, forKey: .payload))
        case .aphroditeDocumentChunk:
            self = .aphroditeDocumentChunk(try container.decode(AphroditeRemoteDocumentChunk.self, forKey: .payload))
        case .aphroditeTransferComplete:
            self = .aphroditeTransferComplete(try container.decode(UUID.self, forKey: .payload))
        case .screenshotsSubscriptionUpdate:
            self = .screenshotsSubscriptionUpdate(try container.decode(Bool.self, forKey: .payload))
        case .screenshotsLibrary:
            self = .screenshotsLibrary(try container.decode(RemoteScreenshotLibrary.self, forKey: .payload))
        case .screenshotThumbnailsRequest:
            self = .screenshotThumbnailsRequest(try container.decode(RemoteScreenshotThumbnailsRequest.self, forKey: .payload))
        case .screenshotThumbnailsResult:
            self = .screenshotThumbnailsResult(try container.decode(RemoteScreenshotThumbnailsResult.self, forKey: .payload))
        case .screenshotImageRequest:
            self = .screenshotImageRequest(try container.decode(RemoteScreenshotImageRequest.self, forKey: .payload))
        case .screenshotImageManifest:
            self = .screenshotImageManifest(try container.decode(RemoteScreenshotImageManifest.self, forKey: .payload))
        case .screenshotImageChunk:
            self = .screenshotImageChunk(try container.decode(RemoteScreenshotImageChunk.self, forKey: .payload))
        case .screenshotDeleteRequest:
            self = .screenshotDeleteRequest(try container.decode(RemoteScreenshotDeleteRequest.self, forKey: .payload))
        case .screenshotDeleteResult:
            self = .screenshotDeleteResult(try container.decode(RemoteScreenshotDeleteResult.self, forKey: .payload))
        case .screenshotRequestFailed:
            self = .screenshotRequestFailed(try container.decode(RemoteScreenshotRequestFailure.self, forKey: .payload))
        case .ping:
            self = .ping(try container.decode(UInt64.self, forKey: .payload))
        case .pong:
            self = .pong(try container.decode(UInt64.self, forKey: .payload))
        case .credentialRevoked:
            self = .credentialRevoked
        case .credentialRevocationProof:
            self = .credentialRevocationProof(try container.decode(CredentialRevocationProof.self, forKey: .payload))
        case .sessionError:
            self = .sessionError(try container.decode(RemoteProtocolError.self, forKey: .payload))
        }
    }

    private static func decodeResult<Success: Decodable>(
        _ successType: Success.Type,
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> Result<Success, RemoteProtocolError> {
        let hasSuccess = container.contains(.success)
        let hasFailure = container.contains(.failure)
        guard hasSuccess != hasFailure else {
            throw DecodingError.dataCorruptedError(
                forKey: .success,
                in: container,
                debugDescription: "Result message must contain exactly one of success or failure."
            )
        }
        if hasSuccess {
            return .success(try container.decode(successType, forKey: .success))
        }
        return .failure(try container.decode(RemoteProtocolError.self, forKey: .failure))
    }
}
