import Foundation

/// 片库里的一个视频文件。路径相对于片库根目录，换挂载点或换电脑后仍然有效。
public struct MediaFile: Codable, Hashable, Sendable {
    public var relativePath: String
    public var size: Int64
    public var modified: Date

    public init(relativePath: String, size: Int64, modified: Date) {
        self.relativePath = relativePath
        self.size = size
        self.modified = modified
    }

    public func url(in root: URL) -> URL { root.appendingPathComponent(relativePath) }
    public var fileExtension: String { (relativePath as NSString).pathExtension.lowercased() }

    /// 文件内容变了这个值就会变，用作缩略图和片源信息的缓存键。
    public var fingerprint: String { "\(relativePath)|\(size)|\(Int64(modified.timeIntervalSince1970))" }
}

public struct Movie: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var year: Int?
    /// 同一部电影有多个文件时，用来区分的版本名，例如“导演剪辑版”。
    public var edition: String?
    public var tmdbID: Int?
    public var file: MediaFile
    public var poster: MediaFile?
    public var backdrop: MediaFile?
    /// 透明底的片名艺术字。
    public var logo: MediaFile?
}

public struct Episode: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var season: Int
    /// 解析不出集号时为 nil，仍然会显示，排在该季最后。
    public var number: Int?
    /// 一个文件包含连续多集时的最后一集，例如 S01E01-E02。
    public var endNumber: Int?
    public var title: String?
    public var file: MediaFile
    public var thumbnail: MediaFile?

    public var numberLabel: String {
        guard let number else { return "其他" }
        if let endNumber, endNumber > number { return "第 \(number)–\(endNumber) 集" }
        return "第 \(number) 集"
    }

    /// 例如 “S1E2”，用在空间小的地方。
    public var shortLabel: String {
        guard let number else { return season == 0 ? "特别篇" : "S\(season)" }
        if let endNumber, endNumber > number { return "S\(season)E\(number)–\(endNumber)" }
        return "S\(season)E\(number)"
    }

    public var displayTitle: String { title ?? numberLabel }
}

public struct Season: Codable, Hashable, Identifiable, Sendable {
    public var number: Int
    public var episodes: [Episode]
    public var id: Int { number }
    public var displayName: String { number == 0 ? "特别篇" : "第 \(number) 季" }
}

public struct Series: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var year: Int?
    public var tmdbID: Int?
    public var seasons: [Season]
    public var poster: MediaFile?
    public var backdrop: MediaFile?
    public var logo: MediaFile?

    public var allEpisodes: [Episode] { seasons.flatMap(\.episodes) }

    /// 观看顺序：正片各季在前，特别篇在最后。
    public var watchOrder: [Episode] {
        seasons.filter { $0.number != 0 }.flatMap(\.episodes) + seasons.filter { $0.number == 0 }.flatMap(\.episodes)
    }

    /// 自动播放用的下一集。同一集的另一个版本不算下一集；正片播完不会自动跳到特别篇。
    public func episode(after episode: Episode) -> Episode? {
        let order = watchOrder
        guard let index = order.firstIndex(where: { $0.id == episode.id }) else { return nil }
        return order[(index + 1)...].first { next in
            if (next.season == 0) != (episode.season == 0) { return false }
            guard next.season == episode.season, let a = episode.endNumber ?? episode.number, let b = next.number else { return true }
            return b > a
        }
    }
}

public struct Track: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var file: MediaFile
}

/// 音乐文件夹里的一张专辑。零散放着的一首歌也算一张，只有一首。
public struct Album: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var artist: String?
    public var year: Int?
    public var tracks: [Track]
    public var cover: MediaFile?
    public var isSingle: Bool
}

public struct Library: Codable, Hashable, Sendable {
    public var movies: [Movie]
    public var series: [Series]
    public var albums: [Album]
    /// 是视频，但 macOS 自带的播放框架放不了的文件（例如 MKV），界面上会告诉用户有多少个。
    public var unsupportedFiles: [String]
    public var scannedAt: Date

    public init(movies: [Movie] = [], series: [Series] = [], albums: [Album] = [], unsupportedFiles: [String] = [], scannedAt: Date = Date()) {
        self.movies = movies
        self.series = series
        self.albums = albums
        self.unsupportedFiles = unsupportedFiles
        self.scannedAt = scannedAt
    }

    /// 旧版本存下的扫描结果里没有音乐，也要读得出来。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(movies: try c.decode([Movie].self, forKey: .movies), series: try c.decode([Series].self, forKey: .series), albums: try c.decodeIfPresent([Album].self, forKey: .albums) ?? [],
                  unsupportedFiles: try c.decode([String].self, forKey: .unsupportedFiles), scannedAt: try c.decode(Date.self, forKey: .scannedAt))
    }

    public var isEmpty: Bool { movies.isEmpty && series.isEmpty && albums.isEmpty }

    public func series(containing episodeID: String) -> Series? {
        series.first { $0.allEpisodes.contains { $0.id == episodeID } }
    }
}
