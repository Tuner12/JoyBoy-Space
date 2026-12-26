import Foundation

/// 首页“继续观看”里的一项：没看完的，或者刚看完一集后的下一集。
public struct ContinueItem: Identifiable, Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        case movie(Movie)
        case episode(Series, Episode)
    }
    public var content: Content
    /// true 表示上一集已看完，这一集还没开始。
    public var isNextUp: Bool
    public var updatedAt: Date

    public var id: String {
        switch content {
        case .movie(let m): return m.id
        case .episode(_, let e): return e.id
        }
    }

    /// 电影或整部剧的 id。从“继续观看”移除时按它记，换到下一集也还是同一部。
    public var ownerID: String {
        switch content {
        case .movie(let m): return m.id
        case .episode(let s, _): return s.id
        }
    }
}

extension AppPaths {
    /// 从“继续观看”移除的，和移除的时间。
    public var hiddenContinue: URL { root.appendingPathComponent("continue-hidden.json") }
}

public enum ContinueWatching {
    /// `hidden` 是用户移除的时间；移除之后又看过的会重新出现。
    public static func items(library: Library, progress: [String: WatchProgress], hidden: [String: Date] = [:]) -> [ContinueItem] {
        var items: [ContinueItem] = []
        for movie in library.movies {
            if let p = progress[movie.id], p.isInProgress {
                items.append(ContinueItem(content: .movie(movie), isNextUp: false, updatedAt: p.updatedAt))
            }
        }
        for series in library.series {
            if let item = target(in: series, progress: progress) { items.append(item) }
        }
        return items.filter { item in hidden[item.ownerID].map { item.updatedAt > $0 } ?? true }.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 每部剧只出现一次，以最近看过的那一集为准。
    static func target(in series: Series, progress: [String: WatchProgress]) -> ContinueItem? {
        let touched = series.watchOrder.compactMap { e in progress[e.id].map { (e, $0) } }
        guard let (episode, p) = touched.max(by: { $0.1.updatedAt < $1.1.updatedAt }) else { return nil }
        if p.isInProgress { return ContinueItem(content: .episode(series, episode), isNextUp: false, updatedAt: p.updatedAt) }
        guard p.watched else { return nil }
        var next = series.episode(after: episode)
        while let e = next {
            let ep = progress[e.id]
            if ep?.isInProgress == true { return ContinueItem(content: .episode(series, e), isNextUp: false, updatedAt: p.updatedAt) }
            if ep?.watched != true { return ContinueItem(content: .episode(series, e), isNextUp: true, updatedAt: p.updatedAt) }
            next = series.episode(after: e)
        }
        return nil
    }

    /// 剧集详情页主按钮该播哪一集：有进行中的接着看，否则第一集没看的，都看完了就从头。
    public static func primaryEpisode(in series: Series, progress: [String: WatchProgress]) -> Episode? {
        if case .episode(_, let e)? = target(in: series, progress: progress)?.content { return e }
        return series.watchOrder.first { progress[$0.id]?.watched != true } ?? series.watchOrder.first
    }
}
