/// The model, and the place it sends to, that a continuous conversation was started with. Nothing it hears goes anywhere else.
struct ScreenGuideSessionTarget: Equatable, Sendable {
    let choice: ScreenGuideModelChoice
    let destinationID: String

    /// The providers continuous conversation works with.
    static func supports(_ provider: String) -> Bool { provider == "codex" || provider == "ollama" }

    func accepts(_ current: ScreenGuideModelChoice?, _ id: String?, consent: Bool) -> Bool {
        Self.supports(choice.provider) && current == choice && id == destinationID && consent
    }

    /// Whether it still holds, read from the settings as they are now.
    func isCurrent(_ model: ScreenGuideModelClient, _ preferences: ScreenGuidePreferencesClient) -> Bool {
        accepts(model.selected(), model.destinationOf(choice)?.id, consent: preferences.hasConsent(destinationID))
    }
}

/// Why a continuous conversation did not start, or has ended by itself.
public enum ScreenGuideOpenNotice: Equatable, Sendable, CaseIterable {
    case modelUnsupported, actModelUnsupported, modelChanged

    public var messageKey: String {
        switch self {
        case .modelUnsupported: "Screen Guide Open Notice Model"
        case .actModelUnsupported: "Screen Guide Open Notice Act Model"
        case .modelChanged: "Screen Guide Open Notice Changed"
        }
    }
}
