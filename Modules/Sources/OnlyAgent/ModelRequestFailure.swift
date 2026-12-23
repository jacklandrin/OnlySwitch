import Foundation

/// Why a model request failed, in terms a feature can explain. Carries no provider text.
public enum ModelRequestFailure: Error, Equatable, Sendable {
    case missingCredentials
    case imageUnsupported
    case timedOut
    case other
}
