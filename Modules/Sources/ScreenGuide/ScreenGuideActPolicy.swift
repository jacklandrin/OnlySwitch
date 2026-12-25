import Foundation

public struct ScreenGuideActEnvironment: Equatable, Sendable {
    public var targetPID: Int32
    public var frontPID: Int32?
    public var bundleID: String?
    public var ownBundleID: String?
    public var isTrusted: Bool
    public var isSecureInputOn: Bool

    public init(
        targetPID: Int32, frontPID: Int32?, bundleID: String?, ownBundleID: String?, isTrusted: Bool, isSecureInputOn: Bool
    ) {
        self.targetPID = targetPID; self.frontPID = frontPID; self.bundleID = bundleID
        self.ownBundleID = ownBundleID; self.isTrusted = isTrusted; self.isSecureInputOn = isSecureInputOn
    }
}

public enum ScreenGuideActVerdict: Equatable, Sendable {
    case allow([ScreenGuideActWarning])
    case handOver(ScreenGuideHandOver)
    case block(ScreenGuideActBlock)
}

/// Decides from live data only. Evaluated for the proposal and again right before acting.
/// The word lists cannot be complete; the confirmation of a step is the real safeguard. Only the user can give it up, and
/// only for the steps in `runsUnattended`.
public enum ScreenGuideActPolicy {
    public static func isDenied(bundleID: String?, own: String?) -> Bool {
        guard let id = bundleID?.lowercased(), !id.isEmpty else { return true }
        return id == own?.lowercased() || deniedPrefixes.contains { id == $0 || id.hasPrefix($0 + ".") }
            || deniedFamilies.contains { id.hasPrefix($0) }
    }

    public static func block(in environment: ScreenGuideActEnvironment) -> ScreenGuideActBlock? {
        if !environment.isTrusted { return .noAccess }
        if isDenied(bundleID: environment.bundleID, own: environment.ownBundleID) { return .deniedApp }
        // OnlySwitch's panel never activates it, so OnlySwitch in front means the user went there.
        if environment.targetPID <= 0 || environment.frontPID != environment.targetPID { return .leftApp }
        return environment.isSecureInputOn ? .secureInput : nil
    }

    public static func verdict(
        for operation: ScreenGuideOperation, on facts: ScreenGuideElementFacts, targetPID: Int32, mayDelete: Bool = false
    ) -> ScreenGuideActVerdict {
        if facts.pid != targetPID { return .block(.otherProcess) }
        if facts.isSecure { return .block(.password) }
        if operation.isScrolling { return .allow([]) }
        let risks = risks(of: facts)
        if risks.contains(.password) { return .block(.password) }
        if risks.contains(.payment) || operation == .press && isPrice(facts) { return .block(.payment) }
        if risks.contains(.permission) { return .block(.permission) }
        if facts.isDisabled { return .block(.disabled) }

        switch operation {
        case let .replaceText(text), let .insertText(text):
            // In one line, a line break can act like Return.
            if facts.role != "AXTextArea", text.contains(where: \.isNewline) { return .handOver(.risky) }
            if mixesScripts(text) { return .handOver(.risky) }
            // What cannot be shown next to Confirm must not be replaced.
            if case .replaceText = operation, facts.hasLongValue || facts.role == "AXTextArea" && facts.value?.isEmpty == false {
                return .handOver(.replacesText)
            }
            if case .insertText = operation, facts.selection?.isEmpty != true { return .handOver(.replacesText) }
            return .allow(facts.name.isEmpty ? [.unnamedField] : [])
        case .focus:
            return .allow(facts.name.isEmpty ? [.unnamedField] : [])
        case .press, .choose:
            // Without a name there is nothing to check or to confirm.
            if facts.name.isEmpty { return .handOver(facts.subrole == "AXCloseButton" ? .closes : .unnamed) }
            // Where the user asked for a deletion, "Clear" is one as well.
            let deletes = risks.contains(.delete) || mayDelete && ScreenGuideDeletion.isMeant(by: names(of: facts))
            if deletes, !mayDelete || !deletionMayBeConfirmed(facts) { return .handOver(.deletes) }
            if risks.contains(.send) { return .handOver(.sends) }
            if risks.contains(.signOut) { return .handOver(.signsOut) }
            if facts.subrole == "AXCloseButton" || risks.contains(.close) { return .handOver(.closes) }
            // Reaching for the confirmation would close the menu again.
            if ["AXPopUpButton", "AXMenuButton", "AXMenuBarItem"].contains(facts.role) { return .handOver(.opensMenu) }
            if let scheme = facts.link?.scheme?.lowercased(), !["http", "https"].contains(scheme) { return .handOver(.opensApp) }
            return .allow((facts.isDefaultButton ? [.defaultButton] : []) + (deletes ? [.deletes] : []))
        case .reveal, .page:
            return .allow([])
        // These have no control. The pointer has `pointerVerdict`.
        case .openApp, .quitApp, .click, .draw:
            return .handOver(.risky)
        }
    }

