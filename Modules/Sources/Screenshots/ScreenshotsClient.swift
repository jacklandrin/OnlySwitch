#if os(macOS)
import AppKit
import Dependencies
import ImageIO

/// Every file-system, pasteboard, workspace and system-settings effect of the Screenshots & Record tab. Files are
/// addressed by recorded item id only; `fileURL` is the single way to turn an id into a path.
public struct ScreenshotsClient: Sendable {
    public var folderURL: @Sendable () -> URL
    public var load: @Sendable () async throws -> [ScreenshotItem]
    /// Items already persisted by the library. A single subscriber (the shared store) is expected.
    public var captures: @Sendable () -> AsyncStream<ScreenshotItem>
    public var setPinned: @Sendable (UUID, Bool) async throws -> [ScreenshotItem]
    public var trash: @Sendable ([UUID]) async -> (items: [ScreenshotItem], failures: [ScreenshotFailure])
    public var replaceImage: @Sendable (UUID, Data) async throws -> [ScreenshotItem]
    public var fileURL: @Sendable (UUID) async -> URL?
    /// url, maxPixel, revision (cache key).
    public var thumbnail: @Sendable (URL, Int, Int) async -> CGImage?
    /// Seconds of a recording; nil for images and unreadable files.
    public var duration: @Sendable (URL) async -> Double?
    public var captureStatus: @Sendable () async -> ScreenshotCaptureStatus
    public var enableCapture: @Sendable () async throws -> Void
    public var disableCapture: @Sendable () async throws -> Void
    public var copyToPasteboard: @MainActor @Sendable (URL) -> Bool
    public var openInDefaultApp: @MainActor @Sendable (URL) -> Void
    public var revealFolder: @MainActor @Sendable () -> Void
    /// Moves captures from apps whose save location cannot be redirected (Xcode's Device Hub) into the library
    /// folder. Runs until cancelled; the feature runs it only while collection is on.
    public var collectExternalCaptures: @Sendable () async -> Void

    public init(
        folderURL: @escaping @Sendable () -> URL,
        load: @escaping @Sendable () async throws -> [ScreenshotItem],
        captures: @escaping @Sendable () -> AsyncStream<ScreenshotItem>,
        setPinned: @escaping @Sendable (UUID, Bool) async throws -> [ScreenshotItem],
        trash: @escaping @Sendable ([UUID]) async -> (items: [ScreenshotItem], failures: [ScreenshotFailure]),
        replaceImage: @escaping @Sendable (UUID, Data) async throws -> [ScreenshotItem],
        fileURL: @escaping @Sendable (UUID) async -> URL?,
        thumbnail: @escaping @Sendable (URL, Int, Int) async -> CGImage?,
        duration: @escaping @Sendable (URL) async -> Double? = { _ in nil },
        captureStatus: @escaping @Sendable () async -> ScreenshotCaptureStatus,
        enableCapture: @escaping @Sendable () async throws -> Void,
        disableCapture: @escaping @Sendable () async throws -> Void,
        copyToPasteboard: @escaping @MainActor @Sendable (URL) -> Bool,
        openInDefaultApp: @escaping @MainActor @Sendable (URL) -> Void,
        revealFolder: @escaping @MainActor @Sendable () -> Void,
        collectExternalCaptures: @escaping @Sendable () async -> Void = {}
    ) {
        self.folderURL = folderURL; self.load = load; self.captures = captures; self.setPinned = setPinned; self.trash = trash
        self.replaceImage = replaceImage; self.fileURL = fileURL; self.thumbnail = thumbnail; self.duration = duration; self.captureStatus = captureStatus
        self.enableCapture = enableCapture; self.disableCapture = disableCapture; self.copyToPasteboard = copyToPasteboard
        self.openInDefaultApp = openInDefaultApp; self.revealFolder = revealFolder; self.collectExternalCaptures = collectExternalCaptures
    }
}

extension ScreenshotsClient: DependencyKey {
    public static let liveValue: Self = {
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? home.appendingPathComponent("Library/Application Support", isDirectory: true)
        return live(folder: home.appendingPathComponent("Pictures/OnlySwitch Screenshots", isDirectory: true), manifestURL: support.appendingPathComponent("OnlySwitch/Screenshots/library.json"))
    }()

