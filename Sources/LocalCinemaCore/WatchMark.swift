import Foundation

public enum WatchStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case want = "想看", watching = "在看", watched = "看完"
}

/// 用户自己点的标记。没有片源的影剧也能标。
public struct WatchMark: Codable, Equatable, Sendable {
    /// nil 表示用户清掉了标记。
    public var status: WatchStatus?
    public var updatedAt: Date
    public init(status: WatchStatus?, updatedAt: Date) { self.status = status; self.updatedAt = updatedAt }
}

/// 一部影剧现在算什么状态。
public struct WatchState: Equatable, Sendable {
    public var status: WatchStatus?
    /// 剧集看完了几集。只有在看、并且知道集数时才有。
    public var episodes: (done: Int, total: Int)?
    /// 看了多少，0 到 1。
    public var fraction: Double?

    public static func == (a: Self, b: Self) -> Bool { a.status == b.status && a.fraction == b.fraction && a.episodes?.done == b.episodes?.done && a.episodes?.total == b.episodes?.total }

    /// 播放记录和手动标记都算数，谁更新听谁的：标了“想看”之后又去看，就变成在看；看完之后想重温，也可以再标成“想看”。
    public static func of(_ item: ShelfItem, progress: [String: WatchProgress], mark: WatchMark?) -> WatchState {
        let records: [WatchProgress?]
        switch item.content {
        case .movie(let m): records = [progress[m.id]]
        case .series(let s): records = s.allEpisodes.map { progress[$0.id] }
        case .album, .none: records = []
        }
        let seen = records.compactMap { $0 }.filter { $0.watched || $0.isInProgress }
        let latest = seen.map(\.updatedAt).max()
        let marked = mark.flatMap { m in latest.map { m.updatedAt >= $0 } ?? true ? m : nil }
        // 手动标的“在看”仍然带上已经看到第几集。
        if let marked, marked.status != .watching || latest == nil { return WatchState(status: marked.status) }
        guard latest != nil else { return WatchState() }

        let done = records.filter { $0?.watched == true }.count
        if done == records.count { return WatchState(status: marked?.status ?? .watched) }
        if records.count == 1 { return WatchState(status: .watching, fraction: records[0]?.fraction) }
        let partial = records.compactMap { $0 }.filter { !$0.watched }.map(\.fraction).reduce(0, +)
        return WatchState(status: .watching, episodes: (done, records.count), fraction: (Double(done) + partial) / Double(records.count))
    }
}
