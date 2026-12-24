import AppKit
import Testing
@testable import DesktopPet

@MainActor
struct DesktopPetGuideTests {
    private let savedFrameKey = "NSWindow Frame OnlySwitchDesktopPetWindow"
    private let target = CGRect(x: 300, y: 300, width: 152, height: 160)

    @Test func guidingLeavesThePetPanelAndItsSavedFrameAlone() {
        let controller = DesktopPetController(onActivate: {})
        let frame = controller.panel.frame
        let saved = UserDefaults.standard.string(forKey: savedFrameKey)

        controller.startGuide(at: target, animated: false)
        #expect(controller.guide?.panel.frame == target)
        #expect(controller.guide?.panel.ignoresMouseEvents == true)
        #expect(controller.anchorFrame == target)
        #expect(controller.panel.frame == frame)

        controller.endGuide(animated: false)
        #expect(controller.guide == nil)
        #expect(controller.panel.frame == frame)
        #expect(UserDefaults.standard.string(forKey: savedFrameKey) == saved)
    }

    @Test func aHiddenPetDoesNotGuide() {
        let controller = DesktopPetController(onActivate: {})
        controller.beginGuide(at: target)
        controller.letMouseThrough()
        #expect(controller.guide == nil)
    }

    @Test func theGuideMotionSettlesOnItsTarget() {
        var spring = DesktopPetSpring(position: .zero, target: CGPoint(x: 1200, y: 600), motion: .guide)
        for _ in 0..<600 { spring.step(by: 1.0 / 120.0) }
        #expect(spring.isSettled)
        #expect(spring.position == CGPoint(x: 1200, y: 600))
    }
}
