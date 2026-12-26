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

    func testOnlyLooksWhereCreditsCouldBe() {
        XCTAssertEqual(EndingPick.searchStart(duration: 2700), 2376, accuracy: 0.01)
        XCTAssertEqual(EndingPick.searchStart(duration: 7200), 6720, accuracy: 0.01)
    }

    /// 片尾是猜的：在它那里换集，没到平时的看完标准就只存进度。
    func testLeavingAtAGuessedEndingOnlySavesThePlace() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ProgressStore(fileURL: url)
        store.record(id: "a", position: 372, duration: 420)
        XCTAssertEqual(store.progress(for: "a")?.position, 372)
        XCTAssertEqual(store.progress(for: "a")?.watched, false)
        store.record(id: "b", position: 3526, duration: 3689)
        XCTAssertEqual(store.progress(for: "b")?.watched, true)
    }
}
