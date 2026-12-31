/// Which apps must not be quit without a second thought, by bundle identifier prefix.
public enum MenuBarSpacingCare {
    /// VPN, proxy and network filter apps. Restarting one cuts connections, maybe the one a command came through.
    private static let connections = [
        "io.tailscale", "com.tailscale", "com.wireguard", "org.openvpn", "net.tunnelblick", "com.viscosityvpn",
        "com.nordvpn", "com.express.vpn", "ch.protonvpn", "net.mullvad", "com.surfshark",
        "com.cloudflare.1dot1dot1dot1", "com.zerotier", "com.twingate", "com.cisco.anyconnect",
        "com.cisco.secureclient", "com.paloaltonetworks.globalprotect", "com.fortinet", "com.windscribe",
        "com.privateinternetaccess", "com.cyberghostvpn", "com.adguard.mac.vpn", "com.nssurge",
        "io.github.clash-verge-rev", "com.west2online.clashx", "com.qiuyuzhou.shadowsocksx-ng2", "app.hiddify",
        "net.yanue.v2rayu", "com.proxyman", "at.obdev.littlesnitch", "com.objective-see.lulu",
    ]

    /// Apps that hold remote sessions, virtual machines, models, commands, unlocked vaults or recordings.
    private static let runningWork = [
        // Remote access
        "com.p5sys.jump", "com.teamviewer", "com.philandro.anydesk", "tv.parsec", "com.carriez.rustdesk",
        "com.splashtop", "com.edovia", "org.deskflow",
        // Virtual machines and containers
        "com.docker", "com.electron.dockerdesktop", "dev.kdrag0n.macvirt", "com.parallels", "com.vmware",
        "com.utmapp", "io.rancherdesktop", "io.podmandesktop", "org.virtualbox",
        // Model servers
        "com.electron.ollama", "com.ollama", "ai.elementlabs.lmstudio",
        // Terminals
        "com.googlecode.iterm2", "dev.warp", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty",
        "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby",
        // Coding agents
        "com.openai.codex", "com.anthropic", "com.stablyai.orca", "com.google.antigravity", "ai.opencode",
        // Password managers
        "com.1password", "com.agilebits", "com.bitwarden", "in.sinew.enpass-desktop", "org.keepassxc",
        "com.dashlane", "com.lastpass", "me.proton.pass",
        // Recorders and audio routing
        "com.obsproject", "com.rogueamoeba", "net.telestream.screenflow", "pl.maketheweb.cleanshotx",
        "com.wulkano.kap", "com.loom",
    ]

    public static func isConnection(bundleID: String) -> Bool {
        matches(bundleID, connections)
    }

    public static func needsCare(bundleID: String, hasDockIcon: Bool) -> Bool {
        hasDockIcon || isConnection(bundleID: bundleID) || matches(bundleID, runningWork)
    }

    /// Whole components only, so `com.docker` does not match `com.dockerish`.
    private static func matches(_ bundleID: String, _ prefixes: [String]) -> Bool {
        let id = bundleID.lowercased()
        return prefixes.contains { id == $0 || id.hasPrefix($0 + ".") }
    }
}
