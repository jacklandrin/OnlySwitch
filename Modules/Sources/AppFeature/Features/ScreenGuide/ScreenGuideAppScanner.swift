import Foundation

/// Finds the installed apps and their names in all languages, off the main thread. Reads only property lists, and never logs.
///
/// Reading about 120 apps took 0.7 seconds the first time. What was read is kept in memory until an app changes, which
/// takes 0.04 seconds to find out.
actor ScreenGuideAppScanner {
    typealias Installed = ScreenGuideAppsSystem.Installed

    private struct Entry {
        var changed: [Date?]
        var app: Installed?
        /// Works in the background or only in the menu bar.
        var isAgent: Bool
    }

    private static let fileLimit = 2_000_000
    private let folders: [URL]
    private let extras: @Sendable () -> [URL]
    private let home: URL
    private var entries: [URL: Entry] = [:]

    /// `extras` are apps outside the folders.
    init(folders: [URL], extras: @escaping @Sendable () -> [URL], home: URL) {
        self.folders = folders; self.extras = extras; self.home = home
    }

    func installed() -> [Installed] {
        let found = folders.flatMap { apps(in: $0, depth: 1) } + extras()
        var seen = Set<URL>()
        let urls = found.map(\.standardizedFileURL).filter { seen.insert($0).inserted }
        let kept = urls.compactMap { url in entry(url).flatMap { $0.isAgent ? nil : $0.app } }
        entries = entries.filter { seen.contains($0.key) }
        return kept
    }

    /// One app, wherever it is, also when it would not be listed.
    func read(_ url: URL) -> Installed? { entry(url.standardizedFileURL)?.app }

    static func belongsToSomeoneElse(_ path: String, home: String) -> Bool {
        path.hasPrefix("/Users/") && !["/Users/Shared", home].contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Also one level of folders, but nothing inside an app: installers and helpers there are not the user's apps.
    private func apps(in folder: URL, depth: Int) -> [URL] {
        guard isReadable(folder), let items = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
        ) else { return [] }
        return items.flatMap { item in
            if item.pathExtension.lowercased() == "app" { return [item] }
            let isFolder = (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            return depth > 0 && isFolder ? apps(in: item, depth: depth - 1) : []
        }
    }

    private func isReadable(_ url: URL) -> Bool {
        !Self.belongsToSomeoneElse(url.resolvingSymlinksInPath().path, home: home.path)
    }

    private func entry(_ url: URL) -> Entry? {
        guard isReadable(url) else { return nil }
        // An iPhone app has no Contents folder.
        let contents = ["Contents", "WrappedBundle"].map { url.appendingPathComponent($0) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Info.plist").path) }
        guard let contents else { return nil }
        // Updates replace the app or, less often, its files.
        let changed = [url, contents.appendingPathComponent("Info.plist")].map {
            (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date
        }
        if let known = entries[url], known.changed == changed { return known }
        let info = plist(contents.appendingPathComponent("Info.plist"))
        let isAgent = ["LSUIElement", "LSBackgroundOnly"].contains { key in
            (info[key] as? Bool) == true || ["1", "yes", "true"].contains((info[key] as? String)?.lowercased())
        }
        var app: Installed?
        if let bundleID = info["CFBundleIdentifier"] as? String, !bundleID.isEmpty {
            app = Installed(bundleID: bundleID, url: url, title: title(of: url), names: names(of: url, in: contents, info: info))
        }
        let entry = Entry(changed: changed, app: app, isAgent: isAgent)
        entries[url] = entry
        return entry
    }

    private func title(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func names(of url: URL, in contents: URL, info: [String: Any]) -> [String] {
        let resources = contents.lastPathComponent == "Contents" ? contents.appendingPathComponent("Resources") : contents
        var names: Set<String> = [url.deletingPathExtension().lastPathComponent, title(of: url)]
        func add(_ values: [String: Any]) {
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                if let name = values[key] as? String, !name.isEmpty { names.insert(name) }
            }
        }
        add(info)
        for case let values as [String: Any] in plist(resources.appendingPathComponent("InfoPlist.loctable")).values { add(values) }
        let items = (try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        for folder in items where folder.pathExtension == "lproj" { add(plist(folder.appendingPathComponent("InfoPlist.strings"))) }
        return names.sorted()
    }

    /// Property lists of all kinds, including the text format of strings files. Empty when there is none.
    private func plist(_ url: URL) -> [String: Any] {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= Self.fileLimit,
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }
}
