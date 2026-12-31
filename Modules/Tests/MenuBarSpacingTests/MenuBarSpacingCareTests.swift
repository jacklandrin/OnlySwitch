import Testing
@testable import MenuBarSpacing

struct MenuBarSpacingCareTests {
    @Test(arguments: [
        "io.tailscale.ipn.macsys", "com.wireguard.macos", "org.openvpn.client.app", "net.tunnelblick.tunnelblick",
        "com.cloudflare.1dot1dot1dot1.macos", "ch.protonvpn.mac",
    ])
    func connectionAppsNeedCare(bundleID: String) {
        #expect(MenuBarSpacingCare.isConnection(bundleID: bundleID))
        #expect(MenuBarSpacingCare.needsCare(bundleID: bundleID, hasDockIcon: false))
    }

    @Test(arguments: [
        "com.p5sys.jump.connect", "com.teamviewer.TeamViewer", "com.philandro.anydesk", "tv.parsec.www",
        "com.docker.docker", "dev.kdrag0n.MacVirt", "com.parallels.desktop.console", "com.vmware.fusion",
        "com.utmapp.UTM", "com.electron.ollama", "ai.elementlabs.lmstudio", "com.googlecode.iterm2",
        "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "com.openai.codex", "com.anthropic.claudefordesktop",
        "com.stablyai.orca", "com.stablyai.orca.menu-bar", "com.1password.1password", "com.bitwarden.desktop",
        "com.obsproject.obs-studio", "com.rogueamoeba.Loopback", "com.rogueamoeba.audiohijack",
    ])
    func appsWithRunningWorkNeedCare(bundleID: String) {
        #expect(MenuBarSpacingCare.needsCare(bundleID: bundleID, hasDockIcon: false))
        #expect(MenuBarSpacingCare.isConnection(bundleID: bundleID) == false)
    }

    @Test(arguments: ["eu.exelban.Stats", "com.dockerish.app", "com.example.tool"])
    func otherAppsDoNot(bundleID: String) {
        #expect(MenuBarSpacingCare.needsCare(bundleID: bundleID, hasDockIcon: false) == false)
        #expect(MenuBarSpacingCare.needsCare(bundleID: bundleID, hasDockIcon: true))
    }
}
