import CoreGraphics

extension ScreenGuideFeature {
    public struct Resolution: Equatable, Sendable {
        var answer: String
        var highlight: CGRect?
        var windowFrame: CGRect?
        var actions: [ScreenGuideAction] = []
        var offersAct = false
        /// The app the offered run has to open first.
        var startApp: String?
        /// The run takes up the last one.
        var continues = false
        var memory: ScreenGuideMemoryFeature.State?
        var offersTeach = false
        var app: ScreenGuideAppFeature.State?
        var delegate: ScreenGuideDelegateDraft?
    }

    /// The question an answer belongs to, and what it was asked about.
    public struct Asked: Equatable, Sendable {
        var question: String
        var context: ScreenGuideContext
        var destinationID: String
    }
}
