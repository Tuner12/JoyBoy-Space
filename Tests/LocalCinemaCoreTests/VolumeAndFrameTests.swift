import XCTest
@testable import LocalCinemaCore

final class VolumeAndFrameTests: XCTestCase {
    private func decode(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }

    func testOldSettingsKeepTheirLoudness() throws {
        let old = try decode(#"{"volume": 0.25}"#)
        XCTAssertEqual(old.volume, 0.5)
        XCTAssertEqual(VolumeCurve.output(forSlider: old.volume), 0.25, accuracy: 0.0001)
        XCTAssertEqual(try decode(#"{"volume": 0}"#).volume, 0)
        XCTAssertEqual(try decode("{}").volume, 1)
    }

    /// 存几次、读几次都一样，文件里的数还是真正的输出，旧版软件读了也不会变响。
    func testSavingAndLoadingAgainChangesNothing() throws {
        for percent in 0...100 {
            var s = AppSettings()
            s.volume = Double(percent) / 100
            let data = try JSONEncoder().encode(s)
            let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(try XCTUnwrap(raw["volume"] as? Double), s.volume * s.volume, accuracy: 0.0001)
            XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), s)
        }
    }

    func testFrameNames() {
        XCTAssertEqual(FrameName.make(title: "哈利·波特", episode: "S1E1", seconds: 1500.7), "哈利·波特 S1E1 25.00.png")
        XCTAssertEqual(FrameName.make(title: "Face/Off: 变脸", episode: nil, seconds: 3725), "Face-Off- 变脸 1.02.05.png")
        XCTAssertEqual(FrameName.make(title: "...And Justice", episode: nil, seconds: 5), "And Justice 0.05.png")
    }

    func testFramesNeverOverwriteEachOther() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for expected in ["a 1.00.png", "a 1.00 2.png", "a 1.00 3.png"] {
            let url = FrameName.free("a 1.00.png", in: folder)
            XCTAssertEqual(url.lastPathComponent, expected)
            try Data().write(to: url)
        }
    }
}
