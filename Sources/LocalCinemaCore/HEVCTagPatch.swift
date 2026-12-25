import Foundation

/// 很多 MP4 里的 HEVC 视频标成 `hev1`，数据本身没问题，但苹果的播放框架只认 `hvc1`，会直接拒绝打开。
/// 这里找出标签在文件里的位置，由 `PatchedFileLoader` 在读进内存时替换，硬盘上的文件不动。
/// 两种标签长度相同，所以文件里的其他偏移量都不受影响。
public enum HEVCTagPatch {
    public struct Replacement: Equatable, Sendable {
        public var offset: Int64
        public var bytes: [UInt8]
    }

    private static let renames: [String: String] = ["hev1": "hvc1", "dvhe": "dvh1"]

    /// 返回需要替换的位置；不是 MP4 或标签本来就对时返回空数组。
    public static func find(in url: URL) throws -> [Replacement] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let end = Int64(try handle.seekToEnd())

        var offset: Int64 = 0
        while offset + 8 <= end {
            guard let (type, header, size) = try boxHeader(handle, at: offset, limit: end) else { break }
            if type == "moov" {
                guard size <= 256 << 20 else { return [] }
                try handle.seek(toOffset: UInt64(offset + header))
                guard let body = try handle.read(upToCount: Int(size - header)) else { return [] }
                return find(inMoov: [UInt8](body), baseOffset: offset + header)
            }
            offset += size
        }
        return []
    }

    private static func boxHeader(_ h: FileHandle, at offset: Int64, limit: Int64) throws -> (String, Int64, Int64)? {
        try h.seek(toOffset: UInt64(offset))
        guard let d = try h.read(upToCount: 16), d.count >= 8 else { return nil }
        let b = [UInt8](d)
        guard let (type, header, size) = parseHeader(b, 0, available: limit - offset) else { return nil }
        return (type, header, size)
    }

    /// 返回（类型，头长度，总长度）。
    private static func parseHeader(_ b: [UInt8], _ i: Int, available: Int64) -> (String, Int64, Int64)? {
        guard i + 8 <= b.count else { return nil }
        var size = b[i..<i + 4].reduce(Int64(0)) { $0 << 8 | Int64($1) }
        var header: Int64 = 8
        if size == 1 {
            guard i + 16 <= b.count, b[i + 8] < 0x80 else { return nil }
            size = b[i + 8..<i + 16].reduce(Int64(0)) { $0 << 8 | Int64($1) }
            header = 16
        } else if size == 0 { size = available }
        guard size >= header, size <= available else { return nil }
        return (String(decoding: b[i + 4..<i + 8], as: UTF8.self), header, size)
    }

    static func find(inMoov b: [UInt8], baseOffset: Int64) -> [Replacement] {
        var found: [Replacement] = []
        func walk(_ start: Int, _ end: Int, _ path: [String]) {
            var i = start
            while let (type, header, size) = parseHeader(b, i, available: Int64(end - i)) {
                let body = i + Int(header), next = i + Int(size)
                if path.count == 1 {
                    if type == path[0], body + 8 <= next {
                        // stsd：版本和标志 4 字节、条目数 4 字节，后面就是一个个编码条目。
                        var e = body + 8
                        while let (codec, _, entrySize) = parseHeader(b, e, available: Int64(next - e)) {
                            if let fixed = renames[codec] { found.append(Replacement(offset: baseOffset + Int64(e + 4), bytes: Array(fixed.utf8))) }
                            e += Int(entrySize)
                        }
                    }
                } else if type == path[0] { walk(body, next, Array(path.dropFirst())) }
                i = next
            }
        }
        walk(0, b.count, ["trak", "mdia", "minf", "stbl", "stsd"])
        return found
    }

    /// 把替换内容盖到从 `chunkOffset` 开始的一段数据上，标签跨在两段之间时也正确。
    public static func apply(_ replacements: [Replacement], to chunk: inout Data, chunkOffset: Int64) {
        for r in replacements {
            for (k, byte) in r.bytes.enumerated() {
                let i = r.offset + Int64(k) - chunkOffset
                if i >= 0, i < Int64(chunk.count) { chunk[chunk.startIndex + Int(i)] = byte }
            }
        }
    }
}
