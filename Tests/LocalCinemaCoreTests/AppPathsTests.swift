import XCTest
@testable import LocalCinemaCore

final class AppPathsTests: XCTestCase {
    /// 自己没做过片单时用自带的；做过以后，片单和图片一起换成自己的。
    func testBundledCatalogIsUsedUntilOwnExists() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let own = base.appendingPathComponent("own"), bundled = base.appendingPathComponent("app/library")
        for dir in [own, bundled] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try Data("[]".utf8).write(to: bundled.appendingPathComponent("catalog.json"))
        let paths = AppPaths(root: own, bundled: bundled)

        XCTAssertEqual(paths.catalog.path, bundled.appendingPathComponent("catalog.json").path)
        XCTAssertEqual(paths.catalogArt.path, bundled.appendingPathComponent("artwork/catalog").path)
        XCTAssertEqual(paths.marks.deletingLastPathComponent().path, own.path, "用户的记录不能写进软件里")

        try Data("[]".utf8).write(to: own.appendingPathComponent("catalog.json"))
        XCTAssertEqual(paths.catalog.path, own.appendingPathComponent("catalog.json").path)
        XCTAssertEqual(paths.catalogArt.path, own.appendingPathComponent("artwork/catalog").path)
        XCTAssertEqual(AppPaths(root: own).catalog.path, own.appendingPathComponent("catalog.json").path)
    }
}
