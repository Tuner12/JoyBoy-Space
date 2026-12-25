import Foundation

public enum LibraryError: Error, Equatable, Sendable {
    /// 找不到片库文件夹。`volumeName` 有值说明它在外接硬盘上，而那块硬盘现在没有挂载。
    case notFound(path: String, volumeName: String?)
    case permissionDenied(path: String)
    /// 文件夹在，但里面没有“电影”“电视剧”或“音乐”。
    case notALibrary(path: String)
    case unreadable(path: String, reason: String)
}

/// 只读扫描片库：只列目录和读文件属性，不打开、不创建、不修改任何文件。
public struct LibraryScanner: Sendable {
    public static let movieFolderNames: Set<String> = ["电影", "movies", "movie", "films"]
    public static let seriesFolderNames: Set<String> = ["电视剧", "剧集", "tv", "tv shows", "shows", "series"]
    public static let playableExtensions: Set<String> = ["mp4", "m4v", "mov"]
    public static let unsupportedExtensions: Set<String> = ["mkv", "avi", "wmv", "flv", "ts", "m2ts", "webm", "rmvb", "rm", "mpg", "mpeg"]
    public static let musicFolderNames: Set<String> = ["音乐", "music"]
    public static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff"]
    static let unsupportedAudio: Set<String> = ["ape", "ogg", "opus", "wma", "dsf", "dff"]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "heic"]

    public init() {}

    public func scan(root: URL) throws -> Library {
        try Self.checkRoot(root)
        let top = try list("", root: root)
        let movieDirs = top.filter { $0.isDirectory && Self.movieFolderNames.contains($0.name.lowercased()) }
        let seriesDirs = top.filter { $0.isDirectory && Self.seriesFolderNames.contains($0.name.lowercased()) }
        let musicDirs = top.filter { $0.isDirectory && Self.musicFolderNames.contains($0.name.lowercased()) }
        guard !movieDirs.isEmpty || !seriesDirs.isEmpty || !musicDirs.isEmpty else { throw LibraryError.notALibrary(path: root.path) }

        var library = Library()
        var usedIDs = Set<String>()
        for dir in movieDirs { try scanMovies(dir, root: root, into: &library, usedIDs: &usedIDs) }
        for dir in seriesDirs { try scanSeries(dir, root: root, into: &library, usedIDs: &usedIDs) }
        for dir in musicDirs { try scanMusic(dir, root: root, into: &library, usedIDs: &usedIDs) }

        // 扫到一半硬盘被拔掉时，宁可报错也不要返回一个残缺的片库。
        try Self.checkRoot(root)

        library.movies.sort { Self.titleOrder($0.title, $0.year, $1.title, $1.year) }
        library.series.sort { Self.titleOrder($0.title, $0.year, $1.title, $1.year) }
        library.albums.sort { Self.titleOrder(($0.artist ?? "") + $0.title, $0.year, ($1.artist ?? "") + $1.title, $1.year) }
        library.unsupportedFiles.sort()
        library.scannedAt = Date()
        return library
    }

    /// 播放前也用它来判断“硬盘没插”还是“只是这个文件不见了”。
    public static func checkRoot(_ root: URL) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            var volume: String?
            let parts = root.pathComponents
            if parts.count >= 3, parts[1] == "Volumes", !fm.fileExists(atPath: "/Volumes/" + parts[2]) { volume = parts[2] }
            throw LibraryError.notFound(path: root.path, volumeName: volume)
        }
    }

    // MARK: 电影

    private func scanMovies(_ dir: Entry, root: URL, into library: inout Library, usedIDs: inout Set<String>) throws {
        for entry in try list(dir.file.relativePath, root: root) {
            if entry.isDirectory {
                let files = try list(entry.file.relativePath, root: root)
                let folder = MediaNameParser.parseTitle(entry.name)
                let videos = files.filter { !$0.isDirectory && Self.playableExtensions.contains($0.ext) && !Self.isExtra($0.stem) }
                library.unsupportedFiles += files.filter { Self.unsupportedExtensions.contains($0.ext) && !$0.isDirectory }.map(\.file.relativePath)
                for video in videos {
                    let edition = videos.count > 1 ? Self.edition(of: video.stem, folderName: entry.name) : nil
                    library.movies.append(movie(info: folder, edition: edition, video: video, siblings: files, soleVideo: videos.count == 1, usedIDs: &usedIDs))
                }
            } else if Self.playableExtensions.contains(entry.ext), !Self.isExtra(entry.stem) {
                let info = MediaNameParser.parseTitle(entry.stem)
                library.movies.append(movie(info: info, edition: info.suffix, video: entry, siblings: [], soleVideo: false, usedIDs: &usedIDs))
            } else if Self.unsupportedExtensions.contains(entry.ext) {
                library.unsupportedFiles.append(entry.file.relativePath)
            }
        }
    }

    private func movie(info: MediaNameParser.TitleInfo, edition: String?, video: Entry, siblings: [Entry], soleVideo: Bool, usedIDs: inout Set<String>) -> Movie {
        let base = "movie:" + Self.key(info.title, info.year) + (edition.map { ":" + $0.lowercased() } ?? "")
        return Movie(id: Self.unique(base, file: video, used: &usedIDs), title: info.title, year: info.year, edition: edition, tmdbID: info.tmdbID,
                     file: video.file,
                     poster: Self.image(["\(video.stem)-poster", "poster", "folder", "cover"], in: siblings),
                     backdrop: Self.image(["\(video.stem)-fanart", "\(video.stem)-backdrop", "backdrop", "fanart", "background"], in: siblings),
                     logo: Self.image(["\(video.stem)-logo", "\(video.stem)-clearlogo", "logo", "clearlogo"], in: siblings))
    }

    // MARK: 电视剧

    private func scanSeries(_ dir: Entry, root: URL, into library: inout Library, usedIDs: inout Set<String>) throws {
        for entry in try list(dir.file.relativePath, root: root) where entry.isDirectory {
            let info = MediaNameParser.parseTitle(entry.name)
            let files = try list(entry.file.relativePath, root: root)
            let seriesKey = "tv:" + Self.key(info.title, info.year)
            var bySeason: [Int: [Episode]] = [:]

            func add(_ siblings: [Entry], folderSeason: Int?) {
                for f in siblings where !f.isDirectory {
                    if Self.unsupportedExtensions.contains(f.ext) { library.unsupportedFiles.append(f.file.relativePath); continue }
                    guard Self.playableExtensions.contains(f.ext), !Self.isExtra(f.stem) else { continue }
                    let parsed = MediaNameParser.parseEpisode(f.stem)
                    let season = parsed?.season ?? folderSeason ?? 1
                    let base = parsed.map { "\(seriesKey):s\(season)e\($0.number)" } ?? "\(seriesKey):s\(season):\(f.stem.lowercased())"
                    let title = parsed == nil ? f.stem.precomposedStringWithCanonicalMapping : parsed?.title
                    bySeason[season, default: []].append(
                        Episode(id: Self.unique(base, file: f, used: &usedIDs), season: season, number: parsed?.number, endNumber: parsed?.endNumber,
                                title: title, file: f.file, thumbnail: Self.image(["\(f.stem)-thumb", f.stem], in: siblings)))
                }
            }

            add(files, folderSeason: nil)
            for sub in files where sub.isDirectory {
                guard let season = MediaNameParser.parseSeasonFolder(sub.name) else { continue }
                add(try list(sub.file.relativePath, root: root), folderSeason: season)
            }
            guard !bySeason.isEmpty else { continue }

            let seasons = bySeason.keys.sorted().map { n in
                Season(number: n, episodes: bySeason[n]!.sorted {
                    let a = $0.number ?? Int.max, b = $1.number ?? Int.max
                    return a != b ? a < b : $0.file.relativePath.localizedStandardCompare($1.file.relativePath) == .orderedAscending
                })
            }
            library.series.append(Series(id: Self.unique(seriesKey, file: entry, used: &usedIDs), title: info.title, year: info.year, tmdbID: info.tmdbID, seasons: seasons,
                                         poster: Self.image(["poster", "folder", "cover"], in: files),
                                         backdrop: Self.image(["backdrop", "fanart", "background"], in: files),
                                         logo: Self.image(["logo", "clearlogo"], in: files)))
        }
    }

    // MARK: 音乐

    /// 认三种放法：`歌手 - 专辑/歌.mp3`、`歌手/专辑/歌.mp3`，以及直接放着的 `歌手 - 歌名.mp3`。
    private func scanMusic(_ dir: Entry, root: URL, into library: inout Library, usedIDs: inout Set<String>) throws {
        func add(_ files: [Entry], title: String, artist: String?, year: Int?) {
            library.unsupportedFiles += files.filter { Self.unsupportedAudio.contains($0.ext) }.map(\.file.relativePath)
            let audio = files.filter { Self.audioExtensions.contains($0.ext) }
            guard !audio.isEmpty else { return }
            let id = Self.unique("album:" + Self.key([artist, title].compactMap { $0 }.joined(separator: " - "), nil), file: audio[0], used: &usedIDs)
            let tracks = audio.map { Track(id: "\(id):\($0.name.lowercased())", title: MediaNameParser.parseTrack($0.stem, artist: artist), file: $0.file) }
            library.albums.append(Album(id: id, title: title, artist: artist, year: year, tracks: tracks, cover: Self.image(["cover", "folder", "front", "poster"], in: files), isSingle: false))
        }

        for entry in try list(dir.file.relativePath, root: root) {
            guard entry.isDirectory else {
                if Self.unsupportedAudio.contains(entry.ext) { library.unsupportedFiles.append(entry.file.relativePath) }
                guard Self.audioExtensions.contains(entry.ext) else { continue }
                let (artist, song) = MediaNameParser.splitArtist(entry.stem)
                let id = Self.unique("album:" + Self.key([artist, song].compactMap { $0 }.joined(separator: " - "), nil), file: entry, used: &usedIDs)
                library.albums.append(Album(id: id, title: song, artist: artist, year: nil, tracks: [Track(id: id + ":" + entry.name.lowercased(), title: song, file: entry.file)], cover: nil, isSingle: true))
                continue
            }
            let files = try list(entry.file.relativePath, root: root)
            let folder = MediaNameParser.parseTitle(entry.name)
            let (artist, title) = MediaNameParser.splitArtist(folder.title)
            add(files, title: title, artist: artist, year: folder.year)
            for sub in files where sub.isDirectory {
                let info = MediaNameParser.parseTitle(sub.name)
                // 多张碟的专辑（CD1、Disc 2）算在上一层，否则上一层就是歌手。
                let isDisc = sub.name.range(of: #"^(cd|disc|disk)\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
                let inside = try list(sub.file.relativePath, root: root)
                if isDisc { add(inside, title: title, artist: artist, year: folder.year) } else { add(inside, title: MediaNameParser.splitArtist(info.title).title, artist: artist ?? title, year: info.year) }
            }
        }
    }

    // MARK: 小工具

    struct Entry {
        var name: String
        var isDirectory: Bool
        var file: MediaFile
        var stem: String { (name as NSString).deletingPathExtension }
        var ext: String { isDirectory ? "" : (name as NSString).pathExtension.lowercased() }
    }

    /// 相对路径逐级拼出来，不从绝对路径里截：系统返回的 URL 可能已经解开符号链接，前缀对不上。
    private func list(_ relativeDir: String, root: URL) throws -> [Entry] {
        let dir = relativeDir.isEmpty ? root : root.appendingPathComponent(relativeDir, isDirectory: true)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isHiddenKey, .fileSizeKey, .contentModificationDateKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))
        } catch {
            try Self.checkRoot(root)
            let ns = error as NSError
            let posix = (ns.userInfo[NSUnderlyingErrorKey] as? NSError)?.code
            if ns.code == NSFileReadNoPermissionError || posix == Int(EPERM) || posix == Int(EACCES) {
                throw LibraryError.permissionDenied(path: dir.path)
            }
            throw LibraryError.unreadable(path: dir.path, reason: ns.localizedDescription)
        }
        return urls.compactMap { url in
            let name = url.lastPathComponent
            // exFAT 上 macOS 会留下 `._片名.mp4` 附属文件，扩展名也是 mp4，必须按名字排除。
            guard !name.hasPrefix(".") else { return nil }
            let v = try? url.resourceValues(forKeys: keys)
            if v?.isHidden == true { return nil }
            let relative = relativeDir.isEmpty ? name : relativeDir + "/" + name
            return Entry(name: name, isDirectory: v?.isDirectory ?? false,
                         file: MediaFile(relativePath: relative, size: Int64(v?.fileSize ?? 0), modified: v?.contentModificationDate ?? .distantPast))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func image(_ stems: [String], in files: [Entry]) -> MediaFile? {
        for stem in stems {
            if let hit = files.first(where: { !$0.isDirectory && imageExtensions.contains($0.ext) && $0.stem.lowercased() == stem.lowercased() }) { return hit.file }
        }
        return nil
    }

    private static func isExtra(_ stem: String) -> Bool {
        let s = stem.lowercased()
        return ["-trailer", "-sample", "-behindthescenes", "-deleted", "-featurette", "-interview", "-scene", "-short", "-extra"].contains { s.hasSuffix($0) }
    }

    private static func edition(of stem: String, folderName: String) -> String? {
        let s = stem.precomposedStringWithCanonicalMapping, f = folderName.precomposedStringWithCanonicalMapping
        let rest = s.hasPrefix(f) ? String(s.dropFirst(f.count)) : (MediaNameParser.parseTitle(s).suffix ?? (MediaNameParser.parseTitle(s).year == nil ? s : ""))
        let t = rest.trimmingCharacters(in: CharacterSet(charactersIn: " -–—_.[]"))
        return t.isEmpty ? nil : t
    }

    /// 进度按“片名 + 年份 + 季集”记录：改集名、补 tmdbid、换硬盘都不会丢进度。
    static func key(_ title: String, _ year: Int?) -> String {
        title.precomposedStringWithCanonicalMapping.lowercased() + (year.map { " (\($0))" } ?? "")
    }

    private static func unique(_ base: String, file: Entry, used: inout Set<String>) -> String {
        var id = base
        if used.contains(id) { id = base + "#" + file.stem.lowercased() }
        while used.contains(id) { id += "+" }
        used.insert(id)
        return id
    }

    private static func titleOrder(_ a: String, _ ay: Int?, _ b: String, _ by: Int?) -> Bool {
        let c = a.localizedStandardCompare(b)
        return c == .orderedSame ? (ay ?? 0) < (by ?? 0) : c == .orderedAscending
    }
}
