import Foundation

extension RemoteMessage {
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .clientHello(value):
            try container.encode(Kind.clientHello, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .serverHello(value):
            try container.encode(Kind.serverHello, forKey: .type)
            try container.encode(value, forKey: .payload)
        case .pairingRequest:
            try container.encode(Kind.pairingRequest, forKey: .type)
        case let .pairingProof(value):
            try container.encode(Kind.pairingProof, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .pairingResult(result):
            try container.encode(Kind.pairingResult, forKey: .type)
            try Self.encodeResult(result, into: &container)
        case let .pairingPrepared(value):
            try container.encode(Kind.pairingPrepared, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .pairingCommit(value):
            try container.encode(Kind.pairingCommit, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .pairingAbort(value):
            try container.encode(Kind.pairingAbort, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .pairingStatusRequest(value):
            try container.encode(Kind.pairingStatusRequest, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .pairingStatus(value):
            try container.encode(Kind.pairingStatus, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .pairingCommitted(value):
            try container.encode(Kind.pairingCommitted, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .authenticationProof(value):
            try container.encode(Kind.authenticationProof, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .authenticationResult(result):
            try container.encode(Kind.authenticationResult, forKey: .type)
            try Self.encodeResult(result, into: &container)
        case .catalogRequest:
            try container.encode(Kind.catalogRequest, forKey: .type)
        case let .catalogSnapshot(revision, controls):
            try container.encode(Kind.catalogSnapshot, forKey: .type)
            try container.encode(revision, forKey: .revision)
            try container.encode(controls, forKey: .controls)
        case let .catalogChanged(revision):
            try container.encode(Kind.catalogChanged, forKey: .type)
            try container.encode(revision, forKey: .revision)
        case let .subscriptionUpdate(ids):
            try container.encode(Kind.subscriptionUpdate, forKey: .type)
            try container.encode(ids, forKey: .payload)
        case let .statusSnapshot(statuses):
            try container.encode(Kind.statusSnapshot, forKey: .type)
            try container.encode(statuses, forKey: .payload)
        case let .statusChanged(status):
            try container.encode(Kind.statusChanged, forKey: .type)
            try container.encode(status, forKey: .payload)
        case let .actionRequest(request):
            try container.encode(Kind.actionRequest, forKey: .type)
            try container.encode(request, forKey: .payload)
        case let .actionResult(result):
            try container.encode(Kind.actionResult, forKey: .type)
            try container.encode(result, forKey: .payload)
        case .soundMixerSnapshotRequest:
            try container.encode(Kind.soundMixerSnapshotRequest, forKey: .type)
        case let .soundMixerSnapshot(snapshot):
            try container.encode(Kind.soundMixerSnapshot, forKey: .type)
            try container.encode(snapshot, forKey: .payload)
        case let .soundMixerCommand(command):
            try container.encode(Kind.soundMixerCommand, forKey: .type)
            try container.encode(command, forKey: .payload)
        case let .systemMonitorSubscriptionUpdate(enabled):
            try container.encode(Kind.systemMonitorSubscriptionUpdate, forKey: .type)
            try container.encode(enabled, forKey: .payload)
        case let .systemMonitorSnapshot(snapshot):
            try container.encode(Kind.systemMonitorSnapshot, forKey: .type)
            try container.encode(snapshot, forKey: .payload)
        case let .soundMixerSubscriptionUpdate(enabled):
            try container.encode(Kind.soundMixerSubscriptionUpdate, forKey: .type)
            try container.encode(enabled, forKey: .payload)
        case let .brightnessSubscriptionUpdate(enabled):
            try container.encode(Kind.brightnessSubscriptionUpdate, forKey: .type)
            try container.encode(enabled, forKey: .payload)
        case let .brightnessSnapshot(snapshot):
            try container.encode(Kind.brightnessSnapshot, forKey: .type)
            try container.encode(snapshot, forKey: .payload)
        case let .brightnessCommand(command):
            try container.encode(Kind.brightnessCommand, forKey: .type)
            try container.encode(command, forKey: .payload)
        case let .menuBarSpacingSubscriptionUpdate(enabled):
            try container.encode(Kind.menuBarSpacingSubscriptionUpdate, forKey: .type)
            try container.encode(enabled, forKey: .payload)
        case let .menuBarSpacingSnapshot(snapshot):
            try container.encode(Kind.menuBarSpacingSnapshot, forKey: .type)
            try container.encode(snapshot, forKey: .payload)
        case let .menuBarSpacingCommand(command):
            try container.encode(Kind.menuBarSpacingCommand, forKey: .type)
            try container.encode(command, forKey: .payload)
        case let .homeAssistantSubscriptionUpdate(value):
            try container.encode(Kind.homeAssistantSubscriptionUpdate, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .homeAssistantSnapshot(value):
            try container.encode(Kind.homeAssistantSnapshot, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .homeAssistantCommand(value):
            try container.encode(Kind.homeAssistantCommand, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .homeAssistantCommandResult(value):
            try container.encode(Kind.homeAssistantCommandResult, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .trackpadEvents(events):
            try container.encode(Kind.trackpadEvents, forKey: .type)
            try container.encode(events, forKey: .payload)
        case let .trackpadStatusRequest(prompt):
            try container.encode(Kind.trackpadStatusRequest, forKey: .type)
            try container.encode(TrackpadStatusRequestPayload(prompt: prompt), forKey: .payload)
        case let .trackpadStatus(status):
            try container.encode(Kind.trackpadStatus, forKey: .type)
            try container.encode(status, forKey: .payload)
        case let .skywalkVoice(message):
            try container.encode(Kind.skywalkVoice, forKey: .type)
            try container.encode(message, forKey: .payload)
        case let .skywalkVoiceStatus(status):
            try container.encode(Kind.skywalkVoiceStatus, forKey: .type)
            try container.encode(status, forKey: .payload)
        case let .codexUsageRequest(request):
            try container.encode(Kind.codexUsageRequest, forKey: .type)
            try container.encode(request, forKey: .payload)
        case let .codexUsageResult(result):
            try container.encode(Kind.codexUsageResult, forKey: .type)
            try container.encode(result, forKey: .payload)
        case let .claudeUsageRequest(request):
            try container.encode(Kind.claudeUsageRequest, forKey: .type)
            try container.encode(request, forKey: .payload)
        case let .claudeUsageResult(result):
            try container.encode(Kind.claudeUsageResult, forKey: .type)
            try container.encode(result, forKey: .payload)
        case .aphroditeLibraryRequest:
            try container.encode(Kind.aphroditeLibraryRequest, forKey: .type)
        case let .aphroditeLibraryManifest(manifest):
            try container.encode(Kind.aphroditeLibraryManifest, forKey: .type)
            try container.encode(manifest, forKey: .payload)
        case let .aphroditeDocumentChunk(chunk):
            try container.encode(Kind.aphroditeDocumentChunk, forKey: .type)
            try container.encode(chunk, forKey: .payload)
        case let .aphroditeTransferComplete(transferID):
            try container.encode(Kind.aphroditeTransferComplete, forKey: .type)
            try container.encode(transferID, forKey: .payload)
        case let .screenshotsSubscriptionUpdate(enabled):
            try container.encode(Kind.screenshotsSubscriptionUpdate, forKey: .type)
            try container.encode(enabled, forKey: .payload)
        case let .screenshotsLibrary(library):
            try container.encode(Kind.screenshotsLibrary, forKey: .type)
            try container.encode(library, forKey: .payload)
        case let .screenshotThumbnailsRequest(request):
            try container.encode(Kind.screenshotThumbnailsRequest, forKey: .type)
            try container.encode(request, forKey: .payload)
        case let .screenshotThumbnailsResult(result):
            try container.encode(Kind.screenshotThumbnailsResult, forKey: .type)
            try container.encode(result, forKey: .payload)
        case let .screenshotImageRequest(request):
            try container.encode(Kind.screenshotImageRequest, forKey: .type)
            try container.encode(request, forKey: .payload)
        case let .screenshotImageManifest(manifest):
            try container.encode(Kind.screenshotImageManifest, forKey: .type)
            try container.encode(manifest, forKey: .payload)
        case let .screenshotImageChunk(chunk):
            try container.encode(Kind.screenshotImageChunk, forKey: .type)
            try container.encode(chunk, forKey: .payload)
        case let .screenshotDeleteRequest(request):
            try container.encode(Kind.screenshotDeleteRequest, forKey: .type)
            try container.encode(request, forKey: .payload)
        case let .screenshotDeleteResult(result):
            try container.encode(Kind.screenshotDeleteResult, forKey: .type)
            try container.encode(result, forKey: .payload)
        case let .screenshotRequestFailed(failure):
            try container.encode(Kind.screenshotRequestFailed, forKey: .type)
            try container.encode(failure, forKey: .payload)
        case let .ping(nonce):
            try container.encode(Kind.ping, forKey: .type)
            try container.encode(nonce, forKey: .payload)
        case let .pong(nonce):
            try container.encode(Kind.pong, forKey: .type)
            try container.encode(nonce, forKey: .payload)
        case .credentialRevoked:
            try container.encode(Kind.credentialRevoked, forKey: .type)
        case let .credentialRevocationProof(value):
            try container.encode(Kind.credentialRevocationProof, forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .sessionError(error):
            try container.encode(Kind.sessionError, forKey: .type)
            try container.encode(error, forKey: .payload)
        }
    }

    private static func encodeResult<Success: Encodable>(
        _ result: Result<Success, RemoteProtocolError>,
        into container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        switch result {
        case let .success(value):
            try container.encode(value, forKey: .success)
        case let .failure(error):
            try container.encode(error, forKey: .failure)
        }
    }
}
