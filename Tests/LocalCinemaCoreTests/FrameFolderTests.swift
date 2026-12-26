import XCTest
@testable import LocalCinemaCore

final class FrameFolderTests: XCTestCase {
    private var base: URL!
    private func folder(_ path: String) throws -> URL {
        let url = base.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private var data: URL { base.appendingPathComponent("data", isDirectory: true) }

    override func setUpWithError() throws { base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true) }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: base) }

    func testPicturesOutsideTheLibrary() throws {
        let pictures = try folder("home/Pictures"), library = try folder("home/Movies")
        XCTAssertEqual(FrameFolder.pick(pictures: pictures, library: library, data: data).path, pictures.appendingPathComponent("JoyBoy Space").path)
    }

    func testNeverWritesIntoTheLibrary() throws {
        let pictures = try folder("home/Pictures")
        for library in ["home", "home/Pictures", "home/Pictures/JoyBoy Space"] {
            XCTAssertEqual(FrameFolder.pick(pictures: pictures, library: try folder(library), data: data).path, data.appendingPathComponent("frames").path, library)
        }
    }

    /// 名字只是开头一样的不算在里面。
    func testSimilarNamesAreNotInside() throws {
        let pictures = try folder("home/Pictures"), library = try folder("home/Pic")
        XCTAssertFalse(FrameFolder.contains(library, pictures))
        XCTAssertFalse(FrameFolder.contains(try folder("home/Pictures/片库"), pictures.appendingPathComponent("JoyBoy Space")))
    }

    func testSeesThroughLinks() throws {
        let library = try folder("disk/片库"), real = try folder("disk/片库/图片")
        let pictures = base.appendingPathComponent("Pictures"), alias = base.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: pictures, withDestinationURL: real)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: library)
        XCTAssertTrue(FrameFolder.contains(library, pictures.appendingPathComponent("JoyBoy Space")))
        XCTAssertTrue(FrameFolder.contains(alias, real))
    }

    func testMissingLibraryIsNotInTheWay() throws {
        let pictures = try folder("home/Pictures")
        XCTAssertFalse(FrameFolder.contains(base.appendingPathComponent("nowhere"), pictures))
    }
}
