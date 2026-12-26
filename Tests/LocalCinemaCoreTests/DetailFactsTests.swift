import XCTest
@testable import LocalCinemaCore

final class DetailFactsTests: XCTestCase {
    private func info(_ width: Int, _ height: Int, codec: String = "HEVC", channels: Int = 2, hdr: Bool = false) -> MediaInfo {
        MediaInfo(duration: 60, width: width, height: height, videoCodec: codec, audioChannels: channels, isHDR: hdr)
    }

    func testBadgesShowOnlyWhatStandsOut() {
        XCTAssertEqual(info(3840, 1600, channels: 6, hdr: true).badges, ["4K", "HDR", "5.1"])
        XCTAssertEqual(info(3840, 2160, codec: "杜比视界", channels: 8, hdr: true).badges, ["4K", "杜比视界", "7.1"])
        XCTAssertEqual(info(1920, 800, codec: "H.264").badges, ["1080p"])
        XCTAssertEqual(info(0, 0, channels: 0).badges, [])
    }

    func testDetailsKeepWhatBadgesLeaveOut() {
        XCTAssertEqual(info(1920, 1080, codec: "H.264").details(fileExtension: "mp4"), ["H.264", "立体声", "MP4"])
        XCTAssertEqual(info(0, 0, codec: "", channels: 0).details(fileExtension: "mov"), ["MOV"])
    }

    func testSpecialsAreNotCountedAsASeason() {
        func season(_ n: Int, _ count: Int) -> Season {
            Season(number: n, episodes: (1...count).map { Episode(id: "s\(n)e\($0)", season: n, number: $0, file: MediaFile(relativePath: "\(n)-\($0).mp4", size: 1, modified: .distantPast)) })
        }
        func series(_ seasons: [Season]) -> Series { Series(id: "tv:x", title: "x", seasons: seasons) }
        XCTAssertEqual(series([season(0, 2), season(1, 8), season(2, 6)]).countLabel, "2 季 16 集")
        XCTAssertEqual(series([season(1, 12)]).countLabel, "12 集")
        XCTAssertEqual(series([season(0, 1)]).countLabel, "1 集")
        XCTAssertEqual(series([season(0, 2), season(1, 8), season(2, 6)]).pickerSeasons.map(\.number), [1, 2, 0])
    }

    func testPlayPrompt() {
        func progress(_ position: Double, _ watched: Bool) -> WatchProgress { WatchProgress(position: position, duration: 100, watched: watched, updatedAt: .distantPast) }
        XCTAssertEqual(PlayPrompt.text(progress: nil), "播放")
        XCTAssertEqual(PlayPrompt.text(progress: nil, episode: "S1E2"), "播放 S1E2")
        XCTAssertEqual(PlayPrompt.text(progress: progress(30, false), episode: "S1E2"), "继续 S1E2")
        XCTAssertEqual(PlayPrompt.text(progress: progress(30, true)), "继续", "重看到一半也是继续")
        XCTAssertEqual(PlayPrompt.text(progress: progress(0, true)), "重新播放")
    }

    func testColumnsFillTheFirstOneFirst() {
        XCTAssertEqual(Columns.split(Array(1...5), into: 2), [[1, 2, 3], [4, 5]])
        XCTAssertEqual(Columns.split(Array(1...4), into: 2), [[1, 2], [3, 4]])
        XCTAssertEqual(Columns.split([1], into: 2), [[1]])
        XCTAssertEqual(Columns.split([Int](), into: 2), [])
        XCTAssertEqual(Columns.split([1, 2, 3], into: 1), [[1, 2, 3]])
    }
}