    static func live(folder: URL, manifestURL: URL) -> Self {
        let library = ScreenshotLibrary(folder: folder, manifestURL: manifestURL, trash: { url in _ = try FileManager.default.trashItem(at: url, resultingItemURL: nil) }, now: { Date() }, uuid: { UUID() })
        let watcher = ScreenshotFolderWatcher(folder: folder)
        let thumbnails = ScreenshotThumbnailCache()
        let preferences = ScreenCapturePreferences.live(folder: folder)
        let simulatorPreferences = SimulatorScreenshotPreferences.live(folder: folder)
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let deviceHubImporter = DeviceHubScreenshotImporter(source: desktop, destination: folder)
        return Self(
            folderURL: { folder },
            load: {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                // Collection enabled before the Simulator takeover existed: redirect it once. Later changes made
                // elsewhere are respected because the backup then exists.
                if preferences.isEnabled, !simulatorPreferences.isEnabled { try? simulatorPreferences.enable() }
                // Collection enabled before recordings were redirected (macOS 27): take over the recording location once.
                if preferences.needsRecordingMigration { try? preferences.migrateRecordingLocation() }
                return try await library.load()
            },
            captures: {
                // The watcher can only open an existing folder, so create it before subscribing.
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let events = watcher.events()
                return AsyncStream { continuation in
                    let task = Task {
                        for await url in events {
                            if let item = try? await library.add(fileURL: url) { continuation.yield(item) }
                        }
                        continuation.finish()
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
            },
            setPinned: { try await library.setPinned($0, $1) },
            trash: { ids in
                let (items, failures) = await library.trash(ids)
                return (items: items, failures: failures)
            },
            replaceImage: { try await library.replaceImage($0, data: $1) },
            fileURL: { await library.fileURL($0) },
            thumbnail: { url, maxPixel, revision in await thumbnails.thumbnail(for: url, maxPixel: maxPixel, revision: revision) },
            duration: { await ScreenshotMediaInspector.duration($0) },
            captureStatus: { preferences.status(enabledFlag: preferences.isEnabled) },
            enableCapture: {
                try preferences.enable()
                do { try simulatorPreferences.enable() } catch {
                    try? preferences.disable()
                    throw error
                }
            },
            disableCapture: {
                // Attempt both so one failure does not leave the other redirected.
                let systemResult = Result { try preferences.disable() }
                try simulatorPreferences.disable()
                try systemResult.get()
            },
            copyToPasteboard: { url in
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                // A recording is copied as its file (Finder, Mail and Messages paste it); images also carry pixels.
                if ScreenshotMediaType(fileName: url.lastPathComponent) == .recording { return pasteboard.writeObjects([url as NSURL]) }
                guard let image = NSImage(contentsOf: url) else { return false }
                return pasteboard.writeObjects([url as NSURL, image])
            },
            openInDefaultApp: { url in NSWorkspace.shared.open(url) },
            revealFolder: { NSWorkspace.shared.activateFileViewerSelecting([folder]) },
            collectExternalCaptures: { await deviceHubImporter.run() }
        )
    }

    public static let testValue = Self(
        folderURL: { reportIssue("Unimplemented: ScreenshotsClient.folderURL"); return URL(fileURLWithPath: NSTemporaryDirectory()) },
        load: { reportIssue("Unimplemented: ScreenshotsClient.load"); return [] },
        captures: { reportIssue("Unimplemented: ScreenshotsClient.captures"); return AsyncStream { $0.finish() } },
        setPinned: { _, _ in reportIssue("Unimplemented: ScreenshotsClient.setPinned"); return [] },
        trash: { _ in reportIssue("Unimplemented: ScreenshotsClient.trash"); return (items: [], failures: []) },
        replaceImage: { _, _ in reportIssue("Unimplemented: ScreenshotsClient.replaceImage"); return [] },
        fileURL: { _ in reportIssue("Unimplemented: ScreenshotsClient.fileURL"); return nil },
        thumbnail: { _, _, _ in reportIssue("Unimplemented: ScreenshotsClient.thumbnail"); return nil },
        duration: { _ in reportIssue("Unimplemented: ScreenshotsClient.duration"); return nil },
        captureStatus: { reportIssue("Unimplemented: ScreenshotsClient.captureStatus"); return .disabled },
        enableCapture: { reportIssue("Unimplemented: ScreenshotsClient.enableCapture") },
        disableCapture: { reportIssue("Unimplemented: ScreenshotsClient.disableCapture") },
        copyToPasteboard: { _ in reportIssue("Unimplemented: ScreenshotsClient.copyToPasteboard"); return false },
        openInDefaultApp: { _ in reportIssue("Unimplemented: ScreenshotsClient.openInDefaultApp") },
        revealFolder: { reportIssue("Unimplemented: ScreenshotsClient.revealFolder") },
        collectExternalCaptures: { reportIssue("Unimplemented: ScreenshotsClient.collectExternalCaptures") }
    )
}

/// App-side presentation the package cannot own: revealing a list host, the fly-in overlay and the editor
/// window. The package's live value is `.noop`; the app injects its implementation when building the store.
public struct ScreenshotPresentationClient: Sendable {
    /// Ask the app to show a list host on the Screenshots section. Returns false when the tab is hidden.
    public var revealScreenshotsSection: @MainActor @Sendable () -> Bool
    /// Animate `url` from screen center into `target` (screen coordinates). Returns when landed.
    public var flyIn: @MainActor @Sendable (_ url: URL, _ target: CGRect) async -> Void
    public var openEditor: @MainActor @Sendable (_ itemID: UUID) -> Void
    public var reduceMotion: @MainActor @Sendable () -> Bool
    /// Close the menu-bar list host (popover or OnlyControl), as other tabs do after an action.
    public var hideHost: @MainActor @Sendable () -> Void

    public init(
        revealScreenshotsSection: @escaping @MainActor @Sendable () -> Bool,
        flyIn: @escaping @MainActor @Sendable (_ url: URL, _ target: CGRect) async -> Void,
        openEditor: @escaping @MainActor @Sendable (_ itemID: UUID) -> Void,
        reduceMotion: @escaping @MainActor @Sendable () -> Bool,
        hideHost: @escaping @MainActor @Sendable () -> Void
    ) {
        self.revealScreenshotsSection = revealScreenshotsSection; self.flyIn = flyIn; self.openEditor = openEditor; self.reduceMotion = reduceMotion
        self.hideHost = hideHost
    }

    /// Never reveals, never animates, never opens or closes a window.
    public static let noop = Self(revealScreenshotsSection: { false }, flyIn: { _, _ in }, openEditor: { _ in }, reduceMotion: { false }, hideHost: {})
}

extension ScreenshotPresentationClient: DependencyKey {
    public static let liveValue = Self.noop
    public static let testValue = Self(
        revealScreenshotsSection: { reportIssue("Unimplemented: ScreenshotPresentationClient.revealScreenshotsSection"); return false },
        flyIn: { _, _ in reportIssue("Unimplemented: ScreenshotPresentationClient.flyIn") },
        openEditor: { _ in reportIssue("Unimplemented: ScreenshotPresentationClient.openEditor") },
        reduceMotion: { reportIssue("Unimplemented: ScreenshotPresentationClient.reduceMotion"); return false },
        hideHost: { reportIssue("Unimplemented: ScreenshotPresentationClient.hideHost") }
    )
}

public extension DependencyValues {
    var screenshotsClient: ScreenshotsClient { get { self[ScreenshotsClient.self] } set { self[ScreenshotsClient.self] = newValue } }
    var screenshotPresentationClient: ScreenshotPresentationClient { get { self[ScreenshotPresentationClient.self] } set { self[ScreenshotPresentationClient.self] = newValue } }
}

/// `@unchecked Sendable`: the only stored property is an `NSCache`, which is documented as thread-safe.
final class ScreenshotThumbnailCache: @unchecked Sendable {
    private let cache = NSCache<NSString, CGImage>()
    init() { cache.countLimit = 200 }

    func thumbnail(for url: URL, maxPixel: Int, revision: Int) async -> CGImage? {
        let key = "\(url.path)#\(revision)#\(maxPixel)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = ScreenshotMediaType(fileName: url.lastPathComponent) == .recording
            ? await ScreenshotMediaInspector.posterFrame(url, maxPixel: maxPixel)
            : imageThumbnail(for: url, maxPixel: maxPixel)
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    private func imageThumbnail(for url: URL, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixel),
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
#endif
