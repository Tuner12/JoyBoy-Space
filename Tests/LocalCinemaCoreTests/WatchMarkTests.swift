import CoreGraphics
import XCTest
@testable import LocalCinemaCore

final class WatchMarkTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private func file(_ n: String) -> MediaFile { MediaFile(relativePath: n, size: 1, modified: day) }
    private func done(_ after: Double) -> WatchProgress { WatchProgress(position: 0, duration: 100, watched: true, updatedAt: day + after) }
    private func half(_ after: Double) -> WatchProgress { WatchProgress(position: 50, duration: 100, watched: false, updatedAt: day + after) }

    private func shelf() throws -> (movie: ShelfItem, series: ShelfItem, poster: ShelfItem) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for path in ["电影/甲 (2001)/甲 (2001).mp4", "电视剧/乙 (2002)/Season 01/乙 S01E01.mp4", "电视剧/乙 (2002)/Season 01/乙 S01E02.mp4"] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: url)
        }
        let items = Shelf.items(library: try LibraryScanner().scan(root: root), catalog: [CatalogEntry(id: "movie:丙 (1990)", kind: .movie, category: .movie, title: "丙", year: 1990)])
        func find(_ t: String) throws -> ShelfItem { try XCTUnwrap(items.first { $0.title == t }) }
        return (try find("甲"), try find("乙"), try find("丙"))
    }

    func testStatusComesFromPlayback() throws {
        let s = try shelf()
        XCTAssertNil(WatchState.of(s.movie, progress: [:], mark: nil).status)
        XCTAssertEqual(WatchState.of(s.movie, progress: [s.movie.id: half(0)], mark: nil), WatchState(status: .watching, fraction: 0.5))
        XCTAssertEqual(WatchState.of(s.movie, progress: [s.movie.id: done(0)], mark: nil).status, .watched)
    }

    func testSeriesCountsEpisodes() throws {
        let s = try shelf().series
        guard case .series(let series) = s.content else { return XCTFail() }
        let ids = series.allEpisodes.map(\.id)
        XCTAssertEqual(WatchState.of(s, progress: [ids[0]: done(0)], mark: nil), WatchState(status: .watching, episodes: (1, 2), fraction: 0.5))
        XCTAssertEqual(WatchState.of(s, progress: [ids[0]: done(0), ids[1]: half(1)], mark: nil), WatchState(status: .watching, episodes: (1, 2), fraction: 0.75))
        XCTAssertEqual(WatchState.of(s, progress: [ids[0]: done(0), ids[1]: done(1)], mark: nil).status, .watched)
    }

    func testNewerOfMarkAndPlaybackWins() throws {
        let s = try shelf()
        XCTAssertEqual(WatchState.of(s.poster, progress: [:], mark: WatchMark(status: .watched, updatedAt: day)).status, .watched, "没有片源也能标")
        let want = WatchMark(status: .want, updatedAt: day + 10)
        XCTAssertEqual(WatchState.of(s.movie, progress: [s.movie.id: done(5)], mark: want).status, .want, "看完后想重温")
        XCTAssertEqual(WatchState.of(s.movie, progress: [s.movie.id: half(20)], mark: want).status, .watching, "标了想看后开始看")
        XCTAssertNil(WatchState.of(s.movie, progress: [s.movie.id: half(5)], mark: WatchMark(status: nil, updatedAt: day + 10)).status, "手动取消")
    }

    func testDarkLogoIsBrightenedAndTrimmed() throws {
        func logo(_ gray: CGFloat) -> CGImage {
            let c = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1)); c.fill(CGRect(x: 40, y: 20, width: 80, height: 30))
            return c.makeImage()!
        }
        func center(_ i: CGImage) -> UInt8 {
            var px = [UInt8](repeating: 0, count: 4)
            CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return px[0]
        }
        let dark = LogoArt.prepare(logo(0.05)), light = LogoArt.prepare(logo(0.9))
        XCTAssertEqual([dark.width, dark.height], [80, 30])
        XCTAssertGreaterThan(center(dark), 220)
        XCTAssertEqual(Int(center(light)), 230, accuracy: 3)
    }
}
