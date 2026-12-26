import XCTest
@testable import LocalCinemaCore

final class ProgressTests: XCTestCase {
    private var file: URL!

    override func setUp() { file = FileManager.default.temporaryDirectory.appendingPathComponent("LocalCinemaTests-\(UUID().uuidString)/progress.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    func testSurvivesRestart() {
        ProgressStore(fileURL: file).record(id: "a", position: 1234.5, duration: 3689.6)
        let p = ProgressStore(fileURL: file).progress(for: "a")
        XCTAssertEqual(p?.position, 1234.5)
        XCTAssertEqual(p?.duration, 3689.6)
        XCTAssertEqual(p?.watched, false)
    }

    func testBecomesWatchedNearTheEndOnlyOnce() {
        let s = ProgressStore(fileURL: file)
        XCTAssertFalse(s.record(id: "a", position: 940, duration: 1000))
        XCTAssertTrue(s.record(id: "a", position: 951, duration: 1000))
        XCTAssertFalse(s.record(id: "a", position: 960, duration: 1000))
        XCTAssertEqual(s.progress(for: "a")?.watched, true)
        XCTAssertEqual(s.progress(for: "a")?.position, 0)
    }

    func testRewatchingKeepsWatchedFlag() {
        let s = ProgressStore(fileURL: file)
        s.markWatched(id: "a", duration: 1000)
        s.record(id: "a", position: 300, duration: 1000)
        XCTAssertEqual(s.progress(for: "a")?.watched, true)
        XCTAssertEqual(s.progress(for: "a")?.position, 300)
    }

    func testShortPeekAndInvalidValuesAreIgnored() {
        let s = ProgressStore(fileURL: file)
        s.record(id: "a", position: 3, duration: 1000)
        s.record(id: "b", position: .nan, duration: 1000)
        s.record(id: "c", position: 50, duration: .infinity)
        s.record(id: "d", position: 50, duration: 0)
        XCTAssertTrue(s.all.isEmpty)
    }

    func testCorruptFileIsKeptAsBackup() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{坏掉了".utf8).write(to: file)
        let s = ProgressStore(fileURL: file)
        XCTAssertTrue(s.all.isEmpty)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(s.recoveredFrom), encoding: .utf8), "{坏掉了")
        s.record(id: "a", position: 100, duration: 1000)
        XCTAssertNotNil(ProgressStore(fileURL: file).progress(for: "a"))
    }

    func testContinueWatching() {
        func ep(_ s: Int, _ n: Int) -> Episode { Episode(id: "s\(s)e\(n)", season: s, number: n, file: MediaFile(relativePath: "\(s)/\(n).mp4", size: 1, modified: .distantPast)) }
        let series = Series(id: "tv", title: "剧", seasons: [Season(number: 1, episodes: [ep(1, 1), ep(1, 2), ep(1, 3)])])
        let library = Library(series: [series])
        func p(_ pos: Double, watched: Bool, at t: Double) -> WatchProgress { WatchProgress(position: pos, duration: 100, watched: watched, updatedAt: Date(timeIntervalSince1970: t)) }
        func result(_ progress: [String: WatchProgress]) -> [String] { ContinueWatching.items(library: library, progress: progress).map { $0.id + ($0.isNextUp ? "+" : "") } }

        XCTAssertEqual(result([:]), [])
        XCTAssertEqual(result(["s1e1": p(50, watched: false, at: 1)]), ["s1e1"])
        XCTAssertEqual(result(["s1e1": p(0, watched: true, at: 1)]), ["s1e2+"])
        XCTAssertEqual(result(["s1e1": p(0, watched: true, at: 3), "s1e2": p(0, watched: true, at: 2)]), ["s1e3+"])
        XCTAssertEqual(result(["s1e1": p(0, watched: true, at: 1), "s1e2": p(20, watched: false, at: 2)]), ["s1e2"])
        XCTAssertEqual(result(["s1e3": p(0, watched: true, at: 1)]), [])
        XCTAssertEqual(ContinueWatching.primaryEpisode(in: series, progress: [:])?.id, "s1e1")
        XCTAssertEqual(ContinueWatching.primaryEpisode(in: series, progress: ["s1e3": p(0, watched: true, at: 1)])?.id, "s1e1")
    }

    func testRemovedFromContinueComesBackAfterPlaying() {
        func ep(_ n: Int) -> Episode { Episode(id: "e\(n)", season: 1, number: n, file: MediaFile(relativePath: "\(n).mp4", size: 1, modified: .distantPast)) }
        let movie = Movie(id: "m", title: "片", file: MediaFile(relativePath: "m.mp4", size: 1, modified: .distantPast))
        let library = Library(movies: [movie], series: [Series(id: "tv", title: "剧", seasons: [Season(number: 1, episodes: [ep(1), ep(2)])])])
        func at(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }
        func p(_ pos: Double, watched: Bool = false, _ t: Double) -> WatchProgress { WatchProgress(position: pos, duration: 100, watched: watched, updatedAt: at(t)) }
        func ids(_ progress: [String: WatchProgress], _ hidden: [String: Date]) -> [String] { ContinueWatching.items(library: library, progress: progress, hidden: hidden).map(\.id) }

        let progress = ["m": p(20, 5), "e1": p(30, 4)]
        XCTAssertEqual(ids(progress, [:]), ["m", "e1"])
        XCTAssertEqual(ids(progress, ["m": at(6)]), ["e1"])
        XCTAssertEqual(ids(progress, ["tv": at(6), "m": at(6)]), [])
        XCTAssertEqual(ids(["m": p(25, 7), "e1": p(30, 4)], ["tv": at(6), "m": at(6)]), ["m"])
        // 移除的是整部剧，接着看完第一集后，下一集会重新出现。
        XCTAssertEqual(ids(["e1": p(0, watched: true, 8)], ["tv": at(6)]), ["e2"])
        // 只是隐藏，主按钮仍然接着上次的位置。
        XCTAssertEqual(ContinueWatching.primaryEpisode(in: library.series[0], progress: ["e1": p(30, 4)])?.id, "e1")
    }
}
