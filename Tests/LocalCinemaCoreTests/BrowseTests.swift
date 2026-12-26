import XCTest
@testable import LocalCinemaCore

final class SearchOutcomeTests: XCTestCase {
    private func film(_ title: String, _ year: Int? = nil, by makers: [String] = [], cast: [String] = [], aliases: [String] = [], category: LocalCinemaCore.Category = .movie, songs: [String] = []) -> CatalogEntry {
        CatalogEntry(id: "\(category.rawValue):\(title)", kind: category == .music ? .album : .movie, category: category, title: title, year: year, makers: makers, cast: cast, aliases: aliases, songs: songs)
    }
    private var index: SearchIndex {
        SearchIndex(Shelf.items(library: Library(), catalog: [
            film("花样年华", 2000, by: ["王家卫"], cast: ["梁朝伟", "张曼玉"], aliases: ["In the Mood for Love"]),
            film("重庆森林", 1994, by: ["王家卫"], cast: ["梁朝伟", "王菲"]),
            film("悲情城市", 1989, by: ["侯孝贤"], cast: ["梁朝伟"]),
            film("一一", 2000, by: ["杨德昌"]),
            film("龙珠", 1986, by: ["鸟山明"], category: .anime), film("龙珠 Z", 1989, by: ["鸟山明"], category: .anime),
            film("世界", 2004, by: ["贾樟柯"], aliases: ["The World"]),
            film("The Eminem Show", 2002, by: ["Eminem"], category: .music), film("Curtain Call", 2005, by: ["Eminem"], category: .music, songs: ["Stan"]),
            film("American Idiot", 2004, by: ["Green Day"], category: .music), film("绿皮书", 2018, aliases: ["Green Book"]),
        ]))
    }
    private func best(_ q: String) -> String? { index.find(q).best?.title }
    private func person(_ q: String) -> String? { index.find(q).person }

    func testClearTitleBecomesTheHeadline() {
        XCTAssertEqual(best("花样年华"), "花样年华")
        XCTAssertEqual(best("花样"), "花样年华")
        XCTAssertEqual(best("hynh"), "花样年华")
        XCTAssertEqual(best("hua yang"), "花样年华", "拼音中间打了空格")
        XCTAssertEqual(best("in the mood"), "花样年华")
        XCTAssertEqual(best("龙珠"), "龙珠", "正好同名的优先，续作排在下面")
        XCTAssertEqual(index.find("龙珠").sections.map { $0.items.map(\.title) }, [["龙珠 Z"]])
        XCTAssertEqual(best("green"), "绿皮书", "片名开头对得上，胜过歌手名")
        XCTAssertEqual(best("stan"), "Curtain Call", "只有一个结果时就是它")
        XCTAssertEqual(best("王家卫 2000"), "花样年华")
    }

    func testVagueWordsHaveNoHeadline() {
        XCTAssertNil(best("龙"), "两部都以它开头")
        XCTAssertNil(best("2000"))
        XCTAssertNil(best("不存在"))
        XCTAssertNil(best(" "))
        XCTAssertTrue(index.find("不存在").items.isEmpty)
        let twins = SearchIndex(Shelf.items(library: Library(), catalog: [film("一一", 2000), film("一一", 2015, category: .series)]))
        XCTAssertNil(twins.find("一一").best, "同名的有两部")
        XCTAssertEqual(twins.find("一一").items.count, 2)
    }

    func testPersonNameBecomesTheTitle() {
        XCTAssertEqual(person("王家卫"), "王家卫")
        XCTAssertNil(best("王家卫"))
        XCTAssertEqual(index.find("王家卫").items.map(\.title), ["花样年华", "重庆森林"])
        XCTAssertEqual(person("梁朝"), "梁朝伟", "只打了一半也写全名")
        XCTAssertEqual(person("wjw"), "王家卫")
        XCTAssertEqual(person("EMINEM"), "Eminem", "专辑名里带着歌手名时仍算找人")
        XCTAssertEqual(person("green day"), "Green Day")
        XCTAssertEqual(person("杨德昌"), "杨德昌", "只有一部作品也一样")
        XCTAssertNil(person("王"), "姓王的不止一个")
        XCTAssertNil(person("花样年华"))
    }

