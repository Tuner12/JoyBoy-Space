import XCTest
@testable import LocalCinemaCore

final class MediaKeysTests: XCTestCase {
    func testAMovieHasNothingToSkipTo() {
        XCTAssertEqual(MediaKeys.film(hasNext: false, hasPrevious: false), MediaKeys(next: false, previous: false, seek: true))
        XCTAssertEqual(MediaKeys.film(hasNext: true, hasPrevious: false), MediaKeys(next: true, previous: false, seek: true))
    }

    /// 电影让出播放键以后，切歌的键要重新能按。
    func testMusicCanAlwaysSkip() {
        XCTAssertTrue(MediaKeys.music.next && MediaKeys.music.previous)
        XCTAssertFalse(MediaKeys.music.seek)
    }
}
