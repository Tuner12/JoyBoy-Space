import Foundation

/// 片单里的一条：有海报和资料，硬盘上不一定有文件。由 scripts/build-catalog.py 生成，软件只读。
public struct CatalogEntry: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case movie, series, album }

    /// 和扫描出来的 id 用同一套规则，所以文件放进片库后，图片和资料会自动接上。
    public var id: String
    public var kind: Kind
    public var category: Category
    public var group: String
    public var title: String
    public var year: Int?
    public var favorite: Bool
    /// 导演、主创、原作，或者歌手。
    public var makers: [String]
    public var cast: [String]
    public var studio: String?
    public var genres: [String]
    public var overview: String?
    /// 外文名，用来搜索和认文件。
    public var aliases: [String]
    public var songs: [String]
    public var tracks: [String]
    public var imdb: Double?
    public var tmdbID: Int?
    public var minutes: Int?
    /// 片名用哪种字体、什么颜色；写“官方”表示官方艺术字上已经是中文。
    public var titleFont: String?
    public var titleColor: String?

    public init(id: String, kind: Kind, category: Category, group: String = "", title: String, year: Int? = nil, favorite: Bool = false, makers: [String] = [], cast: [String] = [],
                studio: String? = nil, genres: [String] = [], overview: String? = nil, aliases: [String] = [], songs: [String] = [], tracks: [String] = [], imdb: Double? = nil, tmdbID: Int? = nil, minutes: Int? = nil) {
        self.id = id; self.kind = kind; self.category = category; self.group = group; self.title = title; self.year = year; self.favorite = favorite
        self.makers = makers; self.cast = cast; self.studio = studio; self.genres = genres; self.overview = overview; self.aliases = aliases
        self.songs = songs; self.tracks = tracks; self.imdb = imdb; self.tmdbID = tmdbID; self.minutes = minutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list(_ key: CodingKeys) throws -> [String] { try c.decodeIfPresent([String].self, forKey: key) ?? [] }
        self.init(id: try c.decode(String.self, forKey: .id), kind: try c.decode(Kind.self, forKey: .kind), category: try c.decode(Category.self, forKey: .category),
                  group: try c.decodeIfPresent(String.self, forKey: .group) ?? "", title: try c.decode(String.self, forKey: .title), year: try c.decodeIfPresent(Int.self, forKey: .year),
                  favorite: try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false, makers: try list(.makers), cast: try list(.cast), studio: try c.decodeIfPresent(String.self, forKey: .studio),
                  genres: try list(.genres), overview: try c.decodeIfPresent(String.self, forKey: .overview), aliases: try list(.aliases), songs: try list(.songs), tracks: try list(.tracks),
                  imdb: try c.decodeIfPresent(Double.self, forKey: .imdb), tmdbID: try c.decodeIfPresent(Int.self, forKey: .tmdbID), minutes: try c.decodeIfPresent(Int.self, forKey: .minutes))
        titleFont = try c.decodeIfPresent(String.self, forKey: .titleFont)
        titleColor = try c.decodeIfPresent(String.self, forKey: .titleColor)
    }

    /// 扫描到的这部片子是不是这一条。两边都有 TMDB 编号就只看编号，否则比片名和年份。
    func matches(title other: String, year otherYear: Int?, tmdbID otherID: Int?) -> Bool {
        if let tmdbID, let otherID { return tmdbID == otherID }
        if let year, let otherYear, abs(year - otherYear) > 1 { return false }
        let name = SearchText.plain(other)
        return !name.isEmpty && ([title] + aliases).contains { SearchText.plain($0) == name }
    }

    /// 是不是这张专辑，或者这张专辑里的一首歌。
    func matches(_ album: Album) -> Bool {
        guard kind == .album, let artist = album.artist, makers.contains(where: { Self.sameArtist($0, artist) }) else { return false }
        let name = SearchText.plain(album.title)
        if ([title] + aliases).contains(where: { SearchText.plain($0) == name }) { return true }
        return album.isSingle && (songs + tracks).contains { SearchText.plain($0) == name }
    }

    private static func sameArtist(_ a: String, _ b: String) -> Bool {
        let a = SearchText.plain(a), b = SearchText.plain(b)
        return !a.isEmpty && !b.isEmpty && (a == b || a.contains(b) || b.contains(a))
    }
}

public enum Category: String, Codable, CaseIterable, Hashable, Sendable {
    case movie = "电影", series = "剧集", anime = "动漫", music = "音乐"
}

