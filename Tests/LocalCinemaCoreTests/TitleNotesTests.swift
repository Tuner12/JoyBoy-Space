import XCTest
@testable import LocalCinemaCore

final class TitleNotesTests: XCTestCase {
    func testOldNotesFileStillLoads() throws {
        let old = Data(#"{"tv:片子 (2026)": {"overview": "简介", "genres": "奇幻"}}"#.utf8)
        let notes = try JSONDecoder().decode([String: TitleNotes].self, from: old)
        XCTAssertEqual(notes["tv:片子 (2026)"], TitleNotes(overview: "简介", genres: "奇幻"))
    }

    func testUnknownJobDoesNotBreakTheFile() throws {
        let data = Data(#"{"cast": [{"name": "甲", "jobs": ["conductor"]}, {"name": "乙", "role": "Harry", "jobs": ["actor"]}]}"#.utf8)
        let cast = try XCTUnwrap(JSONDecoder().decode(TitleNotes.self, from: data).cast)
        XCTAssertEqual(cast.map(\.caption), ["剧组", "Harry"])
        XCTAssertEqual(Person(name: "丙", jobs: [.creator, .writer]).caption, "主创、编剧")
    }

    func testRatingsListOnlyWhatExists() {
        let r = Ratings(community: 7.19999980926514, rottenTomatoes: 92)
        XCTAssertEqual(r.entries.map { "\($0.source) \($0.score)" }, ["烂番茄 92%", "社区评分 7.2"])
        XCTAssertTrue(Ratings().isEmpty)
        XCTAssertFalse(TitleNotes(ratings: r).isEmpty)
        XCTAssertTrue(TitleNotes(ratings: Ratings(), cast: []).isEmpty)
    }

    func testParseHandTypedScores() {
        XCTAssertEqual(Ratings.parse(" 8.7 ", max: 10), 8.7)
        XCTAssertEqual(Ratings.parse("8.7/10", max: 10), 8.7)
        XCTAssertEqual(Ratings.parse("92%", max: 100), 92)
        XCTAssertNil(Ratings.parse("87", max: 10))
        XCTAssertNil(Ratings.parse("", max: 10))
        XCTAssertNil(Ratings.parse("暂无", max: 10))
    }
}
