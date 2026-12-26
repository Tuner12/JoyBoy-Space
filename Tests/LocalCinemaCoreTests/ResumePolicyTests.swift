import XCTest
@testable import LocalCinemaCore

final class ResumePolicyTests: XCTestCase {
    func testLongerPausesGoBackFurther() {
        XCTAssertEqual([0, 14.9, 15, 299, 300, 90_000].map { ResumePolicy.rewind(afterPause: $0) }, [0, 0, 2, 2, 5, 5])
    }

    func testReopening() {
        XCTAssertEqual(ResumePolicy.rewind(afterLeaving: 60), 5)
        XCTAssertEqual(ResumePolicy.rewind(afterLeaving: 12 * 3600), 10)
    }
}
