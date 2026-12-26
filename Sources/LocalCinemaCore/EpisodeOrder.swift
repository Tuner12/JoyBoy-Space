extension Series {
    /// 上一集，规则和 `episode(after:)` 对称：同一集的另一个版本不算，正片和特别篇之间不跳。
    public func episode(before episode: Episode) -> Episode? {
        let order = watchOrder
        guard let index = order.firstIndex(where: { $0.id == episode.id }) else { return nil }
        return order[..<index].last { previous in
            if (previous.season == 0) != (episode.season == 0) { return false }
            guard previous.season == episode.season, let a = previous.endNumber ?? previous.number, let b = episode.number else { return true }
            return a < b
        }
    }
}
