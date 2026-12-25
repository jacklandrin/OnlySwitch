/// Whether a step needs a picture, or the list of controls tells the model enough. In doubt it is sent.
enum ScreenGuideActPicture {
    private static let enoughControls = 3

    /// `records` are already settled.
    static func isNeeded(
        for observation: ScreenGuideObservation, records: [ScreenGuideActRecord], unchanged: Int, wanted: Bool
    ) -> Bool {
        guard observation.hasApp else { return false }
        if wanted || observation.isPartial || observation.hasWebArea || unchanged != 0
            || ScreenGuideActPolicy.isBrowserOrUnknown(bundleID: observation.bundleID) { return true }
        let attempted = records.last { ![.leftToUser, .notDone].contains($0.outcome) }
        // What a pointer did shows only in a picture.
        if let outcome = attempted?.outcome, [.unconfirmed, .failed, .clicked, .drawn, .notCanvas, .notMoved].contains(outcome) { return true }
        let usable = observation.elements.map(\.facts).filter(isUsable)
        let named = usable.count { !$0.name.isEmpty }
        return named < enoughControls || named * 2 < usable.count
    }

    /// The window may be about a password, a payment or a permission. Giving up is right there, so nobody asks twice.
    static func isSensitive(_ observation: ScreenGuideObservation) -> Bool {
        observation.elements.map(\.facts).contains { facts in
            !facts.isMenuItem && (facts.isSecure || ScreenGuideActPolicy.isPrice(facts)
                || !ScreenGuideActPolicy.risks(of: facts).isDisjoint(with: [.password, .payment, .permission]))
        }
    }

    /// A control of the window that a step could use.
    private static func isUsable(_ facts: ScreenGuideElementFacts) -> Bool {
        facts.isEnabled && !facts.isMenuItem && facts.role != "AXStaticText"
            && (facts.canPress || facts.isText && facts.isValueSettable
                || !facts.actions.isDisjoint(with: ["AXScrollUpByPage", "AXScrollDownByPage"]))
    }
}
