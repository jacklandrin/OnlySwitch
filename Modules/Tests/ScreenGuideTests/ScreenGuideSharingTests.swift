import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Lists that open by themselves, and what in them needs a yes.
struct ScreenGuideSharingTests {
    private func verdict(_ facts: ScreenGuideElementFacts, _ operation: ScreenGuideOperation = .press) -> ScreenGuideActVerdict {
        ScreenGuideActPolicy.verdict(for: operation, on: facts, targetPID: 42)
    }
    private static func share(_ name: String = "Share", _ change: (inout ScreenGuideElementFacts) -> Void = { _ in }) -> ScreenGuideElementFacts {
        ActFixture.button(name) { $0.isInToolbar = true; change(&$0) }
    }
    private static func click(_ label: String) -> ScreenGuideStep {
        var step = ScreenGuideStep(
            generation: 1, elementID: 0, operation: .click(.init(x: 1, y: 1), count: 1), facts: ScreenGuideElementFacts(pid: 42, role: "", frame: .zero)
        )
        step.facts.labels = [label]
        return step
    }

    @Test(arguments: ["Share", "分享", "Share…", "Teilen", "共有", "Поделиться"])
    func theButtonInAToolbarOnlyOpensAList(name: String) {
        #expect(verdict(Self.share(name)) == .allow([]))
        #expect(verdict(Self.share(name) { $0.role = "AXMenuButton"; $0.identifier = "shareButton" }) == .allow([]))
        #expect(ScreenGuideActPolicy.pointerVerdict(for: Self.click(name), on: Self.share(name), targetPID: 42) == .allow([]))
    }

    @Test func anywhereElseItMayPostSomething() {
        #expect(verdict(ActFixture.button("Share")) == .allow([.sends]))
        #expect(verdict(Self.share { $0.dialogTexts = ["New post"] }) == .allow([.sends]))
        #expect(verdict(Self.share { $0.openers = ["More"] }) == .allow([.sends]))
        #expect(verdict(Self.share { $0.identifier = "sendButton" }) == .allow([.sends]))
        #expect(verdict(Self.share("Share with everyone")) == .allow([.sends]))
        #expect(verdict(Self.share("Send")) == .allow([.sends]))
        // What the model says it clicks still counts.
        #expect(ScreenGuideActPolicy.pointerVerdict(for: Self.click("Send"), on: Self.share(), targetPID: 42) == .allow([.sends]))
        #expect(ScreenGuideActPolicy.pointerVerdict(for: Self.click("Share"), on: nil, targetPID: 42) == .allow([.unnamedPoint, .sends]))
    }

    @Test(arguments: ["Mail", "Copy Link", "Messages", "小明"])
    func everythingInItsListSends(name: String) {
        #expect(verdict(ActFixture.button(name) { $0.openers = ["Share"] }) == .allow([.sends]))
        #expect(verdict(ActFixture.menuItem(name) { $0.path = []; $0.openers = ["分享"] }, .choose) == .allow([.sends]))
        #expect(verdict(ActFixture.menuItem(name) { $0.path = ["File", "Share"] }, .choose) == .allow([.sends]))
    }

    @Test(arguments: ["Set Wallpaper", "Set Desktop Picture", "设定墙纸", "设为壁纸", "設定桌面圖片", "Hintergrundbild festlegen", "Définir comme fond d’écran", "壁紙に設定", "배경화면 설정"])
    func aWallpaperIsConfirmedAndSendsNothing(name: String) {
        #expect(verdict(ActFixture.menuItem(name) { $0.path = ["File", "Share"] }, .choose) == .allow([.changesWallpaper]))
        #expect(verdict(ActFixture.button(name) { $0.openers = ["Share"] }) == .allow([.changesWallpaper]))
        #expect(verdict(ActFixture.button(name)) == .allow([.changesWallpaper]))
        #expect(verdict(ActFixture.button("Send " + name) { $0.openers = ["Share"] }).isSending)
    }

    @Test func whatIsInAMenuCountsAsItsOpener() {
        #expect(verdict(ActFixture.button("All") { $0.openers = ["Delete"] }) == .allow([.deletes]))
        #expect(verdict(ActFixture.button("All") { $0.openers = ["Empty Trash"] }) == .handOver(.deletes))
        #expect(verdict(ActFixture.button("Card") { $0.openers = ["Buy now"] }) == .block(.payment))
        #expect(verdict(ActFixture.button("Large") { $0.openers = ["Size"] }) == .allow([]))
        #expect(verdict(ActFixture.button("Mail") { $0.openers = [""] }) == .allow([.risky]))
    }

    @Test(arguments: ["AXPopUpButton", "AXMenuButton", "AXMenuBarItem"])
    func menusOpenExceptInABrowser(role: String) {
        let facts = ActFixture.button("Size") { $0.role = role }
        func decide(_ bundleID: String?) -> ScreenGuideStepDecision {
            ScreenGuideActStepValidator.decide(
                ScreenGuideModelStep(kind: .press(1)), in: ActFixture.observation([facts], bundleID: bundleID), generation: 1, targetPID: 42
            )
        }
        let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: facts)
        #expect(decide("com.apple.Notes") == .confirm(step, []))
        for bundleID in ["com.apple.Safari", nil] {
            #expect(decide(bundleID) == .handOver(step, .opensMenu))
            guard case .handOver(_, .opensMenu) = ScreenGuideActStepValidator.decide(
                Self.click("Size"), isRisky: false, pointed: [facts], targetPID: 42, bundleID: bundleID
            ) else { Issue.record("Not handed over"); return }
        }
    }

    @Test func seriousWarningsAreAlwaysConfirmed() {
        let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Go"))
        for warning in ScreenGuideActWarning.allCases where warning.isSerious {
            #expect(!ScreenGuideActPolicy.runsUnattended(step, warnings: [warning], bundleID: "com.apple.Notes"))
            #expect(!step.hasConfirmed([warning]))
            var confirmed = step
            confirmed.confirmed = [warning]
            #expect(confirmed.hasConfirmed([warning, .defaultButton]))
        }
        #expect(step.hasConfirmed([.defaultButton, .unnamedPoint, .mayRepeat, .unnamedField]))
    }
}

private extension ScreenGuideActVerdict {
    var isSending: Bool { if case let .allow(warnings) = self { warnings.contains(.sends) } else { false } }
}
