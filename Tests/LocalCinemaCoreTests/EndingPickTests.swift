import XCTest
@testable import LocalCinemaCore

final class EndingPickTests: XCTestCase {
    /// 每 0.1 秒一格。
    private func levels(_ parts: (Float, Double)...) -> [Float] { parts.flatMap { Array(repeating: $0.0, count: Int(($0.1 * 10).rounded())) } }

    func testQuietStretchesLastFirst() {
        let found = EndingPick.quietStretches(levels: levels((-20, 100), (-70, 2), (-20, 50), (-80, 3), (-20, 200)), step: 0.1, start: 1000)
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(found[0].lowerBound, 1152, accuracy: 0.01)
        XCTAssertEqual(found[0].upperBound, 1155, accuracy: 0.01)
        XCTAssertEqual(found[1].lowerBound, 1100, accuracy: 0.01)
    }

    func testShortPausesAreIgnored() {
        XCTAssertEqual(EndingPick.quietStretches(levels: levels((-20, 10), (-70, 0.6), (-20, 60)), step: 0.1, start: 0), [])
        XCTAssertEqual(EndingPick.quietStretches(levels: levels((-20, 10), (-70, 5)), step: 0.1, start: 0).count, 1)
    }

    func testSamplesRunForwardAndStayAwayFromTheEnd() {
        let samples = EndingPick.samples(in: 100...102, duration: 500)
        XCTAssertEqual(samples, samples.sorted())
        XCTAssertGreaterThan(samples.first!, 100)
        XCTAssertLessThan(samples.last!, 102)
        XCTAssertLessThanOrEqual(EndingPick.samples(in: 0...400, duration: 500).count, 12)
        XCTAssertEqual(EndingPick.samples(in: 475...480, duration: 500), [])
    }

    func testBlackFrames() {
        XCTAssertTrue(EndingPick.isBlack(Array(repeating: 3, count: 2304)))
        XCTAssertFalse(EndingPick.isBlack(Array(repeating: 40, count: 2304)))
        // 黑底白字的片尾不算黑场。
        XCTAssertFalse(EndingPick.isBlack(Array(repeating: 0, count: 2250) + Array(repeating: 230, count: 54)))
        XCTAssertFalse(EndingPick.isBlack([]))
    }
}
