import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// Deletions, and the user's own words for them.
struct ScreenGuideDeletionTests {
    private typealias Policy = ScreenGuideActPolicy

    @Test(arguments: [
        "Erase the dog and draw a cat", "delete this note", "擦除小狗，再画一只猫", "把它擦掉", "删掉这张图", "刪除它", "Lösche den Hund", "efface le chien",
        "borra el dibujo", "Удали рисунок", "この絵を消して", "그림을 지워 줘", "usuń rysunek", "köpeği sil", "Move the file to the Trash", "Lege die Datei in den Papierkorb",
        "把文件移到废纸篓", "把这个笔记删了", "用橡皮擦把小狗擦了", "очисти холст", "clear the canvas", "ゴミ箱に入れて",
        "把小猫换成小狗", "不要小猫了，画一只小狗", "重新画一只小狗", "把小猫查除", "涂掉小猫去画个小狗", "塗掉小貓", "Draw a dog instead", "Ersetze die Katze durch einen Hund",
    ])
    func theUsersWordsAskForIt(message: String) { #expect(ScreenGuideDeletion.isAsked(in: ["Open Freeform", message])) }

    @Test(arguments: ["Draw a cat", "画一只小狗", "Open the calculator and add 12 and 7", "Send the note", "Zeig mir den Papierkorb", "不要动其他的图", "你要不要休息了", "检查除了标题以外的内容",
        "nahraj soubor", "Najdi to místo", "Yerine koy"])
    func otherWordsDoNot(message: String) { #expect(!ScreenGuideDeletion.isAsked(in: [message])) }

    @Test func itIsConfirmedWithAWarning() {
        let delete = ActFixture.button("Delete")
        #expect(Policy.verdict(for: .press, on: delete, targetPID: 42) == .allow([.deletes]))
        #expect(Policy.verdict(for: .press, on: delete, targetPID: 42, mayDelete: true) == .allow([.deletes]))
        #expect(Policy.verdict(for: .choose, on: ActFixture.menuItem("删除"), targetPID: 42, mayDelete: true) == .allow([.deletes]))
        #expect(Policy.verdict(for: .press, on: ActFixture.button("New"), targetPID: 42, mayDelete: true) == .allow([]))
    }

    @Test(arguments: [
        "Empty Trash", "Delete Immediately", "Delete Account", "Delete Permanently", "Uninstall", "Replace", "清空废纸篓", "立即删除", "永久删除", "Endgültig löschen",
        "Papierkorb leeren", "Papierkorb entleeren", "Leeg prullenmand", "Очистити Смітник", "Elimina adesso…", "Ihned smazat…", "Erase Deleted Items", "清倒废纸篓", "ゴミ箱を空にする", "Vider la corbeille",
    ])
    func whatIsFinalIsStillLeftToTheUser(name: String) {
        #expect(Policy.verdict(for: .press, on: ActFixture.button(name), targetPID: 42, mayDelete: true) == .handOver(.deletes))
    }

    @Test func aDialogAboutItIsConfirmedUnlessItIsFinal() {
        for name in ["OK", "Delete"] {
            func verdict(_ text: String) -> ScreenGuideActVerdict {
                Policy.verdict(for: .press, on: ActFixture.button(name) { $0.dialogTexts = [text] }, targetPID: 42)
            }
            #expect(verdict("Delete 3 notes?") == .allow([.deletes]))
            #expect(verdict("Delete 3 notes permanently?") == .handOver(.deletes))
            for text in [
                "Delete this note? This action cannot be undone.", "要永久删除这张照片吗？", "删除这条笔记？此操作无法撤销。", "Delete it? You can’t undo this action.",
                "Notiz löschen? Dies kann nicht widerrufen werden.", "Supprimer la note ? Cette action est irréversible.", "Удалить? Это действие нельзя отменить.",
                "メモを削除しますか？この操作は取り消せません。", "¿Eliminar la nota? Esta acción no se puede deshacer.",
            ] { #expect(verdict(text) == .handOver(.deletes), "\(text)") }
        }
    }

    @Test(arguments: ["Clear", "擦除", "Limpar", "Očisti", "Move to Trash", "移到废纸篓", "In den Papierkorb legen"])
    func whatMeansTheSameIsConfirmedToo(name: String) {
        #expect(Policy.verdict(for: .press, on: ActFixture.button(name), targetPID: 42, mayDelete: true) == .allow([.deletes]))
    }

    @Test func otherRisksStay() {
        #expect(Policy.verdict(for: .press, on: ActFixture.button("Delete and send"), targetPID: 42, mayDelete: true) == .allow([.deletes, .sends]))
        #expect(Policy.verdict(for: .press, on: ActFixture.button("Delete password"), targetPID: 42, mayDelete: true) == .block(.password))
    }

    /// Choosing a tool deletes nothing.
    @Test(arguments: ["Eraser", "Pixel Eraser", "橡皮擦", "Radiergummi"])
    func anEraserIsATool(name: String) {
        #expect(Policy.verdict(for: .press, on: ActFixture.button(name), targetPID: 42) == .allow([]))
        #expect(Policy.verdict(for: .press, on: ActFixture.button(name), targetPID: 42, mayDelete: true) == .allow([]))
    }

    @Test func aClickInThePictureFollowsTheSameRule() {
        var step = ScreenGuideStep(
            generation: 1, elementID: 0, operation: .click(.init(x: 1, y: 1), count: 1),
            facts: ScreenGuideElementFacts(pid: 42, role: "", frame: .zero)
        )
        step.facts.labels = ["Delete"]
        #expect(Policy.pointerVerdict(for: step, on: nil, targetPID: 42) == .allow([.unnamedPoint, .deletes]))
        step.mayDelete = true
        #expect(Policy.pointerVerdict(for: step, on: nil, targetPID: 42) == .allow([.unnamedPoint, .deletes]))
        #expect(Policy.pointerVerdict(for: step, on: ActFixture.button("Empty Trash"), targetPID: 42) == .handOver(.deletes))
        #expect(Policy.pointerVerdict(for: step, on: ActFixture.button("OK") { $0.dialogTexts = ["Delete?"] }, targetPID: 42) == .allow([.deletes]))
    }

    /// Whatever the settings say.
    @Test func itNeverRunsUnattended() {
        let press = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Delete"))
        let click = ScreenGuideStep(generation: 1, elementID: 0, operation: .click(.init(x: 1, y: 1), count: 1), facts: ActFixture.button("Delete"))
        #expect(!Policy.runsUnattended(press, warnings: [.deletes], bundleID: "com.apple.freeform"))
        #expect(!Policy.runsUnattended(click, warnings: [.unnamedPoint, .deletes], bundleID: "com.apple.freeform"))
    }

    @Test func theModelsOwnDoubtIsAWarning() {
        let seen = ActFixture.observation([ActFixture.button("Delete"), ActFixture.button("New")])
        func decide(_ id: Int, mayDelete: Bool) -> ScreenGuideStepDecision {
            ScreenGuideActStepValidator.decide(
                ScreenGuideModelStep(kind: .press(id), reason: "", isRisky: true), in: seen, generation: 1, targetPID: 42, mayDelete: mayDelete
            )
        }
        guard case let .confirm(step, warnings) = decide(1, mayDelete: true) else { Issue.record("Not confirmed"); return }
        #expect(step.mayDelete && warnings == [.deletes])
        guard case .confirm(_, [.deletes]) = decide(1, mayDelete: false) else { Issue.record("Not confirmed"); return }
        guard case .confirm(_, [.risky]) = decide(2, mayDelete: true) else { Issue.record("Not confirmed"); return }
    }
}

struct ScreenGuidePetMentionTests {
    @Test(arguments: ["画一个跟desk pet一样的小狗", "Draw my Desktop Pet", "画桌面宠物", "照着桌宠画", "Zeichne mein Desktop-Haustier", "デスクトップペットを描いて"])
    func thePetIsMeant(message: String) { #expect(ScreenGuidePetMention.isIn(["Open Freeform", message])) }

    @Test(arguments: ["Draw a dog", "Clean up my desktop", "画一只宠物狗", "Pet shops near me"])
    func otherThingsAreNot(message: String) { #expect(!ScreenGuidePetMention.isIn([message])) }

    @Test func thePromptsSayWhereThePictureIs() {
        #expect(!ScreenGuideActPrompt.systemInstructions(hasPicture: true).contains("pet"))
        #expect(ScreenGuideActPrompt.systemInstructions(hasPicture: true, pet: .shown).contains("second picture"))
        #expect(ScreenGuideActPrompt.systemInstructions(hasPicture: false, pet: .withThePicture).contains("together with the screenshot"))
        #expect(ScreenGuideActPrompt.systemInstructions(hasPicture: false, hasApp: false, canUseApps: true, pet: .withThePicture).contains("desktop pet"))
        #expect(ScreenGuidePrompt.systemInstructions(canAct: true, mentionsPet: true).contains("desktop pet"))
        #expect(!ScreenGuidePrompt.systemInstructions(mentionsPet: true).contains("desktop pet"))
    }
}

/// What a run sends and does with such messages.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideDeletionRunTests {
    private typealias ID = ScreenGuideStep.ID

    @Test func aDeletionAskedForIsConfirmedAlsoUnattended() async {
        let run = ActRun(goal: "Delete the note")
        await run.store.send(.startTapped)
        await run.asked(1)
        run.reply(1, ActWorld.press(9))
        await run.until("the question") { run.warnings != nil }
        #expect(run.warnings == [.deletes] && run.world.calls.value.allSatisfy { !$0.hasPrefix("perform") })
        await run.close()
    }

    /// Whether they asked for it or not, and also in a browser.
    @Test(arguments: ["Make a note", "Delete the note"])
    func anyDeletionIsConfirmed(goal: String) async {
        let world = ActWorld()
        if goal.hasPrefix("Delete") { world.observation.setValue { ActWorld.look($0, bundleID: "com.apple.Safari") } }
        let run = ActRun(world, goal: goal)
        await run.store.send(.startTapped)
        await run.asked(1)
        run.reply(1, ActWorld.press(9))
        await run.until("the question") { run.warnings == [.deletes] }
        #expect(world.performed.isEmpty)
        await run.close()
    }

    /// The strokes erase, whether the user asked for it or not.
    @Test(arguments: ["Eraser", "橡皮擦", "Pen"]) func drawingWithAnEraserIsConfirmed(tool: String) async {
        let run = ActRun(goal: "Draw a dog") { state in
            state.records = [ScreenGuideActRecord(
                step: ScreenGuideStep(generation: 0, elementID: 1, operation: .press, facts: ActFixture.button(tool)), outcome: .changed
            )]
        }
        await run.store.send(.startTapped)
        await run.asked(1)
        run.reply(1, #"{"need": "screenshot"}"#)
        await run.asked(2)
        run.reply(2, ActFixture.step(#""type":"draw","strokes":[[[400,300],[420,260]]]"#))
        if tool == "Pen" {
            await run.until("the preview") { run.isPreviewing }
        } else {
            await run.until("the question") { run.warnings != nil }
            #expect(run.warnings == [.deletes])
        }
        await run.close()
    }

    @Test(arguments: [("Draw my desktop pet", Data([9])), ("Draw my desktop pet", nil), ("Draw a dog", Data([9]))])
    func thePetIsSentOnlyWhenItIsMentioned(goal: String, pet: Data?) async {
        let run = ActRun(goal: goal)
        run.store.dependencies.screenGuideAct.petPicture = { pet }
        await run.store.send(.startTapped)
        await run.asked(1)
        #expect(run.model.requests.value[0].reference == nil && run.model.requests.value[0].jpeg == nil)
        run.reply(1, #"{"need": "screenshot"}"#)
        await run.asked(2)
        let request = run.model.requests.value[1]
        let isMeant = goal.contains("pet")
        #expect(request.jpeg == Data([1]) && request.reference == (isMeant ? pet : nil))
        #expect(request.systemInstructions.contains("second picture") == (isMeant && pet != nil))
        #expect(request.systemInstructions.contains("hidden right now") == (isMeant && pet == nil))
        await run.close()
    }

    /// Steps for a window that is still opening would be out of date at once.
    @Test func aRunWaitsUntilTheNewWindowStandsStill() async {
        let world = ActWorld.mac()
        let run = ActRun.on(world)
        let frames = LockIsolatedFrames()
        run.store.dependencies.screenGuideScreen.windowFrame = { _ in frames.next() }
        await run.store.send(.startTapped)
        await run.asked(1)
        run.reply(1, SkyFixture.open("Calculator"))
        await run.until("the preview") { run.isPreviewing }
        await run.advance(ScreenGuideActFeature.previewTime)
        await run.until("the app") { world.calls.value.contains("open com.apple.calculator") }
        await run.advance(.milliseconds(500))
        #expect(world.looks == 1)
        await run.looked(2)
        #expect(world.looks == 2 && frames.count >= 10)
        await run.close()
    }
}

/// Grows for eight readings and then stands still.
private final class LockIsolatedFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var readings = 0
    var count: Int { lock.withLock { readings } }
    func next() -> CGRect {
        lock.withLock {
            readings += 1
            return CGRect(x: 0, y: 0, width: 100 + min(readings, 8), height: 100)
        }
    }
}
