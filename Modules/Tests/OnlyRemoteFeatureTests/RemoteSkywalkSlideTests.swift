import CoreGraphics
import Testing
@testable import OnlyRemoteFeature

struct RemoteSkywalkSlideTests {
    @Test(arguments: [
        (CGSize.zero, false), (CGSize(width: 90, height: 0), false), (CGSize(width: 60, height: 60), false),
        (CGSize(width: 91, height: 0), true), (CGSize(width: 0, height: -91), true), (CGSize(width: 70, height: 70), true),
    ])
    func onlyAFarFingerCancels(translation: CGSize, isAway: Bool) {
        #expect(RemoteSkywalkSlide.isAway(translation) == isAway)
    }
}