    func testSectionsPutTheMostRelevantCategoryFirst() {
        XCTAssertEqual(index.find("green").sections.map(\.category), [.music])
        XCTAssertEqual(index.find("2004").sections.map(\.category), [.movie, .music])
    }
}

final class ShelfSortTests: XCTestCase {
    private func item(_ title: String, _ year: Int? = nil) -> ShelfItem { ShelfItem(entry: CatalogEntry(id: title, kind: .movie, category: .movie, title: title, year: year)) }
    private func titles(_ items: [ShelfItem]) -> [String] { items.map(\.title) }

    func testYearAndRatingPutMissingLastAndKeepOrder() {
        let items = [item("甲", 1994), item("乙"), item("丙", 2020), item("丁", 1994)]
        XCTAssertEqual(titles(ShelfSort.year.sorted(items, facts: [:])), ["丙", "甲", "丁", "乙"])
        XCTAssertEqual(titles(ShelfSort.rating.sorted(items, facts: ["丁": .init(rating: 9), "乙": .init(rating: 7.5)])), ["丁", "乙", "甲", "丙"])
        XCTAssertEqual(titles(ShelfSort.standard.sorted(items, facts: [:])), ["甲", "乙", "丙", "丁"])
    }

    func testTitlesFollowPinyin() {
        let items = ["一一", "Zodiac", "花样年华", "10 层", "阿飞正传", "“九品芝麻官”", "2 层", "重庆森林", "Avatar"].map { item($0) }
        XCTAssertEqual(titles(ShelfSort.title.sorted(items, facts: [:])), ["2 层", "10 层", "阿飞正传", "重庆森林", "花样年华", "“九品芝麻官”", "一一", "Avatar", "Zodiac"])
    }

    func testRecentlyMarkedFirst() {
        let items = [item("甲"), item("乙"), item("丙")]
        let facts: [String: ShelfSort.Facts] = ["乙": .init(markedAt: Date(timeIntervalSince1970: 10)), "丙": .init(markedAt: Date(timeIntervalSince1970: 20))]
        XCTAssertEqual(titles(ShelfSort.marked.sorted(items, facts: facts)), ["丙", "乙", "甲"])
    }

    func testOnlyOffersSortsWithData() {
        let items = [item("甲", 1994), item("乙", 1995)]
        XCTAssertEqual(ShelfSort.available(for: items, facts: [:]), [.standard, .year, .title])
        XCTAssertEqual(ShelfSort.available(for: items, facts: ["甲": .init(rating: 8, markedAt: Date()), "乙": .init(rating: 7)]), ShelfSort.allCases)
        XCTAssertEqual(ShelfSort.available(for: [item("甲", 1994), item("乙", 1994)], facts: [:]), [.standard, .title])
    }

    func testChangedAtFollowsMarksAndPlayback() {
        func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n) }
        let film = item("甲")
        XCTAssertNil(WatchState.changedAt(film, progress: [:], mark: nil))
        XCTAssertEqual(WatchState.changedAt(film, progress: [:], mark: WatchMark(status: .want, updatedAt: day(5))), day(5))
        XCTAssertNil(WatchState.changedAt(film, progress: [:], mark: WatchMark(status: nil, updatedAt: day(5))), "取消了标记")
        let file = MediaFile(relativePath: "a", size: 1, modified: .distantPast)
        let owned = ShelfItem(id: "m", entry: nil, content: .movie(Movie(id: "m", title: "甲", file: file)), category: .movie, title: "甲", year: nil)
        let seen = ["m": WatchProgress(position: 60, duration: 100, watched: false, updatedAt: day(8))]
        XCTAssertEqual(WatchState.changedAt(owned, progress: seen, mark: WatchMark(status: .want, updatedAt: day(5))), day(8))
        XCTAssertEqual(WatchState.changedAt(owned, progress: seen, mark: nil), day(8))
    }

    func testOverallRating() {
        XCTAssertEqual(Ratings(community: 7, imdb: 8).overall, 8)
        XCTAssertEqual(Ratings(rottenTomatoes: 85).overall, 8.5)
        XCTAssertNil(Ratings().overall)
    }
}

