import Foundation

/// “随便看看”：从没看完的影剧里随机挑一部，最近挑过的先不再出现。
public struct ShufflePicker: Sendable {
    /// 最近挑过的，新的在后面。
    public private(set) var recent: [String] = []

    public init() {}

    /// 能被挑中的：影剧动漫里没看完的。
    public static func pool(_ items: [ShelfItem], state: (ShelfItem) -> WatchState) -> [ShelfItem] {
        items.filter { $0.category != .music && state($0).status != .watched }
    }

    public mutating func next(from pool: [ShelfItem], current: String?) -> ShelfItem? {
        var rng = SystemRandomNumberGenerator()
        return next(from: pool, current: current, using: &rng)
    }

    /// 至少隔半个片库才会再挑到同一部；除了正在显示的那部就没有别的可挑时返回 nil。
    public mutating func next(from pool: [ShelfItem], current: String?, using rng: inout some RandomNumberGenerator) -> ShelfItem? {
        recent = Array(recent.suffix(pool.count / 2))
        let skip = Set(recent)
        let others = pool.filter { $0.id != current }
        let fresh = others.filter { !skip.contains($0.id) }
        guard let pick = (fresh.isEmpty ? others : fresh).randomElement(using: &rng) else { return nil }
        recent.removeAll { $0 == pick.id }
        recent.append(pick.id)
        return pick
    }
}
