import XCTest
@testable import LocalCinemaCore

final class ShufflePickerTests: XCTestCase {
    private func item(_ id: String, _ category: LocalCinemaCore.Category = .movie) -> ShelfItem {
        ShelfItem(entry: CatalogEntry(id: id, kind: category == .music ? .album : .movie, category: category, title: id))
    }

    func testPoolSkipsMusicAndFinished() {
        let items = [item("a"), item("b"), item("c", .music), item("d", .anime), item("e", .series)]
        let status: [String: WatchStatus] = ["b": .watched, "d": .watching, "e": .want]
        XCTAssertEqual(ShufflePicker.pool(items) { WatchState(status: status[$0.id]) }.map(\.id), ["a", "d", "e"])
    }

    func testDoesNotRepeatWithinHalfThePool() {
        let pool = (0..<20).map { item("\($0)") }
        var picker = ShufflePicker(), current: String?, seen: [String] = []
        for _ in 0..<400 {
            let pick = picker.next(from: pool, current: current)!.id
            XCTAssertNotEqual(pick, current)
            XCTAssertFalse(seen.suffix(10).contains(pick))
            seen.append(pick)
            current = pick
        }
        XCTAssertEqual(Set(seen).count, 20)
    }

    func testSmallPools() {
        var picker = ShufflePicker()
        XCTAssertNil(picker.next(from: [], current: nil))
        XCTAssertEqual(picker.next(from: [item("a")], current: nil)?.id, "a")
        XCTAssertNil(picker.next(from: [item("a")], current: "a"))
        // 只有两部时来回换。
        var current = "a"
        for _ in 0..<6 {
            let next = picker.next(from: [item("a"), item("b")], current: current)!.id
            XCTAssertNotEqual(next, current)
            current = next
        }
    }

    func testSurvivesShrinkingPool() {
        var picker = ShufflePicker()
        let pool = (0..<30).map { item("\($0)") }
        for _ in 0..<15 { _ = picker.next(from: pool, current: nil) }
        for _ in 0..<20 { XCTAssertNotNil(picker.next(from: Array(pool.prefix(3)), current: "0")) }
    }
}
