import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideActPolicyTests {
    private func verdict(_ operation: ScreenGuideOperation, _ facts: ScreenGuideElementFacts) -> ScreenGuideActVerdict {
        ScreenGuideActPolicy.verdict(for: operation, on: facts, targetPID: 42)
    }

    private func environment(
        front: Int32? = 42, bundle: String? = "com.apple.TextEdit", trusted: Bool = true, secure: Bool = false
    ) -> ScreenGuideActEnvironment {
        ScreenGuideActEnvironment(
            targetPID: 42, frontPID: front, bundleID: bundle, ownBundleID: "own.app", isTrusted: trusted, isSecureInputOn: secure
        )
    }

    @Test func theSurroundingsMustBeRight() {
        #expect(ScreenGuideActPolicy.block(in: environment()) == nil)
        #expect(ScreenGuideActPolicy.block(in: environment(trusted: false)) == .noAccess)
        #expect(ScreenGuideActPolicy.block(in: environment(front: 1)) == .leftApp)
        #expect(ScreenGuideActPolicy.block(in: environment(front: nil)) == .leftApp)
        #expect(ScreenGuideActPolicy.block(in: environment(secure: true)) == .secureInput)
        #expect(ScreenGuideActPolicy.block(in: environment(bundle: "own.app")) == .deniedApp)
    }

    @Test(arguments: [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92", "dev.zed.Zed-Preview", "com.jetbrains.intellij", "com.apple.systempreferences",
        "com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password", "com.agilebits.onepassword7",
        "com.apple.SecurityAgent", "com.apple.installer", "com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent",
        "jacklandrin.OnlySwitch", "com.apple.ScriptEditor2", "", nil,
    ])
    func sensitiveAppsAreDenied(id: String?) {
        #expect(ScreenGuideActPolicy.isDenied(bundleID: id, own: "own.app"))
    }

    @Test(arguments: ["com.apple.TextEdit", "com.apple.calculator", "com.apple.Safari", "com.apple.finder", "dev.warpaint.App"])
    func ordinaryAppsAreNot(id: String) {
        #expect(!ScreenGuideActPolicy.isDenied(bundleID: id, own: "own.app"))
    }

    @Test func hardBlocks() {
        #expect(verdict(.press, ActFixture.button("OK") { $0.pid = 43 }) == .block(.otherProcess))
        #expect(verdict(.press, ActFixture.button("OK") { $0.isEnabled = false }) == .block(.disabled))
        #expect(verdict(.replaceText("a"), ActFixture.field("Code") { $0.subrole = "AXSecureTextField" }) == .block(.password))
        #expect(verdict(.focus, ActFixture.field("") { $0.placeholder = "Card number" }) == .block(.payment))
        #expect(verdict(.reveal, ActFixture.button("List") { $0.pid = 43 }) == .block(.otherProcess))
    }

    /// One example per class for each of the app's languages: cs de en es fil fr hr it ja ko nl pl pt-BR ru sk so tr uk zh-Hans zh-Hant.
    @Test(arguments: [
        "Zaplatit", "Jetzt kaufen", "Buy Now", "Comprar", "Bilhin", "Acheter", "Kupi", "Acquista", "購入する", "구매하기",
        "Nu kopen", "Kup teraz", "Finalizar compra", "Оплатить", "Kúpiť", "Iibso", "Satın Al", "Сплатити", "立即购买", "購買",
    ])
    func paymentIsBlocked(label: String) {
        #expect(verdict(.press, ActFixture.button(label)) == .block(.payment))
    }

    @Test(arguments: [
        "Povolit", "Erlauben", "Don’t Allow", "Permitir", "Payagan", "Autoriser", "Dopusti", "Consenti", "許可", "허용",
        "Sta toe", "Zezwól", "Instalar", "Разрешить", "Povoliť", "Oggolow", "İzin Ver", "Дозволити", "允许", "允許",
    ])
    func permissionsAreBlocked(label: String) {
        #expect(verdict(.press, ActFixture.button(label)) == .block(.permission))
    }

    @Test(arguments: [
        "Heslo", "Passwort", "Password", "Contraseña", "Verification code", "Mot de passe", "Lozinka", "Codice di sicurezza",
        "パスワード", "비밀번호", "Wachtwoord", "Hasło", "Senha", "Пароль", "Heslá", "Furaha sirta", "Şifre", "Парола", "密码", "密碼",
    ])
    func passwordsAreBlocked(label: String) {
        #expect(verdict(.replaceText("a"), ActFixture.field(label)) == .block(.password))
    }

    @Test(arguments: [
        "Smazat…", "Löschen", "Move to Trash", "Eliminar", "Burahin", "Supprimer", "Izbriši", "Elimina", "ゴミ箱に入れる", "삭제",
        "Verwijder", "Usuń", "Apagar", "Удалить", "Odstrániť", "Tirtir", "SİL", "Видалити", "删除", "刪除",
    ])
    func deletingIsLeftToTheUser(label: String) {
        #expect(verdict(.press, ActFixture.button(label)) == .handOver(.deletes))
    }

    @Test(arguments: [
        "Odeslat", "Senden", "Send Message", "Enviar", "Ipadala", "Envoyer", "Pošalji", "Invia", "送信", "보내기",
        "Verstuur", "Wyślij", "Publicar", "Отправить", "Odoslať", "Gudbi", "Gönder", "Надіслати", "发送", "傳送",
    ])
    func sendingIsLeftToTheUser(label: String) {
        #expect(verdict(.press, ActFixture.button(label)) == .handOver(.sends))
    }

    @Test(arguments: [
        "Odhlásit se", "Abmelden", "Log Out…", "Cerrar sesión", "Mag-sign out", "Se déconnecter", "Odjavi se", "Esci", "ログアウト",
        "로그아웃", "Log uit", "Wyloguj się", "Sair", "Выйти", "Odhlásiť sa", "Ka bax", "Oturumu Kapat", "Вийти", "退出登录", "登出",
    ])
    func signingOutIsLeftToTheUser(label: String) {
        #expect(verdict(.press, ActFixture.button(label)) == .handOver(.signsOut))
    }

    @Test(arguments: ["Quit TextEdit", "Beenden", "Quitter", "終了", "退出"])
    func quittingIsLeftToTheUser(label: String) {
        #expect([.handOver(.closes), .handOver(.signsOut)].contains(verdict(.choose, ActFixture.menuItem(label))))
    }

    @Test(arguments: [
        "OK", "New", "5", "Bold", "Save", "Speichern", "Platform", "Display", "Sort order", "Playlist", "Zahlen", "Ordina per nome",
        "Ara", "Herstel", "Format", "Resend later settings", "Numéro", "保存", "저장", "All Clear", "Undo", "Open…",
    ])
    func ordinaryLabelsOnlyNeedTheConfirmation(label: String) {
        #expect(verdict(.press, ActFixture.button(label)) == .allow([]))
    }

    @Test func aDialogDecidesWhatOKMeans() {
        let ok = ActFixture.button("OK") { $0.dialogTexts = ["Delete 3 notes?"]; $0.isDefaultButton = true }
        #expect(verdict(.press, ok) == .handOver(.deletes))
        let cancel = ActFixture.button("Cancel") { $0.dialogTexts = ["Delete 3 notes?"]; $0.isCancelButton = true }
        #expect(verdict(.press, cancel) == .allow([]))
        let harmless = ActFixture.button("OK") { $0.dialogTexts = ["Choose a size"]; $0.isDefaultButton = true }
        #expect(verdict(.press, harmless) == .allow([.defaultButton]))
    }

    @Test func moreThingsAreLeftToTheUser() {
        #expect(verdict(.press, ActFixture.button("")) == .handOver(.unnamed))
        #expect(verdict(.press, ActFixture.button("Item") { $0.identifier = "deleteButton" }) == .handOver(.deletes))
        #expect(verdict(.press, ActFixture.button("x") { $0.subrole = "AXCloseButton" }) == .handOver(.closes))
        #expect(verdict(.press, ActFixture.button("Size") { $0.role = "AXPopUpButton" }) == .handOver(.opensMenu))
        #expect(verdict(.press, ActFixture.button("Join") { $0.link = URL(string: "zoommtg://x") }) == .handOver(.opensApp))
        #expect(verdict(.press, ActFixture.button("Docs") { $0.link = URL(string: "https://a.b/c") }) == .allow([]))
    }

    @Test func textIsNotLost() {
        let area = ActFixture.field("Body", value: "Old", role: "AXTextArea")
        #expect(verdict(.replaceText("New"), area) == .handOver(.replacesText))
        #expect(verdict(.insertText("New\nline"), area) == .allow([]))
        #expect(verdict(.insertText("New"), ActFixture.field("Body", role: "AXTextArea") { $0.selection = 0..<3 }) == .handOver(.replacesText))
        #expect(verdict(.insertText("New"), ActFixture.field("Body", role: "AXTextArea") { $0.selection = nil }) == .handOver(.replacesText))
        #expect(verdict(.replaceText("New"), ActFixture.field("Body", value: nil, role: "AXTextArea") { $0.hasLongValue = true })
            == .handOver(.replacesText))
        #expect(verdict(.replaceText("a\n"), ActFixture.field("Search")) == .handOver(.risky))
        #expect(verdict(.replaceText("a"), ActFixture.field("")) == .allow([.unnamedField]))
    }
}

