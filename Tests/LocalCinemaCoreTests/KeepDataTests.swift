import XCTest
@testable import LocalCinemaCore

final class KeepDataTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testDamagedFileIsSetAsideNotOverwritten() throws {
        let file = folder.appendingPathComponent("favorites.json"), damaged = Data("{\"花样年华\": tr".utf8)
        try damaged.write(to: file)
        XCTAssertNil(JSONFile.loadKeeping([String: Bool].self, from: file))
        JSONFile.save(["一一": true], to: file)
        XCTAssertEqual(JSONFile.loadKeeping([String: Bool].self, from: file), ["一一": true])
        let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("corrupt") }
        XCTAssertEqual(try kept.map { try Data(contentsOf: $0) }, [damaged])
    }

    func testGoodAndMissingFilesAreLeftAlone() throws {
        let file = folder.appendingPathComponent("marks.json")
        XCTAssertNil(JSONFile.loadKeeping([String: Bool].self, from: file))
        JSONFile.save(["a": true], to: file)
        XCTAssertEqual(JSONFile.loadKeeping([String: Bool].self, from: file), ["a": true])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["marks.json"])
    }

    func testUndoWatchedRestoresPosition() {
        let file = folder.appendingPathComponent("progress.json"), store = ProgressStore(fileURL: file)
        store.record(id: "s1e3", position: 1200, duration: 3600)
        let before = store.progress(for: "s1e3")
        store.markWatched(id: "s1e3")
        XCTAssertEqual(store.progress(for: "s1e3")?.watched, true)
        store.restore(before, id: "s1e3")
        XCTAssertEqual(ProgressStore(fileURL: file).progress(for: "s1e3")?.position, 1200)
        store.markWatched(id: "new"); store.restore(nil, id: "new")
        XCTAssertNil(ProgressStore(fileURL: file).progress(for: "new"))
    }
}
