import Foundation

/// 海报墙的排序。
public enum ShelfSort: String, Codable, CaseIterable, Hashable, Sendable {
    case standard = "默认", year = "年份", rating = "评分", title = "片名", marked = "最近标记"

    /// 排序要用到、又不在 `ShelfItem` 里的两样东西。
    public struct Facts: Sendable {
        public var rating: Double?
        public var markedAt: Date?
        public init(rating: Double? = nil, markedAt: Date? = nil) { self.rating = rating; self.markedAt = markedAt }
    }

    /// 这些作品能用哪几种排序：全都没有评分，就没有“评分”这一项。
    public static func available(for items: [ShelfItem], facts: [String: Facts]) -> [ShelfSort] {
        allCases.filter { sort in
            switch sort {
            case .standard, .title: return true
            case .year: return Set(items.compactMap(\.year)).count > 1
            case .rating: return Set(items.compactMap { facts[$0.id]?.rating }).count > 1
            case .marked: return items.contains { facts[$0.id]?.markedAt != nil }
            }
        }
    }

    /// 新的、分高的、刚标过的在前，片名按拼音。没有这项数据的排在最后，一样的保持原来的先后。
    public func sorted(_ items: [ShelfItem], facts: [String: Facts]) -> [ShelfItem] {
        switch self {
        case .standard: return items
        case .year: return Self.descending(items) { $0.year }
        case .rating: return Self.descending(items) { facts[$0.id]?.rating }
        case .marked: return Self.descending(items) { facts[$0.id]?.markedAt }
        case .title:
            let locale = Locale(identifier: "zh-Hans")
            let keyed = items.enumerated().map { (offset: $0.offset, item: $0.element, key: Self.titleKey($0.element.title)) }
            return keyed.sorted { a, b in
                let order = a.key.compare(b.key, options: [.numeric, .caseInsensitive, .widthInsensitive], range: nil, locale: locale)
                return order == .orderedSame ? a.offset < b.offset : order == .orderedAscending
            }.map(\.item)
        }
    }

    private static func descending<V: Comparable>(_ items: [ShelfItem], _ value: (ShelfItem) -> V?) -> [ShelfItem] {
        items.enumerated().map { (offset: $0.offset, item: $0.element, value: value($0.element)) }.sorted { a, b in
            switch (a.value, b.value) {
            case let (x?, y?) where x != y: return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }.map(\.item)
    }

    /// 开头的括号和引号不参与比较。
    static func titleKey(_ title: String) -> String {
        let key = title.drop { !$0.isLetter && !$0.isNumber }
        return key.isEmpty ? title : String(key)
    }
}

extension WatchState {
    /// 现在这个状态是什么时候有的：手动标记和播放记录里较新的那个。没有状态时为空。
    public static func changedAt(_ item: ShelfItem, progress: [String: WatchProgress], mark: WatchMark?) -> Date? {
        guard of(item, progress: progress, mark: mark).status != nil else { return nil }
        let records: [WatchProgress?]
        switch item.content {
        case .movie(let m): records = [progress[m.id]]
        case .series(let s): records = s.allEpisodes.map { progress[$0.id] }
        case .album, .none: records = []
        }
        let played = records.compactMap { $0 }.filter { $0.watched || $0.isInProgress }.map(\.updatedAt).max()
        return [mark?.status == nil ? nil : mark?.updatedAt, played].compactMap { $0 }.max()
    }
}

extension Ratings {
    /// 排序用的一个分数，十分制。
    public var overall: Double? { imdb ?? douban ?? community ?? rottenTomatoes.map { $0 / 10 } }
}
