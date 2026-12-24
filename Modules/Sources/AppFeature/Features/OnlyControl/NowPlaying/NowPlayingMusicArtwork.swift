import AppKit
import Extensions
import OSLog
import ScriptingBridge

/// Reads the cover of an Apple Music track.
///
/// Music declares `raw data` as "any", so ScriptingBridge answers with a reference that still has to be resolved, although our
/// `iTunesArtwork` says `Data`. Using that directly raises an Objective-C exception. AppKit catches it, but the main actor's
/// job it interrupted never ends properly, and the app crashes a moment later somewhere else.
enum NowPlayingMusicArtwork {
    /// How often a cover is asked for before the track counts as one without.
    static let maximumAttempts = 3

    /// The cover of the latest track, or how often it was asked for in vain.
    struct Cache {
        private var key: String?
        private var data: Data?
        private var attempts = 0

        /// A cover can be missing for a moment while the track changes, but each attempt costs an Apple event.
        mutating func data(for key: String, read: () -> Data?) -> Data? {
            if self.key != key { self = Cache(key: key) }
            if data == nil, attempts < maximumAttempts {
                attempts += 1
                data = read()
            }
            return data
        }

        init(key: String? = nil) { self.key = key }
    }

    static func data(of artwork: Any?) -> Data? {
        let selector = NSSelectorFromString("rawData")
        guard let artwork = artwork as? NSObject, artwork.responds(to: selector),
              let answer = artwork.perform(selector)?.takeUnretainedValue() else { return nil }
        // Asked by selector, because ScriptingBridge also has proxies that do not survive a cast.
        let get = #selector(SBObject.get)
        let value = answer.responds(to: get) ? answer.perform(get)?.takeUnretainedValue() : answer
        let picture: Data? = switch value {
        case let data as NSData where data.length > 0: data as Data
        case let image as NSImage: image.tiffRepresentation
        case let descriptor as NSAppleEventDescriptor where NSImage(data: descriptor.data) != nil: descriptor.data
        default: nil
        }
        let kind = value.map { String(describing: type(of: $0)) } ?? "nothing"
        Logger.player.info("Apple Music artwork: \(kind, privacy: .public), \(picture?.count ?? 0) bytes")
        return picture
    }
}
