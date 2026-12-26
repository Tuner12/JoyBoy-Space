import XCTest
@testable import LocalCinemaCore

final class PlayerKeymapTests: XCTestCase {
    private func action(_ code: UInt16, shift: Bool = false, option: Bool = false) -> PlayerAction? { PlayerKeymap.action(keyCode: code, shift: shift, option: option) }

    func testModifiersMakeStepsFinerOrLarger() {
        XCTAssertEqual(action(123), .skip(-10, every: 0.1))
        XCTAssertEqual(action(123, option: true), .skip(-3, every: 0.15))
        XCTAssertEqual(action(123, shift: true), .skip(-60, every: 0.25))
        XCTAssertEqual(action(124, option: true), .skip(3, every: 0.15))
        XCTAssertEqual(action(124, shift: true), .skip(60, every: 0.25))
        XCTAssertEqual(action(126), .volume(0.05, every: 0.1))
        XCTAssertEqual(action(125, option: true), .volume(-0.01, every: 0.05))
    }

    func testLettersMirrorTheArrowsAndSpace() {
        XCTAssertEqual(action(40), action(49))
        XCTAssertEqual(action(38), action(123))
        XCTAssertEqual(action(37), action(124))
        XCTAssertEqual(action(124), .forwardOrBoost)
    }

    func testPIsSmallWindowAndShiftPIsPreviousEpisode() {
        XCTAssertEqual(action(35), .smallWindow)
        XCTAssertEqual(action(34), .smallWindow)
        XCTAssertEqual(action(35, shift: true), .previous)
        XCTAssertEqual(action(45), .next)
        XCTAssertEqual(action(45, shift: true), .next)
    }

    func testDigitsJumpByTenths() {
        XCTAssertEqual(action(29), .jump(toFraction: 0))
        XCTAssertEqual(action(18), .jump(toFraction: 0.1))
        XCTAssertEqual(action(23), .jump(toFraction: 0.5))
        XCTAssertEqual(action(25), .jump(toFraction: 0.9))
        XCTAssertEqual(action(92), .jump(toFraction: 0.9))
    }

    func testUnusedLettersAreSwallowedButFunctionKeysAreNot() {
        XCTAssertEqual(action(12), .ignored)
        XCTAssertNil(action(122)) // F1
        XCTAssertNil(action(48)) // Tab
    }

    func testOnlySteppingKeysRepeat() {
        XCTAssertEqual(action(43)?.repeatInterval, 0.1)
        XCTAssertNil(action(49)?.repeatInterval)
        XCTAssertNil(action(124)?.repeatInterval)
        XCTAssertNil(action(51)?.repeatInterval)
    }

    func testPreviousEpisode() {
        func episode(_ season: Int, _ number: Int?, _ name: String = "", end: Int? = nil) -> Episode {
            let id = "s\(season)e\(number ?? 0)\(name)"
            return Episode(id: id, season: season, number: number, endNumber: end, title: nil, file: MediaFile(relativePath: id, size: 1, modified: .distantPast), thumbnail: nil)
        }
        let a = episode(1, 1), b = episode(1, 2, end: 3), c = episode(1, 4), c2 = episode(1, 4, "另一版"), d = episode(2, 1), extra = episode(0, 1)
        let series = Series(id: "x", title: "x", year: nil, tmdbID: nil, seasons: [Season(number: 0, episodes: [extra]), Season(number: 1, episodes: [a, b, c, c2]), Season(number: 2, episodes: [d])], poster: nil, backdrop: nil, logo: nil)
        XCTAssertNil(series.episode(before: a))
        XCTAssertEqual(series.episode(before: c), b)
        XCTAssertEqual(series.episode(before: c2), b)
        XCTAssertEqual(series.episode(before: d), c2)
        XCTAssertNil(series.episode(before: extra))
    }
}
