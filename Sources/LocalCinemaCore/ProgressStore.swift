import Foundation

public struct WatchProgress: Codable, Equatable, Sendable {
    /// 续播位置（秒）。看完后归零，重看时从头开始。
    public var position: Double
    public var duration: Double
    public var watched: Bool
    public var updatedAt: Date

    public init(position: Double, duration: Double, watched: Bool, updatedAt: Date) {
        self.position = position
        self.duration = duration
        self.watched = watched
        self.updatedAt = updatedAt
    }

    public var isInProgress: Bool { position > 0 }
    public var fraction: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    public var remaining: Double { max(0, duration - position) }
}

public enum WatchPolicy {
    /// 播到这个比例就算看完，剩下的基本是片尾字幕。
    public static let watchedFraction = 0.95
    /// 刚点开几秒就退出，不算开始看。
    public static let minimumPosition = 10.0
}

/// 观看进度，存成一个可读的 JSON 文件。只增改自己的记录，从不因为片库里找不到文件而删除进度。
/// 线程安全由调用方保证（App 里只在主线程用）。
public final class ProgressStore {
    private struct Payload: Codable {
        var version = 1
        var items: [String: WatchProgress] = [:]
    }

    public let fileURL: URL
    private var payload = Payload()
    /// 上次读取时文件已损坏，原件改名保留在这里。
    public private(set) var recoveredFrom: URL?
    public private(set) var lastSaveError: Error?

    public init(fileURL: URL) {
        self.fileURL = fileURL
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            payload = try Self.decoder.decode(Payload.self, from: data)
        } catch {
            let backup = fileURL.deletingPathExtension().appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            recoveredFrom = backup
        }
    }

    public var all: [String: WatchProgress] { payload.items }
    public func progress(for id: String) -> WatchProgress? { payload.items[id] }

    /// 播放中定期调用。返回这次记录后是否“刚刚变成已看完”。
    @discardableResult
    public func record(id: String, position: Double, duration: Double, now: Date = Date()) -> Bool {
        guard position.isFinite, duration.isFinite, duration > 0 else { return false }
        let old = payload.items[id]
        let wasWatched = old?.watched ?? false
        if position / duration >= WatchPolicy.watchedFraction {
            payload.items[id] = WatchProgress(position: 0, duration: duration, watched: true, updatedAt: now)
            save()
            return !wasWatched
        }
        if position < WatchPolicy.minimumPosition {
            // 点错马上退出时不新增记录；主动拖回开头则把续播点清掉。
            guard var item = old, item.position > 0 else { return false }
            item.position = 0
            item.updatedAt = now
            payload.items[id] = item.watched ? item : nil
            save()
            return false
        }
        payload.items[id] = WatchProgress(position: position, duration: duration, watched: wasWatched, updatedAt: now)
        save()
        return false
    }

    public func markWatched(id: String, duration: Double? = nil, now: Date = Date()) {
        payload.items[id] = WatchProgress(position: 0, duration: duration ?? payload.items[id]?.duration ?? 0, watched: true, updatedAt: now)
        save()
    }

    public func clear(id: String) {
        payload.items[id] = nil
        save()
    }

    /// 撤销时把原来的记录放回去，本来没有记录就清掉。
    public func restore(_ old: WatchProgress?, id: String) {
        payload.items[id] = old
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoder.encode(payload).write(to: fileURL, options: .atomic)
            lastSaveError = nil
        } catch { lastSaveError = error }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
