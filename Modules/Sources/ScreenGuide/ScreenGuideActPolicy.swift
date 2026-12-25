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
            var warnings: [ScreenGuideActWarning] = facts.name.isEmpty ? [.unnamedField] : []
            // In one line, a line break can act like Return.
            if facts.role != "AXTextArea", text.contains(where: \.isNewline) { warnings.append(.risky) }
            if mixesScripts(text), !warnings.contains(.risky) { warnings.append(.risky) }
            // It cannot be shown next to Confirm.
            if case .replaceText = operation, facts.hasLongValue || facts.role == "AXTextArea" && facts.value?.isEmpty == false {
                warnings.append(.replacesText)
            }
            if case .insertText = operation, facts.selection?.isEmpty != true { warnings.append(.replacesText) }
            return .allow(warnings)
        case .focus:
            return .allow(facts.name.isEmpty ? [.unnamedField] : [])
        case .press, .choose, .submit:
            // Where the user asked for a deletion, "Clear" is one as well.
            let deletes = risks.contains(.delete) || mayDelete && ScreenGuideDeletion.isMeant(by: names(of: facts))
            if deletes, !deletionMayBeConfirmed(facts) { return .handOver(.deletes) }
            return .allow(
                (facts.isDefaultButton ? [.defaultButton] : []) + (deletes ? [.deletes] : []) + warnings(for: risks, on: [facts])
                    + (operation == .submit ? submitWarnings(for: facts, known: risks) : [])
                    + (facts.name.isEmpty && facts.subrole != "AXCloseButton" ? [.unnamed] : [])
            )
        case .reveal, .page:
            return .allow([])
        // These have no control. The pointer has `pointerVerdict`.
        case .openApp, .quitApp, .click, .draw:
            return .allow([.risky])
        }
    }

    /// Return sends a message in one app and searches in another.
    private static func submitWarnings(for facts: ScreenGuideElementFacts, known risks: Set<ScreenGuideRiskWords.Risk>) -> [ScreenGuideActWarning] {
        (facts.isSearchField || risks.contains(.send) ? [] : [.sends]) + (facts.opensOtherScheme ? [.risky] : [])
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
            names: names(of: facts) + (facts.isMenuItem ? facts.path.dropFirst() : []) + facts.openers, dialogTexts: facts.dialogTexts
        )
    }

    /// What the user is told before confirming, beside deletions. Opening the list of the Share button sends nothing, and neither
    /// does a wallpaper, though its command is in that list.
    static func warnings(for risks: Set<ScreenGuideRiskWords.Risk>, on controls: [ScreenGuideElementFacts]) -> [ScreenGuideActWarning] {
        var result: [ScreenGuideActWarning] = []
        if controls.contains(where: ScreenGuideSharing.setsWallpaper) { result.append(.changesWallpaper) }
        if risks.contains(.send), controls.contains(where: { Self.risks(of: $0).contains(.send) && !ScreenGuideSharing.sendsNothing($0) }),
           !(controls.contains(where: ScreenGuideSharing.opensList) && controls.allSatisfy { ScreenGuideSharing.isShare($0.labels) }) {
            result.append(.sends)
        }
        if risks.contains(.signOut) || risks.contains(.close) || controls.contains(where: { $0.subrole == "AXCloseButton" }) { result.append(.closes) }
        // Nobody knows what the menu it is in is for.
        if controls.contains(where: { $0.openers.contains("") }) { result.append(.risky) }
        // Another app takes over.
        if controls.contains(where: { $0.link?.scheme.map { !["http", "https"].contains($0.lowercased()) } == true }), !result.contains(.risky) { result.append(.risky) }
        return result
    }

    /// Menus of a web browser are never read, so the model could not go on.
    static func leavesMenu(_ facts: ScreenGuideElementFacts?, bundleID: String?) -> Bool {
        facts.map { ["AXPopUpButton", "AXMenuButton", "AXMenuBarItem"].contains($0.role) } == true && isBrowserOrUnknown(bundleID: bundleID)
    }

    /// What the control's words say it could do.
    static func risks(of facts: ScreenGuideElementFacts) -> Set<ScreenGuideRiskWords.Risk> {
        // "Mail" in the menu "Share" shares. The title in the menu bar only names a group.
        let submenus = facts.isMenuItem ? facts.path.dropFirst() : []
        let own = names(of: facts) + submenus + facts.openers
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
