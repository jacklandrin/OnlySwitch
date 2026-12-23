import Foundation

/// Decides whether a lesson may look at what is in front, and when to ask the user to be careful.
/// A lesson never acts, so it may go where a run may not, such as System Settings.
public enum ScreenGuideTeachPolicy {
    /// Nil when a picture may be taken.
    public static func pause(in surroundings: ScreenGuideTeachSurroundings) -> ScreenGuideTeachPause? {
        if surroundings.isSecureInputOn || surroundings.isSecretFocused { return .secret }
        guard let context = surroundings.context else { return .ownApp }
        if isDenied(bundleID: surroundings.bundleID) { return .deniedApp }
        return context.windowID == nil ? .noWindow : nil
    }

    /// Apps that show secrets, and system dialogs that ask for them. An app that cannot be identified counts as one.
    public static func isDenied(bundleID: String?) -> Bool {
        guard let id = bundleID?.lowercased(), !id.isEmpty else { return true }
        return deniedPrefixes.contains { id == $0 || id.hasPrefix($0 + ".") } || id.hasPrefix("com.agilebits.onepassword")
    }

    /// `names` are what the control is called. Pointing is never refused, because the user decides and acts.
    static func needsCaution(instruction: String, names: [String], bundleID: String?) -> Bool {
        typealias Risk = ScreenGuideRiskWords.Risk
        let serious: [Risk] = [.password, .payment, .permission, .delete, .send]
        if serious.contains(where: { $0.matches(instruction) }) { return true }
        if (serious + [.signOut]).contains(where: { risk in names.contains { risk.matches($0) } }) { return true }
        // Terminals, script editors and installers: a wrong step there can do anything.
        let isSettings = ["com.apple.systempreferences", "com.apple.systemsettings"].contains(bundleID?.lowercased())
        return !isSettings && ScreenGuideActPolicy.isDenied(bundleID: bundleID, own: nil)
    }

    static let deniedPrefixes = [
        "com.apple.keychainaccess", "com.apple.passwords", "com.1password", "com.agilebits", "com.bitwarden", "com.lastpass",
        "com.dashlane", "org.keepassxc", "in.sinew", "com.apple.securityagent", "com.apple.loginwindow",
    ]
}
