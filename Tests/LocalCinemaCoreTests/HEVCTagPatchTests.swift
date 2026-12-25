import XCTest
@testable import LocalCinemaCore

final class HEVCTagPatchTests: XCTestCase {
    private func box(_ type: String, _ body: [UInt8]) -> [UInt8] {
        let n = UInt32(body.count + 8)
        return [UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] + Array(type.utf8) + body
    }

    private func sampleFile(codec: String) -> [UInt8] {
        let stsd = box("stsd", [0, 0, 0, 0, 0, 0, 0, 1] + box(codec, Array(repeating: 7, count: 40)))
        let trak = box("trak", box("tkhd", [1, 2, 3]) + box("mdia", box("minf", box("stbl", stsd))))
        // 影像数据里碰巧出现同样的 4 个字节时不能误改。
        return box("ftyp", Array("isom".utf8)) + box("mdat", Array("xxhev1xx".utf8)) + box("moov", box("mvhd", [0]) + trak)
    }

    private func find(_ bytes: [UInt8]) throws -> [HEVCTagPatch.Replacement] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data(bytes).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try HEVCTagPatch.find(in: url)
    }

    func testFindsOnlyTheSampleEntry() throws {
        let bytes = sampleFile(codec: "hev1")
        let found = try find(bytes)
        XCTAssertEqual(found.count, 1)
        let i = Int(found[0].offset)
        XCTAssertEqual(String(decoding: bytes[i..<i + 4], as: UTF8.self), "hev1")
        XCTAssertGreaterThan(i, 40)
        XCTAssertEqual(found[0].bytes, Array("hvc1".utf8))
    }

    func testCorrectTagsAndGarbageNeedNoPatch() throws {
        XCTAssertEqual(try find(sampleFile(codec: "hvc1")), [])
        XCTAssertEqual(try find(sampleFile(codec: "avc1")), [])
        XCTAssertEqual(try find(Array("not an mp4 at all".utf8)), [])
        XCTAssertEqual(try find([]), [])
        XCTAssertEqual(try find(Array(sampleFile(codec: "hev1").dropLast(30))), [], "截断的文件不能崩溃")
    }

    func testApplyAcrossChunkBoundaries() {
        let source = Array("aaaahev1bbbb".utf8)
        for size in 1...source.count {
            var out: [UInt8] = []
            for start in stride(from: 0, to: source.count, by: size) {
                var chunk = Data(source[start..<min(start + size, source.count)])
                HEVCTagPatch.apply([.init(offset: 4, bytes: Array("hvc1".utf8))], to: &chunk, chunkOffset: Int64(start))
                out += chunk
            }
            XCTAssertEqual(String(decoding: out, as: UTF8.self), "aaaahvc1bbbb", "分段大小 \(size)")
        }
    }
}
