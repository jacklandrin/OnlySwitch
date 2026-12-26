import Extensions
import SwiftUI

public enum ModelKeyCheck: Equatable, Sendable {
    case running, passed
    case failed(ModelRequestFailure)
    /// The keychain did not take it.
    case notSaved

    /// Nil when there is nothing to explain.
    var messageKey: String? {
        switch self {
        case .running, .passed: nil
        case .notSaved: "The API key could not be saved in the keychain."
        case .failed(.missingCredentials): "The service did not accept this API key. Check the key, and the address if there is one."
        case .failed(.usageLimitReached): "The API key works, but its account has no credit or quota left."
        case .failed(.rateLimited): "Screen Guide Error Busy"
        case .failed(.timedOut): "Screen Guide Error Timeout"
        case .failed(.imageUnsupported), .failed(.other): "The service could not be reached or gave an unexpected answer. Check the address and your connection."
        }
    }

    static let texts = [Self.notSaved, .failed(.missingCredentials), .failed(.usageLimitReached), .failed(.other)].compactMap(\.messageKey)
}

extension String {
    /// Copied keys and addresses often come with a line break.
    var pasted: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct ModelKeyCheckMark: View {
    let check: ModelKeyCheck?

    var body: some View {
        switch check {
        case nil: EmptyView()
        case .running: ProgressView().controlSize(.small)
        case .passed: Text("✅")
        case .failed, .notSaved: Text("❌")
        }
    }
}

struct ModelKeyCheckMessage: View {
    let check: ModelKeyCheck?

    var body: some View {
        if let key = check?.messageKey {
            Text(key.localized()).font(.footnote).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }
}
