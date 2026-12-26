import XCTest
@testable import LocalCinemaCore

final class ScrollIntentTests: XCTestCase {
    private func run(_ steps: Int, right: Double, up: Double, in intent: inout ScrollIntent) -> [ScrollIntent.Change] { (0..<steps).map { _ in intent.move(right: right, up: up) }.filter { $0 != .none } }

    func testSmallTouchesDoNothing() {
        var intent = ScrollIntent()
        XCTAssertEqual(run(2, right: 0, up: 5, in: &intent), [])
    }

    func testVerticalIsVolumeAndIsCapped() {
        var intent = ScrollIntent()
        let changes = run(200, right: 0, up: 4, in: &intent)
        XCTAssertEqual(changes.first, .volume(1))
        XCTAssertEqual(changes.count, 40)
        XCTAssertEqual(run(4, right: 0, up: -8, in: &intent), []) // 先把超出的部分滑回来
    }

    func testDownIsQuieter() {
        var intent = ScrollIntent()
        XCTAssertEqual(run(10, right: 0, up: -8, in: &intent), Array(repeating: .volume(-1), count: 8))
    }

    func testDiagonalCountsAsVolume() {
        var intent = ScrollIntent()
        for c in run(40, right: 6, up: 4, in: &intent) { guard case .volume = c else { return XCTFail("\(c)") } }
    }

    func testHorizontalSeeksAndStaysLocked() {
        var intent = ScrollIntent()
        XCTAssertEqual(intent.move(right: 20, up: 1), .none)
        XCTAssertEqual(intent.move(right: 5, up: 0), .none)
        XCTAssertEqual(intent.move(right: 10, up: 0), .seek(2))
        // 定了方向以后，歪着滑也还是进度。
        XCTAssertEqual(intent.move(right: 10, up: 30), .seek(4))
        XCTAssertEqual(intent.move(right: -10, up: 0), .seek(2))
        XCTAssertEqual(intent.move(right: 1, up: 0), .seek(2.1))
    }
}
