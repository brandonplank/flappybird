//
//  ThemeStore.swift
//  Flappy Bird
//
//  Gets themes from GitHub and other websites. A source is a folder on the web
//  with a theme in it, or with a `themes.json` that lists more of them. Nothing
//  about the player is sent.
//

import CoreGraphics
import CryptoKit
import Foundation

/// The address of a theme, or of a list of them.
struct ThemeSource: Equatable {
    /// The folder. Ends with a slash.
    let url: URL

    private static let gitHubFiles = "raw.githubusercontent.com"

    init(folder: URL) {
        url = folder
    }

    /// Takes `owner/repo`, `owner/repo/folder`, any page of a repo on GitHub, and
    /// the address of a folder on any website. Only with https.
    init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if !text.contains("://") {
            let first = text.split(separator: "/").first ?? ""
            // Names on GitHub don't have dots, and websites do.
            text = first.contains(".") ? "https://" + text : "https://github.com/" + text
        }

        guard var parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil else {
            return nil
        }

        var path = parts.path.split(separator: "/").map(String.init)

        guard !path.contains("..") else {
            return nil
        }

        // The address of the file itself works too.
        if let last = path.last, last.lowercased().hasSuffix(".json") {
            path.removeLast()
        }

        if ["github.com", "www.github.com"].contains(host) {
            guard path.count >= 2 else {
                return nil
            }

            if path[1].hasSuffix(".git") {
                path[1].removeLast(4)
            }

            // After the repo comes a branch, in the address of a folder or file.
            if path.count >= 4, ["tree", "blob"].contains(path[2]) {
                path.remove(at: 2)
            } else {
                path.insert("HEAD", at: 2)
            }

            parts.host = Self.gitHubFiles
        }

        parts.scheme = "https"
        parts.path = "/" + path.map { $0 + "/" }.joined()
        parts.query = nil
        parts.fragment = nil

        guard let url = parts.url else {
            return nil
        }

