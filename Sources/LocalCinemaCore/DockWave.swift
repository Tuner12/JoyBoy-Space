import Foundation

/// 程序坞那样的放大：指着的地方最大，往两边慢慢变回原样，后面的整体让开。
/// 放大是连续的，卡片和间距按同一条曲线变宽，所以怎么移都不会叠在一起，鼠标下面也一直是同一张。
public struct DockWave: Equatable, Sendable {
    /// 鼠标在这一排里的横向位置。
    public var center: Double
    /// 0 是没有放大，1 是完全放大。
    public var strength: Double
    /// 最大的地方多出多少。
    public var peak: Double
    /// 影响到多远。
    public var reach: Double

    /// 一排的两头本来离窗口边多远，放大时最多能往外让多少。
    static let margin = 56.0, spare = 40.0

    public init(center: Double = 0, strength: Double = 0, peak: Double, reach: Double) {
        self.center = center
        self.strength = strength
        self.peak = peak
        self.reach = reach
    }

    public struct Placement: Equatable, Sendable {
        public var shift: Double
        public var scale: Double

        public static let resting = Placement(shift: 0, scale: 1)
    }

    /// 一张卡片该放到哪儿、放多大。`row` 是整排现在的左右两端，`width` 是看得见的宽度。
    public func place(left: Double, width card: Double, row: ClosedRange<Double>, in width: Double) -> Placement {
        guard strength > 0.0001, card > 0 else { return .resting }
        let (focus, slip) = settle(row: row, in: width)
        let a = push(left - focus), b = push(left + card - focus)
        return Placement(shift: a + slip, scale: 1 + (b - a) / card)
    }

    /// 鼠标指着的地方，没有放大时在哪儿。
    public func focus(row: ClosedRange<Double>, in width: Double) -> Double { settle(row: row, in: width).focus }

    /// 某一段里最大的地方多出多少。
    public func swell(over range: ClosedRange<Double>) -> Double {
        let away = abs(min(max(center, range.lowerBound), range.upperBound) - center)
        guard away < reach else { return 0 }
        let c = cos(.pi * away / (2 * reach))
        return strength * peak * c * c
    }

    /// 离中心 `d` 的地方被推开多少。
    private func push(_ d: Double) -> Double {
        let u = min(max(d, -reach), reach)
        return strength * peak * (u / 2 + reach / (2 * .pi) * sin(.pi * u / reach))
    }

    /// 停在头上或尾上时整排挪回来一点，不然第一张会被推出窗口。滑开以后慢慢不管它。
    private func settle(row: ClosedRange<Double>, in width: Double) -> (focus: Double, slip: Double) {
        let head = fade(Self.margin - row.lowerBound), tail = fade(row.upperBound - (width - Self.margin))
        guard head > 0 || tail > 0 else { return (center, 0) }
        var slip = 0.0
        for _ in 0..<6 {
            let focus = center - slip
            slip = max(0, -push(row.lowerBound - focus) - Self.spare) * head - max(0, push(row.upperBound - focus) - Self.spare) * tail
        }
        return (center - slip, slip)
    }

    private func fade(_ gone: Double) -> Double { min(1, max(0, 1 - gone / 160)) }
}