/// 界面上的一张海报：片单里的一条、硬盘上的一部，或者两者对上号之后合成的一项。
public struct ShelfItem: Identifiable, Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        case movie(Movie), series(Series), album(Album)
        /// 还没有文件，只有海报和资料。
        case none
    }

    public var id: String
    public var entry: CatalogEntry?
    public var content: Content
    public var category: Category
    public var title: String
    public var year: Int?
    public var isFavorite: Bool

    public var isPlayable: Bool { content != .none }
    public var artist: String? {
        if case .album(let a) = content, let artist = a.artist { return artist }
        return category == .music ? entry?.makers.first : nil
    }

    init(entry: CatalogEntry) {
        self.init(id: entry.id, entry: entry, content: .none, category: entry.category, title: entry.title, year: entry.year)
    }

    init(id: String, entry: CatalogEntry?, content: Content, category: Category, title: String, year: Int?) {
        self.id = id; self.entry = entry; self.content = content; self.category = entry?.category ?? category
        self.title = title; self.year = year ?? entry?.year; self.isFavorite = entry?.favorite == true
    }
}

public enum Shelf {
    /// 把片单和硬盘上的文件对上号。有文件的排在前面，其余保持片单里的顺序。
    /// `favorites` 是用户在软件里点过的，优先于片单里写的。
    public static func items(library: Library, catalog: [CatalogEntry], favorites: [String: Bool]) -> [ShelfItem] {
        items(library: library, catalog: catalog).map { item in
            var item = item
            item.isFavorite = favorites[item.id] ?? item.isFavorite
            return item
        }
    }

    public static func items(library: Library, catalog: [CatalogEntry]) -> [ShelfItem] {
        var used = Set<String>()
        func entry(_ kind: CatalogEntry.Kind, _ test: (CatalogEntry) -> Bool) -> CatalogEntry? {
            let hit = catalog.first { $0.kind == kind && test($0) }
            if let hit { used.insert(hit.id) }
            return hit
        }

        var ready: [ShelfItem] = []
        for s in library.series {
            let e = entry(.series) { $0.matches(title: s.title, year: s.year, tmdbID: s.tmdbID) }
            ready.append(ShelfItem(id: s.id, entry: e, content: .series(s), category: .series, title: s.title, year: s.year))
        }
        for m in library.movies {
            let e = entry(.movie) { $0.matches(title: m.title, year: m.year, tmdbID: m.tmdbID) }
            ready.append(ShelfItem(id: m.id, entry: e, content: .movie(m), category: .movie, title: m.title, year: m.year))
        }
        // 零散的单曲如果属于片单里的同一张专辑，就合成一项。
        var merged: [String: Int] = [:]
        for a in library.albums {
            guard let e = entry(.album, { $0.matches(a) }) else {
                ready.append(ShelfItem(id: a.id, entry: nil, content: .album(a), category: .music, title: a.title, year: a.year))
                continue
            }
            if let index = merged[e.id], case .album(var whole) = ready[index].content {
                whole.tracks += a.tracks
                whole.cover = whole.cover ?? a.cover
                ready[index].content = .album(whole)
            } else {
                var whole = a
                whole.title = e.title
                merged[e.id] = ready.count
                ready.append(ShelfItem(id: e.id, entry: e, content: .album(whole), category: .music, title: e.title, year: a.year))
            }
        }
        return ready + catalog.filter { !used.contains($0.id) }.map(ShelfItem.init(entry:))
    }

    /// 首页第一排：有文件的在最前，收藏按电影、剧集、动漫轮着排，不会一整排都是同一类。
    public static func picks(_ items: [ShelfItem], limit: Int = 48) -> [ShelfItem] {
        let films = items.filter { $0.category != .music }
        let ready = films.filter(\.isPlayable)
        var queues = [Category.movie, .series, .anime].map { c in films.filter { $0.category == c && !$0.isPlayable && $0.isFavorite }[...] }
        var mixed: [ShelfItem] = []
        while queues.contains(where: { !$0.isEmpty }) {
            for i in queues.indices { if let next = queues[i].popFirst() { mixed.append(next) } }
        }
        return ready + mixed.prefix(max(0, limit - ready.count))
    }

    /// 详情页下面的“更多”：同一位导演或歌手的在前，再补同一组的。
    public static func related(to item: ShelfItem, in items: [ShelfItem], limit: Int = 24) -> [ShelfItem] {
        guard let e = item.entry else { return [] }
        let others = items.filter { $0.id != item.id && $0.entry != nil }
        let makers = Set(e.makers), genres = Set(e.genres)
        let same = others.filter { !makers.isDisjoint(with: $0.entry!.makers) }
        let sameIDs = Set(same.map(\.id))
        let near = others.filter { !sameIDs.contains($0.id) && $0.category == item.category && $0.entry!.group == e.group }
            .enumerated().sorted { a, b in
                let x = genres.intersection(a.element.entry!.genres).count, y = genres.intersection(b.element.entry!.genres).count
                return x != y ? x > y : a.offset < b.offset
            }.map(\.element)
        return Array((same + near).prefix(limit))
    }
}