        self.url = url
    }

    /// Short, for people.
    var label: String {
        var path = url.path.split(separator: "/").map(String.init)

        if url.host == Self.gitHubFiles, path.count >= 3 {
            let branch = path.remove(at: 2)
            return path.joined(separator: "/") + (branch == "HEAD" ? "" : " (\(branch))")
        }

        return ([url.host ?? ""] + path).joined(separator: "/")
    }

    /// Nil for paths that lead out of the folder.
    func file(_ path: String) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)

        guard !path.isEmpty, path.count < 300,
              !parts.contains(where: { $0.isEmpty || $0 == ".." }),
              !path.contains("\\"), !path.contains(":") else {
            return nil
        }

        return parts.filter { $0 != "." }.reduce(url) { $0.appendingPathComponent(String($1)) }
    }

    /// Another folder: inside of this one, or anywhere with its full address.
    func folder(_ path: String) -> ThemeSource? {
        if path.contains("://") {
            return ThemeSource(path)
        }

        let path = path.hasSuffix("/") ? String(path.dropLast()) : path

        if path == "." {
            return self
        }

        return file(path).map {
            ThemeSource(folder: $0.appendingPathComponent("", isDirectory: true))
        }
    }

    /// For folder names on the device.
    var id: String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16)
            .map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class ThemeStore {

    /// A theme in the list.
    struct Entry {
        let id: String
        let manifest: ThemeManifest
        /// `theme.json` as it was, to notice new versions.
        fileprivate let data: Data
        /// Nil for the classic one.
        let folder: ThemeSource?

        fileprivate(set) var isInstalled = false
        /// Whether there is a newer version than the one on this device.
        fileprivate(set) var hasUpdate = false
    }

    static let shared = ThemeStore()

    /// The themes of the game's own repo. It can't be removed.
    nonisolated static let mainSource = ThemeSource("brandonplank/flappybird/themes")!

    private nonisolated static let sourcesKey = "themeSources"
    private nonisolated static let listName = "themes.json"
    private nonisolated static let addressName = "address"
    /// Which source each theme was found in.
    private nonisolated static let sourceName = "source"
    /// The `mark` of each file, to notice when a website has another one.
    private nonisolated static let marksName = "marks.json"

    private nonisolated static let longestList = 50
    private nonisolated static let mostSources = 20
    private nonisolated static let largestManifest = 500_000
    private nonisolated static let largestFile = 10_000_000
    private nonisolated static let largestTheme = 50_000_000

    private(set) var sources: [ThemeSource]
    /// By the address of the source.
    private var found = [URL: [Entry]]()
    /// Themes with new files but the same `theme.json`.
    private var changedIDs = Set<String>()

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.sourcesKey) ?? []
        sources = [Self.mainSource] + saved.compactMap { URL(string: $0) }.map(ThemeSource.init(folder:))
    }

    // MARK: Themes

    /// The classic one, then those of each source. Without a connection, only
    /// the ones on this device.
    var entries: [Entry] {
        let classic = Entry(
            id: Theme.classicID,
            manifest: Theme.classic.manifest,
            data: Data(),
            folder: nil,
            isInstalled: true
        )
        var entries = [classic]

        for source in sources {
            // Themes that are gone from the source stay on the device.
            for entry in (found[source.url] ?? []) + Self.installedEntries(from: source)
            where !entries.contains(where: { $0.id == entry.id }) {
                entries.append(marked(entry))
            }
        }

        return entries
    }

    private func marked(_ entry: Entry) -> Entry {
        var entry = entry
        let installed = try? Data(
            contentsOf: Self.directory(entry.id).appendingPathComponent(ThemeManifest.fileName)
        )
        entry.isInstalled = installed != nil
        entry.hasUpdate = installed != nil &&
            (installed != entry.data || changedIDs.contains(entry.id))
        return entry
    }

    private static func installedEntries(from source: ThemeSource) -> [Entry] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: nil
        )) ?? []

        return folders.compactMap { folder -> Entry? in
            guard text(sourceName, in: folder) == source.url.absoluteString,
                  let address = text(addressName, in: folder).flatMap(URL.init(string:)),
                  let data = try? Data(contentsOf: folder.appendingPathComponent(ThemeManifest.fileName)),
                  let manifest = try? decode(data) else {
                return nil
            }

            return Entry(
                id: folder.lastPathComponent,
                manifest: manifest,
                data: data,
                folder: ThemeSource(folder: address)
            )
        }.sorted { $0.manifest.name < $1.manifest.name }
    }

    private static func text(_ name: String, in folder: URL) -> String? {
        try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    /// Looks for new themes and versions. Sources that can't be reached keep what
    /// they had.
    func refresh() async {
        await withTaskGroup(of: (URL, [Entry]?).self) { group in
            for source in sources {
                group.addTask { (source.url, try? await Self.load(source)) }
            }

            for await (url, entries) in group {
                if let entries {
                    found[url] = entries
                }
            }
        }
    }

    /// Asks whether the files of the themes on this device are still the same, in
    /// case someone changed a picture and nothing in `theme.json`.
    func checkFiles() async {
        let installed = entries.filter { $0.isInstalled && !$0.hasUpdate }

        await withTaskGroup(of: String?.self) { group in
            for entry in installed {
                guard let folder = entry.folder else {
                    continue
                }

                group.addTask {
                    await Self.haveFilesChanged(entry.id, in: folder) ? entry.id : nil
                }
            }

            for await id in group {
                id.map { _ = changedIDs.insert($0) }
            }
        }
    }

    private nonisolated static func haveFilesChanged(
        _ id: String,
        in folder: ThemeSource
    ) async -> Bool {
        let file = directory(id).appendingPathComponent(marksName)

        guard let data = try? Data(contentsOf: file),
              let marks = try? JSONDecoder().decode([String: String].self, from: data) else {
            return false
        }

        return await withTaskGroup(of: Bool.self) { group in
            for (path, mark) in marks {
                group.addTask {
                    guard let url = folder.file(path) else {
                        return false
                    }

                    var request = URLRequest(url: url)
                    request.httpMethod = "HEAD"

                    guard let (_, response) = try? await session.data(for: request),
                          (response as? HTTPURLResponse)?.statusCode == 200,
                          let newMark = Self.mark(of: response) else {
                        return false
                    }

                    return newMark != mark
                }
            }

            for await hasChanged in group where hasChanged {
                group.cancelAll()
                return true
            }

            return false
        }
    }

    /// Changes along with the file. Nil if the website doesn't tell.
    private nonisolated static func mark(of response: URLResponse) -> String? {
        let response = response as? HTTPURLResponse

        // GitHub has no dates. Elsewhere, tags can differ between servers that
        // have the same file.
        return response?.value(forHTTPHeaderField: "Last-Modified")
            ?? response?.value(forHTTPHeaderField: "ETag")
    }

    // MARK: Sources

    /// Adds a source if there's a theme in it.
    func add(_ source: ThemeSource) async throws {
        let entries = try await Self.load(source)
        found[source.url] = entries

        if !sources.contains(source), sources.count < Self.mostSources {
            sources.append(source)
            saveSources()
        }
    }

    /// Deletes its themes too. Returns whether one of them was in use.
    func remove(_ source: ThemeSource) -> Bool {
        guard source != Self.mainSource else {
            return false
        }

        let installed = Self.installedEntries(from: source)
        installed.forEach { try? FileManager.default.removeItem(at: Self.directory($0.id)) }
        sources.removeAll { $0 == source }
        found[source.url] = nil
        saveSources()

        return installed.contains { $0.id == Theme.current.id }
    }

    private func saveSources() {
        UserDefaults.standard.set(
            sources.filter { $0 != Self.mainSource }.map(\.url.absoluteString),
            forKey: Self.sourcesKey
        )
    }

    private nonisolated static func load(_ source: ThemeSource) async throws -> [Entry] {
        struct List: Decodable {
            let themes: [String]
        }

        // Some websites answer with a page instead of an error.
        let list = try await fetch(source.file(listName), limit: largestManifest)
            .flatMap { try? JSONDecoder().decode(List.self, from: $0.data) }

        guard let list else {
            return [try await loadEntry(source)]
        }

        let folders = list.themes.prefix(longestList).compactMap(source.folder)
        var results = [Int: Result<Entry, Error>]()

        await withTaskGroup(of: (Int, Result<Entry, Error>).self) { group in
            for (index, folder) in folders.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await loadEntry(folder)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }

            for await (index, result) in group {
                results[index] = result
            }
        }

        let all = folders.indices.compactMap { results[$0] }
        let entries = all.compactMap { try? $0.get() }

        // One broken theme doesn't take the others away.
        if entries.isEmpty {
            throw all.lazy.compactMap { result -> Error? in
                if case .failure(let error) = result { return error }
                return nil
            }.first ?? ThemeProblem.notFound
        }

        return entries
    }

    private nonisolated static func loadEntry(_ folder: ThemeSource) async throws -> Entry {
        guard let data = try await fetch(
            folder.file(ThemeManifest.fileName),
            limit: largestManifest
        )?.data else {
            throw ThemeProblem.notFound
        }

        return Entry(id: folder.id, manifest: try decode(data), data: data, folder: folder)
    }

    private nonisolated static func decode(_ data: Data) throws -> ThemeManifest {
        struct Format: Decodable {
            let format: Int?
        }

        // Before the rest, which may look different in a newer one.
        if let format = try? JSONDecoder().decode(Format.self, from: data).format,
           format > ThemeManifest.newestFormat {
            throw ThemeProblem.tooNew
        }

        do {
            return try JSONDecoder().decode(ThemeManifest.self, from: data)
        } catch DecodingError.keyNotFound(let key, _) {
            throw ThemeProblem.broken("theme.json has no \(key.stringValue).")
        } catch DecodingError.typeMismatch(_, let context) {
            let path = context.codingPath.map(\.stringValue).joined(separator: " > ")
            throw ThemeProblem.broken("theme.json has something unexpected in \(path).")
        } catch {
            throw ThemeProblem.broken("theme.json isn't valid JSON.")
        }
    }

    // MARK: Previews

    /// Kept until the app closes.
    private var previews = [String: CGImage]()
    /// Those on their way. They go on when the list changes meanwhile.
    private var previewTasks = [String: Task<CGImage?, Never>]()

    private func previewKey(_ entry: Entry) -> String {
        let version = SHA256.hash(data: entry.data).map { String($0) }.joined(separator: " ")
        return "\(entry.id) \(version) \(entry.hasUpdate)"
    }

    /// Nil if it has to be loaded first.
    func preview(of entry: Entry) -> CGImage? { previews[previewKey(entry)] }

    /// How the theme looks, or its new version. Gets only the sprites for that if it
    /// isn't on this device.
    func loadPreview(of entry: Entry) async -> CGImage? {
        let key = previewKey(entry)

        if let preview = previews[key] {
            return preview
        }

        let task = previewTasks[key] ?? Task { await makePreview(of: entry) }
        previewTasks[key] = task

        let image = await task.value
        previewTasks[key] = nil
        previews[key] = image
        return image
    }

    private func makePreview(of entry: Entry) async -> CGImage? {
        if entry.folder == nil {
            return ThemePreview.draw(.classic)
        }

        if entry.isInstalled, !entry.hasUpdate {
            return Self.installedTheme(entry.id).flatMap(ThemePreview.draw)
        }

        return await downloadPreview(of: entry)
    }

    private func downloadPreview(of entry: Entry) async -> CGImage? {
        let files = Theme.files(of: entry.manifest).filter {
            $0.key.hasPrefix("sprite-") &&
                ThemePreview.spriteNames.contains(String($0.key.dropFirst("sprite-".count)))
        }

        let manager = FileManager.default
        let temporary = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: temporary) }

        guard let folder = entry.folder,
              let downloads = try? await Self.fetchAll(Set(files.values), from: folder),
              (try? manager.createDirectory(at: temporary, withIntermediateDirectories: true)) != nil else {
            return nil
        }

        for (key, path) in files {
            try? downloads[path]?.data
                .write(to: temporary.appendingPathComponent(Self.fileName(of: key, path: path)))
        }

        return ThemePreview.draw(Self.theme(entry.id, entry.manifest, in: temporary))
    }

    // MARK: Installing

    /// Themes stay on the device. tvOS may delete them when it runs low on space.
    private nonisolated static var baseDirectory: URL {
        ReplayStore.baseDirectory.appendingPathComponent("themes")
    }

    private nonisolated static func directory(_ id: String) -> URL {
        baseDirectory.appendingPathComponent(id)
    }

    nonisolated static func installedTheme(_ id: String) -> Theme? {
        let folder = directory(id)

        guard let data = try? Data(contentsOf: folder.appendingPathComponent(ThemeManifest.fileName)),
              let manifest = try? decode(data) else {
            return nil
        }

        return theme(id, manifest, in: folder)
    }

    private nonisolated static func theme(
        _ id: String,
        _ manifest: ThemeManifest,
        in folder: URL
    ) -> Theme {
        Theme(id: id, manifest: manifest) { path, key in
            folder.appendingPathComponent(fileName(of: key, path: path))
        }
    }

    /// Files are named after what they are for, never after what a website says.
    private nonisolated static func fileName(of key: String, path: String) -> String {
        let types = ["png", "jpg", "jpeg", "wav", "caf", "mp3", "m4a", "aif", "aiff", "ttf", "otf"]
        let type = (path as NSString).pathExtension.lowercased()
        return key + (types.contains(type) ? "." + type : "")
    }

    /// The theme, after downloading it if it isn't there yet, or has a new version.
    func theme(for entry: Entry) async throws -> Theme {
        guard let folder = entry.folder else {
            return .classic
        }

        if entry.isInstalled, !entry.hasUpdate, let theme = Self.installedTheme(entry.id) {
            return theme
        }

        let source = sources.first { source in
            found[source.url]?.contains { $0.id == entry.id } == true
        } ?? folder

        try await Self.install(entry, from: folder, source: source)
        changedIDs.remove(entry.id)

        guard let theme = Self.installedTheme(entry.id) else {
            throw ThemeProblem.broken("It can't be saved.")
        }

        return theme
    }

    private nonisolated static func install(
        _ entry: Entry,
        from folder: ThemeSource,
        source: ThemeSource
    ) async throws {
        try Theme.check(entry.manifest)

        let files = Theme.files(of: entry.manifest)
        let downloads = try await fetchAll(Set(files.values), from: folder)

        let manager = FileManager.default
        let temporary = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: temporary) }

        try manager.createDirectory(at: temporary, withIntermediateDirectories: true)

        for (key, path) in files {
            try downloads[path]?.data.write(to: temporary.appendingPathComponent(fileName(of: key, path: path)))
        }

        // Only a theme that works takes the place of an older version.
        try theme(entry.id, entry.manifest, in: temporary).check()

        try entry.data.write(to: temporary.appendingPathComponent(ThemeManifest.fileName))
        try Data(folder.url.absoluteString.utf8)
            .write(to: temporary.appendingPathComponent(addressName))
        try Data(source.url.absoluteString.utf8)
            .write(to: temporary.appendingPathComponent(sourceName))

        try JSONEncoder().encode(downloads.compactMapValues(\.mark))
            .write(to: temporary.appendingPathComponent(marksName))

        try manager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let destination = directory(entry.id)
        try? manager.removeItem(at: destination)
        try manager.moveItem(at: temporary, to: destination)
    }

    private nonisolated static func fetchAll(
        _ paths: Set<String>,
        from folder: ThemeSource
    ) async throws -> [String: Download] {
        try await withThrowingTaskGroup(of: (String, Download).self) { group in
            for path in paths {
                group.addTask {
                    guard let url = folder.file(path) else {
                        throw ThemeProblem.broken("\(path) isn't a path inside of the theme.")
                    }

                    guard let download = try await fetch(url, limit: largestFile, name: path) else {
                        throw ThemeProblem.broken("\(path) isn't there.")
                    }

                    return (path, download)
                }
            }

            var files = [String: Download]()
            var size = 0

            for try await (path, download) in group {
                files[path] = download
                size += download.data.count

                guard size <= largestTheme else {
                    throw ThemeProblem.broken("It's larger than \(largestTheme / 1_000_000) MB.")
                }
            }

            return files
        }
    }

    // MARK: Downloading

    private nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpMaximumConnectionsPerHost = 6
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    private struct Download {
        let data: Data
        let mark: String?
    }

    /// Nil if there's no such file.
    private nonisolated static func fetch(
        _ url: URL?,
        limit: Int,
        name: String = "theme.json"
    ) async throws -> Download? {
        guard let url else {
            return nil
        }

        // To a file, so that a huge one doesn't fill the memory.
        guard let (file, response) = try? await session.download(from: url) else {
            throw ThemeProblem.offline
        }

        defer { try? FileManager.default.removeItem(at: file) }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        guard status == 200 else {
            if [400, 403, 404, 410].contains(status) {
                return nil
            }

            throw ThemeProblem.offline
        }

        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0

        guard size <= limit else {
            throw ThemeProblem.broken("\(name) is larger than \(limit / 1000) KB.")
        }

        return Download(data: try Data(contentsOf: file), mark: mark(of: response))
    }
}
