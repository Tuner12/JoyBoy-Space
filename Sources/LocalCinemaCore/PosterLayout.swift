import Foundation

/// 海报墙上每张海报的位置。自己算好，换排序和筛选时每张海报才能从旧位置滑到新位置。
public struct PosterLayout: Equatable, Sendable {
    /// 有标题的一组，或者没有标题的一整片。
    public struct Block: Equatable, Sendable {
        public var isTitled: Bool
        public var count: Int
        /// 专辑封面是方的，影视海报是 2:3。
        public var isSquare: Bool
        public init(isTitled: Bool, count: Int, isSquare: Bool) { self.isTitled = isTitled; self.count = count; self.isSquare = isSquare }
        var ratio: Double { isSquare ? 1 : 1.5 }
    }
    public struct Spot: Equatable, Sendable { public var x, y, height: Double }

    public static let gap = 22.0, rowGap = 28.0
    /// 海报下面的片名和年份两行。
    static let caption = 46.0
    static let titleHeight = 42.0, blockGap = 40.0
    static let smallest = 150.0
    /// 海报最大放到多宽，再大图就糊了。
    public static let largest = 240.0

    public private(set) var cardWidth: Double
    public private(set) var columns: Int
    public private(set) var isLarge = false
    /// 和各组的作品依次对应。
    public private(set) var spots: [Spot] = []
    /// 每组标题的纵向位置。
    public private(set) var titles: [Double] = []
    public private(set) var height: Double = 0

    /// - Parameter room: 这一屏里留给海报的高度。全部放得下时，用放得下的最大一号。
    public init(blocks: [Block], width: Double, room: Double) {
        func fill(_ n: Int) -> Double { (width - Self.gap * Double(n - 1)) / Double(n) }
        columns = max(1, Int((width + Self.gap) / (Self.smallest + Self.gap)))
        cardWidth = max(1, min(190, fill(columns)))
        let most = blocks.map(\.count).max() ?? 0
        for n in 1...columns where most > 0 {
            // 只有一行时不用撑满；有好几行就要左右对齐，宽度由列数决定。
            var card = fill(n)
            if most <= n {
                let ratios = blocks.map(\.ratio).reduce(0, +), rest = Self.height(blocks, card: 0, columns: n)
                card = min(card, Self.largest, ((room - rest) / max(1, ratios)).rounded(.down))
            }
            if card > cardWidth, card <= Self.largest, Self.height(blocks, card: card, columns: n) <= room { cardWidth = card; columns = n; isLarge = true; break }
        }
        var y = 0.0
        for (i, block) in blocks.enumerated() {
            if i > 0 { y += Self.blockGap }
            titles.append(y)
            if block.isTitled { y += Self.titleHeight }
            let card = cardWidth * block.ratio + Self.caption
            for k in 0..<block.count { spots.append(Spot(x: Double(k % columns) * (cardWidth + Self.gap), y: y + Double(k / columns) * (card + Self.rowGap), height: card)) }
            y += Self.rows(block, card: cardWidth, columns: columns)
        }
        height = y
    }

    private static func rows(_ block: Block, card: Double, columns: Int) -> Double {
        let n = Double((block.count + columns - 1) / columns)
        return n == 0 ? 0 : n * (card * block.ratio + caption) + (n - 1) * rowGap
    }

    private static func height(_ blocks: [Block], card: Double, columns: Int) -> Double {
        blocks.map { ($0.isTitled ? titleHeight : 0) + rows($0, card: card, columns: columns) }.reduce(0, +) + blockGap * Double(max(0, blocks.count - 1))
    }
}
