import XCTest
@testable import LocalCinemaCore

final class ParserTests: XCTestCase {
    func testTitleFolders() {
        typealias T = MediaNameParser.TitleInfo
        let cases: [(String, T)] = [
            ("哈利·波特 (2026) [tmdbid-224377]", T(title: "哈利·波特", year: 2026, tmdbID: 224377)),
            ("流浪地球 (2019)", T(title: "流浪地球", year: 2019)),
            ("流浪地球（2019）", T(title: "流浪地球", year: 2019)),
            ("2012 (2009)", T(title: "2012", year: 2009)),
            ("2012", T(title: "2012")),
            ("Blade Runner 2049 (2017) {tmdb-335984}", T(title: "Blade Runner 2049", year: 2017, tmdbID: 335984)),
            ("(500) Days of Summer (2009)", T(title: "(500) Days of Summer", year: 2009)),
            ("银翼杀手 (1982) - 最终剪辑版", T(title: "银翼杀手", year: 1982, suffix: "最终剪辑版")),
            ("没有年份的片子", T(title: "没有年份的片子")),
            ("片名 (2020) [imdbid-tt1234567]", T(title: "片名", year: 2020)),
        ]
        for (name, expected) in cases { XCTAssertEqual(MediaNameParser.parseTitle(name), expected, name) }
    }

    func testEpisodeNames() {
        typealias E = MediaNameParser.EpisodeInfo
        let cases: [(String, E?)] = [
            ("哈利·波特 S01E01 - 大难不死的男孩", E(season: 1, number: 1, title: "大难不死的男孩")),
            ("哈利·波特 S01E02 - 分院帽", E(season: 1, number: 2, title: "分院帽")),
            ("剧名 s02e10", E(season: 2, number: 10)),
            ("剧名 S01E01-E02 - 上下集", E(season: 1, number: 1, endNumber: 2, title: "上下集")),
            ("Show.S03E07.The.One", E(season: 3, number: 7, title: "The.One")),
            ("剧名 1x02 - 标题", E(season: 1, number: 2, title: "标题")),
            ("剧名 第十二集 决战", E(season: nil, number: 12, title: "决战")),
            ("剧名 第二季 第3集", E(season: 2, number: 3)),
            ("剧名 E05", E(season: nil, number: 5)),
            ("剧名 S00E01 - 幕后", E(season: 0, number: 1, title: "幕后")),
            ("剧名 1920x1080", nil),
            ("花絮", nil),
        ]
        for (name, expected) in cases { XCTAssertEqual(MediaNameParser.parseEpisode(name), expected, name) }
    }

    func testSeasonFolders() {
        let cases: [(String, Int?)] = [("Season 01", 1), ("season 2", 2), ("S03", 3), ("第一季", 1), ("第 12 季", 12), ("第二十一季", 21), ("Specials", 0), ("特别篇", 0), ("花絮", nil), ("Subs", nil)]
        for (name, expected) in cases { XCTAssertEqual(MediaNameParser.parseSeasonFolder(name), expected, name) }
    }
}
