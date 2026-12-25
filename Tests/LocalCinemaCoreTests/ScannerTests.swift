import XCTest
@testable import LocalCinemaCore

final class ScannerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("LocalCinemaTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func touch(_ path: String, bytes: Int = 1) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
    }

    func testScansRealLayoutAndIgnoresAppleDoubleFiles() throws {
        let season = "电视剧/哈利·波特 (2026) [tmdbid-224377]/Season 01"
        try touch("\(season)/哈利·波特 S01E02 - 分院帽.mp4")
        try touch("\(season)/哈利·波特 S01E01 - 大难不死的男孩.mp4")
        try touch("\(season)/._哈利·波特 S01E01 - 大难不死的男孩.mp4")
        try touch("\(season)/.DS_Store")
        try touch("._电视剧")
        try touch("电影/._某电影 (2020)")
        try touch("电影/某电影 (2020)/某电影 (2020).mp4")
        try touch("电影/某电影 (2020)/._某电影 (2020).mp4")
        try touch("电影/某电影 (2020)/poster.jpg")
        try touch("电影/某电影 (2020)/某电影 (2020)-trailer.mp4")

        let library = try LibraryScanner().scan(root: root)

        XCTAssertEqual(library.series.map(\.title), ["哈利·波特"])
        XCTAssertEqual(library.series[0].tmdbID, 224377)
        XCTAssertEqual(library.series[0].seasons.map(\.number), [1])
        XCTAssertEqual(library.series[0].allEpisodes.map(\.title), ["大难不死的男孩", "分院帽"])
        XCTAssertEqual(library.series[0].allEpisodes.map(\.id), ["tv:哈利·波特 (2026):s1e1", "tv:哈利·波特 (2026):s1e2"])
        XCTAssertEqual(library.series[0].allEpisodes[0].file.relativePath, "\(season)/哈利·波特 S01E01 - 大难不死的男孩.mp4")
        XCTAssertEqual(library.movies.map(\.title), ["某电影"])
        XCTAssertEqual(library.movies[0].poster?.relativePath, "电影/某电影 (2020)/poster.jpg")
    }

    func testEmptyMovieFolderIsFine() throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("电影"), withIntermediateDirectories: true)
        XCTAssertTrue(try LibraryScanner().scan(root: root).isEmpty)
    }

    func testUnsupportedAndDuplicateFilesAreNotSilentlyLost() throws {
        try touch("电影/甲 (2001)/甲 (2001).mkv")
        try touch("电影/乙 (2002)/乙 (2002).mp4")
        try touch("电影/乙 (2002)/乙 (2002) - 导演剪辑版.mp4")
        try touch("电视剧/丙/丙 S01E01.mp4")
        try touch("电视剧/丙/Season 1/丙 S01E01.mp4")
        try touch("电视剧/丙/Season 1/花絮合集.mp4")
        let library = try LibraryScanner().scan(root: root)
        XCTAssertEqual(library.unsupportedFiles, ["电影/甲 (2001)/甲 (2001).mkv"])
        XCTAssertEqual(Set(library.movies.map(\.edition)), [nil, "导演剪辑版"])
        let episodes = library.series[0].allEpisodes
        XCTAssertEqual(episodes.count, 3)
        XCTAssertEqual(Set(episodes.map(\.id)).count, 3)
        XCTAssertNil(episodes.last?.number)
    }

    func testMissingRootReportsVolume() {
        XCTAssertThrowsError(try LibraryScanner().scan(root: URL(fileURLWithPath: "/Volumes/没插的硬盘-xyz/movie"))) {
            XCTAssertEqual($0 as? LibraryError, .notFound(path: "/Volumes/没插的硬盘-xyz/movie", volumeName: "没插的硬盘-xyz"))
        }
        let gone = root.appendingPathComponent("不存在")
        XCTAssertThrowsError(try LibraryScanner().scan(root: gone)) {
            XCTAssertEqual($0 as? LibraryError, .notFound(path: gone.path, volumeName: nil))
        }
    }

    func testFolderWithoutLibraryFolders() throws {
        try touch("照片/1.jpg")
        XCTAssertThrowsError(try LibraryScanner().scan(root: root)) { XCTAssertEqual($0 as? LibraryError, .notALibrary(path: root.path)) }
    }

    func testMusicLayouts() throws {
        try touch("音乐/Linkin Park - Meteora (2003)/09 - Linkin Park - Numb.flac")
        try touch("音乐/Linkin Park - Meteora (2003)/7. Faint.mp3")
        try touch("音乐/Linkin Park - Meteora (2003)/cover.jpg")
        try touch("音乐/赵雷/署前街少年/01 我记得.m4a")
        try touch("音乐/毛不易 - 平凡的一天.mp3")
        try touch("音乐/毛不易 - 消愁.ape")
        try touch("音乐/合辑/CD1/1-01 开场.mp3")
        let library = try LibraryScanner().scan(root: root)
        let byTitle = Dictionary(uniqueKeysWithValues: library.albums.map { ($0.title, $0) })
        XCTAssertEqual(Set(byTitle.keys), ["Meteora", "署前街少年", "平凡的一天", "合辑"])
        XCTAssertEqual(byTitle["Meteora"]?.artist, "Linkin Park")
        XCTAssertEqual(byTitle["Meteora"]?.year, 2003)
        XCTAssertEqual(byTitle["Meteora"]?.tracks.map(\.title), ["Faint", "Numb"])
        XCTAssertNotNil(byTitle["Meteora"]?.cover)
        XCTAssertEqual(byTitle["署前街少年"]?.artist, "赵雷")
        XCTAssertEqual(byTitle["署前街少年"]?.tracks.map(\.title), ["我记得"])
        XCTAssertEqual(byTitle["平凡的一天"]?.isSingle, true)
        XCTAssertEqual(byTitle["合辑"]?.tracks.map(\.title), ["开场"])
        XCTAssertEqual(library.unsupportedFiles, ["音乐/毛不易 - 消愁.ape"])
    }

    func testLibrarySavedByAnOlderVersionLoads() throws {
        let old = Data(#"{"movies": [], "series": [], "unsupportedFiles": [], "scannedAt": 0}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(Library.self, from: old).albums, [])
    }

    func testNextEpisode() throws {
        for p in ["Season 01/剧 S01E01.mp4", "Season 01/剧 S01E02 - 甲.mp4", "Season 01/剧 S01E02 - 乙.mp4", "Season 02/剧 S02E01.mp4", "Specials/剧 S00E01.mp4"] { try touch("电视剧/剧 (2020)/" + p) }
        let s = try LibraryScanner().scan(root: root).series[0]
        let order = s.watchOrder
        XCTAssertEqual(order.map(\.shortLabel), ["S1E1", "S1E2", "S1E2", "S2E1", "S0E1"])
        XCTAssertEqual(s.episode(after: order[0])?.id, order[1].id)
        XCTAssertEqual(s.episode(after: order[1])?.id, order[3].id, "同一集的另一个版本不算下一集")
        XCTAssertNil(s.episode(after: order[3]), "正片播完不自动跳到特别篇")
    }
}
