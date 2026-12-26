import XCTest
@testable import LocalCinemaCore

final class JumpTrailTests: XCTestCase {
    private let seen = WatchProgress(position: 1200, duration: 3600, watched: false, updatedAt: Date(timeIntervalSince1970: 0))

    func testLandingAtTheEndIsNotWatching() {
        var t = JumpTrail()
        t.jump(from: 1205, to: 3599.5, duration: 3600, record: seen)
        t.played(from: 3599.5, to: 3599.8, duration: 3600, record: nil)
        XCTAssertEqual(t.overshoot(at: 3600, duration: 3600), .init(place: 1205, record: seen))
    }

    /// 按住不放连着跳很多下，要回到第一下之前，不是倒数第二下。
    func testAChainOfJumpsStartsWhereTheFirstOneDid() {
        var t = JumpTrail()
        t.jump(from: 1205, to: 1265, duration: 3600, record: seen)
        for place in stride(from: 1265.0, to: 3500, by: 60) { t.jump(from: place, to: place + 60, duration: 3600, record: nil) }
        XCTAssertEqual(t.overshoot(at: 3600, duration: 3600), .init(place: 1205, record: seen))
    }

    /// 跳到一处看了几秒，再误跳到头，应该回到看的那里。
    func testWatchingAFewSecondsBetweenJumpsStartsOver() {
        var t = JumpTrail(), now = seen
        t.jump(from: 1205, to: 2000, duration: 3600, record: seen)
        t.played(from: 2000, to: 2005, duration: 3600, record: nil)
        now.position = 2005
        t.jump(from: 2005, to: 3599.5, duration: 3600, record: now)
        XCTAssertEqual(t.overshoot(at: 3600, duration: 3600), .init(place: 2005, record: now))
        // 落在片尾看了几秒又往后按，出发的地方仍然不变。
        t.jump(from: 3500, to: 3599.5, duration: 3600, record: nil)
        XCTAssertEqual(t.overshoot(at: 3600, duration: 3600)?.place, 2005)
    }

    func testWatchingOnAfterAJumpCounts() {
        var t = JumpTrail()
        t.jump(from: 1205, to: 3500, duration: 3600, record: seen)
        t.played(from: 3500, to: 3504, duration: 3600, record: nil)
        XCTAssertNotNil(t.overshoot(at: 3504, duration: 3600))
        for s in stride(from: 3504.0, through: 3511, by: 0.25) { t.played(from: s, to: s + 0.25, duration: 3600, record: nil) }
        XCTAssertNil(t.overshoot(at: 3600, duration: 3600))
    }

    func testPlayingStraightThroughCounts() {
        var t = JumpTrail()
        t.played(from: 3599, to: 3599.9, duration: 3600, record: seen)
        XCTAssertNil(t.overshoot(at: 3600, duration: 3600))
    }

    /// 已经在片尾了，再往后跳几下还是看完。
    func testSkippingThroughTheCreditsCounts() {
        var t = JumpTrail()
        t.jump(from: 3450, to: 3599.5, duration: 3600, record: nil)
        XCTAssertNil(t.overshoot(at: 3600, duration: 3600))
    }

    /// 跳到中间就走开，照常从那里续播。
    func testStoppingMidwayIsNotAnOvershoot() {
        var t = JumpTrail()
        t.jump(from: 100, to: 1800, duration: 3600, record: nil)
        XCTAssertNil(t.overshoot(at: 1800, duration: 3600))
        XCTAssertNil(t.overshoot(at: 0, duration: 0))
    }

    /// 小窗上的快进不经过我们，只能从位置突然变了看出来。
    func testNoticesJumpsMadeElsewhere() {
        var t = JumpTrail()
        t.played(from: 1200, to: 1200.25, duration: 3600, record: seen)
        t.played(from: 1200.25, to: 3598, duration: 3600, record: seen)
        XCTAssertEqual(t.overshoot(at: 3600, duration: 3600)?.place, 1200.25)
    }

    func testWhatHappensAtTheEnd() {
        XCTAssertEqual(EndPolicy.step(jumped: false, hasNext: false, floating: false), .leave)
        XCTAssertEqual(EndPolicy.step(jumped: true, hasNext: false, floating: false), .stay)
        XCTAssertEqual(EndPolicy.step(jumped: false, hasNext: true, floating: false), .count)
        XCTAssertEqual(EndPolicy.step(jumped: true, hasNext: true, floating: false), .count)
        XCTAssertEqual(EndPolicy.step(jumped: false, hasNext: true, floating: true), .next)
        XCTAssertEqual(EndPolicy.step(jumped: true, hasNext: true, floating: true), .stay)
        XCTAssertEqual(EndPolicy.step(jumped: true, hasNext: false, floating: true), .stay)
    }

    /// 误跳前没有记录，中途落过几个点，恢复后应该还是没有。
    func testRestoringClearsWhatTheJumpLeftBehind() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ProgressStore(fileURL: url)
        store.record(id: "a", position: 500, duration: 3600)
        store.restore(nil, id: "a")
        XCTAssertNil(ProgressStore(fileURL: url).progress(for: "a"))
        store.restore(seen, id: "a")
        XCTAssertEqual(ProgressStore(fileURL: url).progress(for: "a"), seen)
    }
}