final class BrowseMemoryTests: XCTestCase {
    func testRecentSearchesAreShortAndUnique() {
        var memory = BrowseMemory()
        for i in 1...10 { memory.remember("词\(i)") }
        XCTAssertEqual(memory.searches.count, BrowseMemory.limit)
        XCTAssertEqual(memory.searches.first, "词10")
        memory.remember("  Green   Day ")
        memory.remember("词9")
        memory.remember("green day")
        XCTAssertEqual(memory.searches.prefix(3), ["green day", "词9", "词10"])
        memory.remember("  ")
        memory.remember("！")
        XCTAssertEqual(memory.searches.count, BrowseMemory.limit)
        memory.forget("词9")
        XCTAssertFalse(memory.searches.contains("词9"))
        memory.forgetAll()
        XCTAssertEqual(memory.searches, [])
    }

    func testSortIsRememberedPerCategory() throws {
        var memory = BrowseMemory()
        memory[sort: .movie] = .rating
        memory.remember("王家卫")
        let copy = try JSONDecoder().decode(BrowseMemory.self, from: JSONEncoder().encode(memory))
        XCTAssertEqual(copy, memory)
        XCTAssertEqual(copy[sort: .movie], .rating)
        XCTAssertEqual(copy[sort: .anime], .standard)
    }

    func testUnknownSortDoesNotLoseTheRest() throws {
        let memory = try JSONDecoder().decode(BrowseMemory.self, from: Data(#"{"sorts": {"电影": "票房", "剧集": "年份"}, "searches": ["甲"]}"#.utf8))
        XCTAssertEqual(memory[sort: .movie], .standard)
        XCTAssertEqual(memory[sort: .series], .year)
        XCTAssertEqual(memory.searches, ["甲"])
    }
}

final class PosterLayoutTests: XCTestCase {
    private func layout(_ counts: [Int], width: Double = 1208, room: Double = 650, square: Bool = false) -> PosterLayout {
        PosterLayout(blocks: counts.map { .init(isTitled: counts.count > 1, count: $0, isSquare: square) }, width: width, room: room)
    }

    func testFullWallKeepsTheUsualSize() {
        let wall = layout([45, 7])
        XCTAssertEqual(wall.columns, 7)
        XCTAssertFalse(wall.isLarge)
        XCTAssertEqual(wall.spots.count, 52)
        XCTAssertEqual(wall.spots[6].x + wall.cardWidth, 1208, accuracy: 0.01, "右边对齐")
        XCTAssertEqual(wall.spots[7].x, 0)
        XCTAssertGreaterThan(wall.titles[1], wall.spots[44].y + wall.spots[44].height)
        XCTAssertEqual(wall.height, wall.spots[51].y + wall.spots[51].height, accuracy: 0.01)
    }

    func testFewResultsGetLargerPosters() {
        for count in 1...5 {
            let few = layout([count])
            XCTAssertTrue(few.isLarge, "\(count)")
            XCTAssertGreaterThan(few.cardWidth, 200)
            XCTAssertLessThanOrEqual(few.cardWidth, PosterLayout.largest)
            XCTAssertLessThanOrEqual(few.height, 650)
            XCTAssertEqual(Set(few.spots.map(\.y)), [0], "排在一行里")
        }
    }

    func testLargePostersStillFitTheWindow() {
        for (width, room) in [(828.0, 430.0), (1208, 650), (1808, 890)] {
            for count in 1...60 {
                let l = layout([count], width: width, room: room)
                if l.isLarge { XCTAssertLessThanOrEqual(l.height, room) }
                XCTAssertLessThanOrEqual((l.spots.map(\.x).max() ?? 0) + l.cardWidth, width + 0.01)
            }
        }
    }

    func testEmptyAndTinyWindows() {
        XCTAssertEqual(layout([]).height, 0)
        XCTAssertEqual(layout([0]).spots, [])
        XCTAssertEqual(layout([3], width: 100).columns, 1)
        XCTAssertEqual(layout([3], width: 0).columns, 1)
    }
}
