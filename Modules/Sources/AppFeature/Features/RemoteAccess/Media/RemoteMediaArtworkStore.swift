import Extensions
import Foundation
import OnlyControl
import OSLog
import RemoteCore

/// Turns now-playing artwork into cached thumbnails. Remote images are fetched in the background
/// (https only, capped), so a status poll never waits on the network.
actor RemoteMediaArtworkStore {
    typealias Fetch = @Sendable (URL) async throws -> Data

    static let capacity = 16
    static let maximumDownloadBytes = 1_048_576
    static let shared = RemoteMediaArtworkStore(fetch: liveFetch)

    private let fetch: Fetch
    /// `nil` values remember failures so they are not retried every poll.
    private var cache: [String: RemoteMediaArtwork?] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<Void, Never>] = [:]

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
    }

    var cachedEntryCount: Int { cache.count }

    func artwork(for artwork: NowPlayingArtwork?) async -> RemoteMediaArtwork? {
        switch artwork {
        case nil, .symbol:
            return nil
        case let .image(data):
            let key = "image:" + RemoteMediaThumbnail.digest(data)
            if let entry = cache[key] { return entry }
            let result = Self.thumbnailArtwork(from: data)
            remember(result, for: key)
            return result
        case let .remote(url):
            guard url.scheme?.lowercased() == "https" else { return nil }
            let key = "url:" + url.absoluteString
            if let entry = cache[key] { return entry }
            if inFlight[key] == nil {
                inFlight[key] = Task { [fetch] in
                    let data = try? await fetch(url)
                    let result = data.flatMap { $0.count <= Self.maximumDownloadBytes ? Self.thumbnailArtwork(from: $0) : nil }
                    self.finish(key, result)
                }
            }
            return nil
        }
    }

    /// Test hook: waits for background downloads started so far.
    func waitForPendingFetches() async {
        for task in Array(inFlight.values) { await task.value }
    }

    private func finish(_ key: String, _ result: RemoteMediaArtwork?) {
        inFlight[key] = nil
        if result == nil { Logger.remote.debug("Media artwork unavailable") }
        remember(result, for: key)
    }

    private func remember(_ result: RemoteMediaArtwork?, for key: String) {
        if cache.updateValue(result, forKey: key) == nil { order.append(key) }
        while order.count > Self.capacity { cache[order.removeFirst()] = nil }
    }

    private static func thumbnailArtwork(from data: Data) -> RemoteMediaArtwork? {
        RemoteMediaThumbnail.make(from: data).map { RemoteMediaArtwork(digest: RemoteMediaThumbnail.digest($0), data: $0) }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    static let liveFetch: Fetch = { url in
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.url?.scheme?.lowercased() == "https",
              http.expectedContentLength <= Int64(maximumDownloadBytes) else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > maximumDownloadBytes { throw URLError(.dataLengthExceedsMaximum) }
        }
        return data
    }
}
