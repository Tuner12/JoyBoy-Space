import XCTest
@testable import LocalCinemaCore

final class CatalogTests: XCTestCase {
    private let file = MediaFile(relativePath: "a", size: 1, modified: .distantPast)

    private func movie(_ title: String, _ year: Int?, tmdb: Int? = nil) -> Movie { Movie(id: "movie:" + LibraryScanner.key(title, year), title: title, year: year, tmdbID: tmdb, file: file) }
    private func single(_ artist: String?, _ song: String) -> Album {
        Album(id: "album:\(artist ?? "") - \(song)".lowercased(), title: song, artist: artist, tracks: [Track(id: song, title: song, file: file)], isSingle: true)
    }

    private let yiyi = CatalogEntry(id: "movie:一一 (2000)", kind: .movie, category: .movie, group: "华语电影", title: "一一", year: 2000, favorite: true, makers: ["杨德昌"], cast: ["吴念真"], genres: ["剧情"], aliases: ["Yi Yi"], tmdbID: 25538)
    private let mood = CatalogEntry(id: "movie:花样年华 (2000)", kind: .movie, category: .movie, group: "华语电影", title: "花样年华", year: 2000, favorite: true, makers: ["王家卫"], cast: ["梁朝伟", "张曼玉"], aliases: ["In the Mood for Love"])
    private let keion = CatalogEntry(id: "tv:轻音少女 (2009)", kind: .series, category: .anime, group: "动漫", title: "轻音少女", year: 2009, favorite: true, makers: ["山田尚子"], aliases: ["K-ON!", "けいおん!"])
    private let meteora = CatalogEntry(id: "album:linkin park - meteora", kind: .album, category: .music, group: "音乐", title: "Meteora", year: 2003, favorite: true, makers: ["Linkin Park"], songs: ["Numb"], tracks: ["Faint", "Numb"])
    private var catalog: [CatalogEntry] { [yiyi, mood, keion, meteora] }

    func testFilesTakeOverTheirPoster() {
        let library = Library(movies: [movie("In the Mood for Love", 2001), movie("一一 修复版", nil, tmdb: 25538), movie("没在片单里", 2020)])
        let items = Shelf.items(library: library, catalog: catalog)
        XCTAssertEqual(items.map(\.title), ["In the Mood for Love", "一一 修复版", "没在片单里", "轻音少女", "Meteora"])
        XCTAssertEqual(items.map(\.isPlayable), [true, true, true, false, false])
        XCTAssertEqual(items[0].entry?.id, mood.id, "外文名和差一年的年份也要认得出来")
        XCTAssertEqual(items[1].entry?.id, yiyi.id, "有 TMDB 编号时只看编号")
        XCTAssertNil(items[2].entry)
    }

    func testSameNameDifferentFilmIsNotMixedUp() {
        let library = Library(movies: [movie("一一", 2015), movie("一一", 2000, tmdb: 999)])
        XCTAssertEqual(Shelf.items(library: library, catalog: [yiyi]).filter { $0.entry != nil }.map(\.isPlayable), [false])
    }

    func testAnimeInTheTVFolderStaysAnime() throws {
        let series = Series(id: "tv:轻音少女 (2009)", title: "轻音少女", year: 2009, seasons: [Season(number: 1, episodes: [Episode(id: "e", season: 1, number: 1, file: file)])])
        let item = try XCTUnwrap(Shelf.items(library: Library(series: [series]), catalog: catalog).first)
        XCTAssertEqual(item.category, .anime)
        XCTAssertEqual(item.id, keion.id, "id 相同，图片和进度才接得上")
    }

    func testLooseSongsGatherUnderTheirAlbum() {
        let items = Shelf.items(library: Library(albums: [single("LINKIN PARK", "Numb"), single("Linkin Park", "Faint"), single("别人", "Numb"), single(nil, "Numb")]), catalog: [meteora])
        XCTAssertEqual(items.count, 3)
        guard case .album(let a) = items[0].content else { return XCTFail() }
        XCTAssertEqual(a.tracks.map(\.title), ["Numb", "Faint"])
        XCTAssertEqual(items[0].id, meteora.id)
        XCTAssertEqual(items[0].title, "Meteora")
    }

    func testPicksMixCategoriesAndPutPlayableFirst() {
        let items = Shelf.items(library: Library(movies: [movie("家庭录像", 2024)]), catalog: catalog)
        XCTAssertEqual(Shelf.picks(items).map(\.title), ["家庭录像", "一一", "轻音少女", "花样年华"])
        XCTAssertEqual(Shelf.picks(items, limit: 2).count, 2)
    }

    func testSearch() {
        let index = SearchIndex(Shelf.items(library: Library(), catalog: catalog))
        func titles(_ q: String) -> [String] { index.search(q).map(\.title) }
        XCTAssertEqual(titles("花样"), ["花样年华"])
        XCTAssertEqual(titles("花樣年華"), ["花样年华"], "繁体也能搜")
        XCTAssertEqual(titles("hynh"), ["花样年华"], "拼音首字母")
        XCTAssertEqual(titles("huayang"), ["花样年华"])
        XCTAssertEqual(titles("k-on"), ["轻音少女"])
        XCTAssertEqual(titles("梁朝伟"), ["花样年华"])
        XCTAssertEqual(titles("王家卫 2000"), ["花样年华"], "几个词要同时符合")
        XCTAssertEqual(titles("王家卫 杨德昌"), [])
        XCTAssertEqual(titles("numb"), ["Meteora"], "按歌名找到专辑")
        XCTAssertEqual(titles("  "), [])
        XCTAssertEqual(titles("！"), [])
    }

    func testRelatedPutsSameDirectorFirst() {
        let another = CatalogEntry(id: "movie:麻将 (1996)", kind: .movie, category: .movie, group: "华语电影", title: "麻将", year: 1996, makers: ["杨德昌"])
        let items = Shelf.items(library: Library(), catalog: catalog + [another])
        XCTAssertEqual(Shelf.related(to: items[0], in: items).map(\.title), ["麻将", "花样年华"])
    }

    func testRelatedThenSharedActorsThenSimilar() {
        func film(_ title: String, _ year: Int, _ maker: String, _ cast: [String] = [], _ genres: [String] = ["剧情"], group: String = "华语电影") -> CatalogEntry {
            CatalogEntry(id: "movie:\(title) (\(year))", kind: .movie, category: .movie, group: group, title: title, year: year, makers: [maker], cast: cast, genres: genres)
        }
        let all = [film("甲", 2000, "张", ["李"], ["剧情", "武侠"]), film("远", 1950, "一"), film("外", 2000, "二", group: "欧美电影"), film("近", 2001, "三"),
                   film("武", 1980, "四", [], ["武侠"]), film("演", 1970, "五", ["李"]), film("导", 1960, "张")]
        let items = Shelf.items(library: Library(), catalog: all)
        XCTAssertEqual(Shelf.related(to: items[0], in: items).map(\.title), ["导", "演", "武", "近", "远", "外"])
    }

    func testCatalogFileWithOnlyRequiredFieldsLoads() throws {
        let data = Data(#"[{"id": "movie:甲", "kind": "movie", "category": "电影", "title": "甲", "imdbID": "tt1"}]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([CatalogEntry].self, from: data), [CatalogEntry(id: "movie:甲", kind: .movie, category: .movie, title: "甲")])
    }
}
