import Foundation

/// Which steps run without a confirmation when the user turned that on.
public extension ScreenGuideActPolicy {
    /// Only what would be confirmed without any warning. What is handed over or blocked never gets here. Opening and quitting
    /// apps runs in front of anything. A place without a name does not keep a pointer step from running.
    ///
    /// In a web browser every step is still confirmed: strangers write what a page shows, so they can try to steer the
    /// model, and the lists of risky words are incomplete, so nothing else would stop a harmful step that has a harmless
    /// name. The same goes for links elsewhere and for apps that cannot be identified. Loosening this is a security decision.
    static func runsUnattended(_ step: ScreenGuideStep, warnings: [ScreenGuideActWarning], bundleID: String?) -> Bool {
        if step.operation.isAppStep { return warnings.isEmpty }
        return warnings.allSatisfy { $0 == .unnamedPoint && step.operation.isPointer }
            && !isBrowserOrUnknown(bundleID: bundleID) && !isLink(step.facts) && !step.pointed.contains { $0.map(isLink) == true }
    }

    /// Also a link that does not tell where it leads.
    private static func isLink(_ facts: ScreenGuideElementFacts) -> Bool {
        facts.link != nil || facts.role == "AXLink" || facts.subrole == "AXTextLink"
    }
}

extension ScreenGuidePreferencesClient {
    /// Whether steps may run by themselves right now. With VoiceOver on, a step would be over before it has been heard.
    func runsStepsUnattended(isVoiceOverOn: () -> Bool) -> Bool {
        actsWithoutConfirming() && allowsAct() && !isVoiceOverOn()
    }
}
