import CoreGraphics

/// Geometry of the black strip that hides the notch. Pure so it can be unit tested.
enum NotchCoverLayout {
    static func coverFrame(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        visibleFrameMaxY: CGFloat,
        fallbackHeight: CGFloat,
        allowsNotchlessScreens: Bool
    ) -> CGRect? {
        let height: CGFloat
        if safeAreaTop > 0 {
            height = safeAreaTop
        } else if allowsNotchlessScreens {
            let menuBarHeight = screenFrame.maxY - visibleFrameMaxY
            height = menuBarHeight > 0 ? menuBarHeight : fallbackHeight
        } else {
            return nil
        }
        return CGRect(x: screenFrame.minX, y: screenFrame.maxY - height, width: screenFrame.width, height: height)
    }
}