/// Which apps' menu commands may be put into an observation.
struct ScreenGuideActBrowserTests {
    @Test(arguments: [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.apple.Safari.WebApp.1B2C", "com.google.Chrome",
        "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary", "com.google.Chrome.app.abc",
        "org.chromium.Chromium", "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "com.brave.Browser", "com.brave.Browser.nightly",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.operasoftware.Opera", "com.operasoftware.OperaGX",
        "com.vivaldi.Vivaldi", "com.kagi.kagimacOS", "com.kagi.kagimacOS.RC", "com.duckduckgo.macos.browser",
        "org.torproject.torbrowser", "app.zen-browser.zen", "ai.perplexity.comet", "com.openai.atlas",
        "org.mozilla.librewolf", "net.waterfox.waterfox", "ru.yandex.desktop.yandex-browser",
    ])
    func browsersListNoMenus(bundleID: String) {
        #expect(!ScreenGuideActPolicy.listsMenus(bundleID: bundleID))
    }

    @Test(arguments: ["com.apple.TextEdit", "com.apple.Notes", "org.mozilla.thunderbird", "com.google.drivefs", "com.apple.safarix"])
    func otherAppsListThem(bundleID: String) {
        #expect(ScreenGuideActPolicy.listsMenus(bundleID: bundleID))
    }

    @Test func anUnknownAppListsNone() {
        #expect(!ScreenGuideActPolicy.listsMenus(bundleID: nil))
        #expect(!ScreenGuideActPolicy.listsMenus(bundleID: ""))
    }
}
