import Network

enum RemoteTransportParameters {
    /// TCP with Nagle disabled so small, latency-sensitive frames (trackpad) are not delayed.
    static func client() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        return NWParameters(tls: nil, tcp: tcp)
    }
}