    /// The window's own buttons and the parts of a scroll bar. Without a name a model takes them for something else, and the user
    /// would be asked to press them. They are not listed; menus close windows and "scroll" scrolls.
    static func isWindowPart(_ facts: ScreenGuideElementFacts) -> Bool {
        facts.name.isEmpty && [
            "AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton",
            "AXIncrementArrow", "AXDecrementArrow", "AXIncrementPage", "AXDecrementPage",
        ].contains(facts.subrole)
    }

    static func deletionMayBeConfirmed(_ facts: ScreenGuideElementFacts) -> Bool {
        ScreenGuideDeletion.mayBeConfirmed(
            names: names(of: facts) + (facts.isMenuItem ? facts.path.dropFirst() : []), dialogTexts: facts.dialogTexts
        )
    }

    /// What the control's words say it could do.
    static func risks(of facts: ScreenGuideElementFacts) -> Set<ScreenGuideRiskWords.Risk> {
        // "Mail" in the menu "Share" shares. The title in the menu bar only names a group.
        let submenus = facts.isMenuItem ? facts.path.dropFirst() : []
        let own = names(of: facts) + submenus
        // "OK" means what the dialog says. Cancel does not.
        let texts = facts.isCancelButton ? own : own + facts.dialogTexts
        return Set(ScreenGuideRiskWords.Risk.allCases.filter { risk in texts.contains { risk.matches($0) } })
    }

    /// A field for a password or code that is not marked as secure, for example because the password is being shown.
    public static func namesPassword(_ facts: ScreenGuideElementFacts) -> Bool {
        names(of: facts).contains { ScreenGuideRiskWords.Risk.password.matches($0) }
    }

    static func names(of facts: ScreenGuideElementFacts) -> [String] {
        facts.labels + [facts.placeholder, ScreenGuideRiskWords.words(inIdentifier: facts.identifier)]
    }

    /// In stores, the button that buys often shows only the price.
    static func isPrice(_ facts: ScreenGuideElementFacts) -> Bool {
        facts.role == "AXButton" && facts.labels.contains { label in
            label.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol }
                && label.contains(where: \.isNumber) && label.count(where: \.isLetter) <= 3
        }
    }

    /// Latin and Cyrillic letters in one word look like another word, for example in an address.
    private static func mixesScripts(_ text: String) -> Bool {
        text.split { !$0.isLetter }.contains { word in
            word.unicodeScalars.contains { (0x0400...0x052F).contains($0.value) }
                && word.unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic }
        }
    }

    /// An identifier, or anything below it.
    private static let deniedPrefixes: [String] = [
        // Terminals
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp", "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty",
        "com.github.wez.wezterm", "com.mitchellh.ghostty", "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio",
        // Editors with a terminal, and agents that run commands
        "com.apple.dt", "com.microsoft.vscode", "com.vscodium", "com.exafunction.windsurf", "com.google.antigravity",
        "com.jetbrains", "com.google.android.studio", "com.panic.nova", "org.gnu.emacs", "org.vim.macvim",
        "com.openai.codex", "com.openai.chat", "com.anthropic.claudefordesktop", "ai.opencode.desktop", "com.stablyai.orca",
        // Scripts and automation
        "com.apple.scripteditor2", "com.apple.automator", "com.apple.shortcuts", "com.runningwithcrayons.alfred",
        "com.raycast.macos", "org.hammerspoon.hammerspoon", "com.stairways.keyboardmaestro", "org.pqrs",
        // Settings, passwords and security
        "com.apple.systempreferences", "com.apple.systemsettings", "com.apple.keychainaccess", "com.apple.passwords",
        "com.1password", "com.agilebits", "com.bitwarden", "com.lastpass", "com.dashlane", "org.keepassxc", "in.sinew",
        "com.apple.securityagent", "com.apple.coreservices.uiagent", "com.apple.usernotificationcenter",
        "com.apple.loginwindow", "com.apple.installer", "com.apple.diskutility", "com.apple.migrateassistant",
        "com.apple.bootcampassistant", "com.apple.activitymonitor", "com.apple.controlcenter", "com.apple.systemuiserver",
        "jacklandrin.onlyswitch",
    ]
    /// Identifiers that go on without a dot.
    private static let deniedFamilies = ["dev.zed.zed", "com.todesktop.", "com.microsoft.vscode", "com.agilebits.onepassword"]
}
