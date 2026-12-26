import XCTest
@testable import LocalCinemaCore

final class ChromePolicyTests: XCTestCase {
    private func respond(_ e: ChromePolicy.Event, _ now: PlayerChrome, on: Bool = false) -> ChromePolicy.Response { ChromePolicy.respond(to: e, now: now, pointerOnControls: on) }

    func testPauseShowsOnlyTheTimelineThenGoesAway() {
        XCTAssertEqual(respond(.paused, .hidden), .init(chrome: .timeline, hideAfter: 1.5))
        // 鼠标刚动过、控制栏本来就在时，不往回收。
        XCTAssertEqual(respond(.paused, .full), .init(chrome: .full, hideAfter: 1.5))
    }

    func testResumeClearsThePictureUnlessThePointerIsOnTheControls() {
        XCTAssertEqual(respond(.resumed, .full), .init(chrome: .hidden, hideAfter: nil))
        XCTAssertEqual(respond(.resumed, .full, on: true), .init(chrome: .full, hideAfter: 6))
    }

    func testPointer() {
        XCTAssertEqual(respond(.pointerMoved, .hidden), .init(chrome: .full, hideAfter: 2.5))
        XCTAssertEqual(respond(.pointerMoved, .timeline, on: true), .init(chrome: .full, hideAfter: 6))
        XCTAssertEqual(respond(.pointerLeft, .full, on: true), .init(chrome: .full, hideAfter: 0.8))
        XCTAssertEqual(respond(.pointerLeft, .hidden).chrome, .hidden)
    }

    func testSkippingAndScrubbing() {
        XCTAssertEqual(respond(.skipped, .hidden), .init(chrome: .timeline, hideAfter: 1.2))
        XCTAssertEqual(respond(.scrubbing, .full), .init(chrome: .timeline, hideAfter: nil))
        XCTAssertEqual(respond(.scrubEnded, .timeline), .init(chrome: .timeline, hideAfter: 1))
        // 只是点了一下进度条，按钮没有让开过。
        XCTAssertEqual(respond(.scrubEnded, .full, on: true), .init(chrome: .full, hideAfter: 6))
    }
}
